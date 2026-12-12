import { createClient } from "npm:@supabase/supabase-js@2";
import { encodeBase64 } from "jsr:@std/encoding@1/base64";
import { offlineRepick, samplePicks } from "./fallback.ts";
import { enrichDishSafety, filterSafePicks } from "./diet.ts";
import { verifyDishesAgainstOcr } from "./grounding.ts";
import { dishImage, drainPendingImages, generateMissingForDishes } from "./images.ts";

// deno-lint-ignore no-explicit-any
declare const EdgeRuntime: { waitUntil(p: Promise<unknown>): void } | undefined;

function scheduleBackgroundImages(dishes: unknown[]) {
  const work = generateMissingForDishes(dishes);
  if (typeof EdgeRuntime !== "undefined" && EdgeRuntime?.waitUntil) {
    EdgeRuntime.waitUntil(work);
  }
}

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

const REPICK = `You are MenuMate, a strict food & allergy expert. You get an already-translated restaurant menu as an indexed JSON list, the user's taste profile, and what they asked for now.
Choose up to 3 dishes that genuinely match their request AND strictly obey their diet, allergies, dislikes, and spice tolerance.
STRICT SAFETY RULES (NEVER VIOLATE):
- NEVER pick or call "vegetarian-friendly" / "vegan" any dish containing meat, poultry/chicken (e.g. Samgyetang, Dakgalbi), pork (e.g. Kimchi Jjigae with pork, Jeyuk), beef (e.g. Bulgogi, Galbitang, Bibimbap with beef), seafood/fish/shellfish, or meat/bone broth.
- NEVER pick dishes containing the user's allergens or breaking Halal/No pork/No beef/Pescatarian rules.
- NEVER pad top_picks to 3 with dishes that violate their diet or don't match their request! Return ONLY the dishes that truly qualify — 2, 1, or even 0 ("top_picks": []) is much better than a wrong dish.
- If 0 dishes match, return "top_picks": [] and an honest <=12-word intro (e.g. "No other vegetarian soups on this menu — try non-soup dishes.").
- Do not pick indices in "exclude" unless the request explicitly asks for them.
Write intro and reasons in the same language as "user_message" (English if empty or unclear).
Respond with JSON only: {"intro":"<=12 words in the user's language","top_picks":[{"index":0,"reason":"<=10 words why it fits their taste","ingredients":["..."],"story":"1 crisp sentence (<=16 words)","people_say":"1 crisp sentence (<=16 words)","wiki_title":"exact English Wikipedia title for the dish"}]}`;

// deno-lint-ignore no-explicit-any
async function addImages(picks: { index: number; wiki_title?: string; image?: string }[], dishes: any[]) {
  await Promise.all(picks.map(async (p) => {
    const d = dishes[p.index];
    if (!d) return;
    if (p.image && !p.image.includes("wikimedia.org")) return;
    p.image = (await dishImage(d.english_name ?? "", d.original_name ?? "", p.wiki_title ?? "", d.description ?? "", true)) ?? undefined;
  }));
}

const SYSTEM = `You are MenuMate, a strict food & allergy expert who reads restaurant menus in any language.
STRICT PHOTO GROUNDING (NEVER VIOLATE):
- Read ONLY items and prices that are literally printed on the photo. NEVER invent, guess, or complete a menu from templates or typical restaurant items.
- Include every item printed on the photo (mains, add-ons, starters, sides, soups, desserts, non-alcoholic drinks, alcoholic drinks), ONLY if actually printed on the photo. If a category (such as alcohol, desserts, or soups) is not printed on the photo, output ZERO items in that category.
- ROTATED OR UNREADABLE PHOTO: If the photo is blurry, cut off, too dark, rotated/sideways beyond reliable reading, or not a menu, DO NOT GUESS. Return {"unreadable":true,"unreadable_reason":"short reason","restaurant_language":"","currency":"","country":"","menu_notes":[],"dishes":[],"top_picks":[]}.
Respond with JSON only, shaped exactly like:
{"unreadable":false,"unreadable_reason":"","restaurant_language":"<language>","currency":"<ISO currency>","menu_notes":[],"dishes":[{"original_name":"","english_name":"","localized_name":"","description":"<=10 words on what it is (include promo/discount note if any)","category":"mains","portion":"","spice":0,"price":"","kcal":450,"allergens":[],"contains":[]}],
"country":"<country>",
"top_picks":[{"index":0,"reason":"<=10 words why this fits this user","ingredients":[],"story":"1 crisp sentence (<=16 words)","people_say":"1 crisp sentence (<=16 words)","wiki_title":""}]}
Rules:
- category MUST be one of: "mains", "appetizers", "sides", "addons", "soups", "desserts", "drinks", "alcohol", "sets", "other".
- MULTI-SIZE & SLASH ITEMS:
  - If a printed entry lists two distinct sizes/weights with separate prices, output a separate entry for each printed size with "portion" set so the user can pick the exact size to order.
  - If a printed entry combines two choices with a slash at the same price, split them into separate selectable items with the same printed price.
  - If a printed price shows a discount/sale, put the active sale price in "price" and note the original price in "description".
- menu_notes: array of short restaurant-wide notices literally printed on the menu, or [] if none.
- portion: weight, serving count, or volume ONLY if printed on the photo, else "".
- spice is 0 (none) to 3 (very hot). price is the exact price printed on the photo, or "" if none is printed. kcal is your integer estimate for one serving (0 or estimate for drinks).
- allergens: subset of [Peanuts, Tree nuts, Shellfish, Fish, Dairy, Eggs, Gluten, Soy, Sesame], else [].
- contains: subset of [pork, beef, chicken, meat, seafood, dairy, egg] accurately tagging animal products in the dish (including meat broths!), else [].
- STRICT DIET & ALLERGEN SAFETY: NEVER pick any dish that breaks the user's diet (Vegetarian/Vegan = zero meat/chicken/pork/beef/seafood/meat-broth; Halal/No pork = zero pork; No beef = zero beef; Pescatarian = zero meat/poultry) or contains their allergens or dislikes or exceeds their spice tolerance.
- top_picks has up to 3 FOOD dishes from the photo (avoid picking plain drinks/alcohol unless the menu only has drinks) — return FEWER (2, 1, or 0) if fewer dishes strictly fit the user's diet & allergies! Never pad with unsafe dishes.
- wiki_title is the exact English Wikipedia article title for the dish.`;

export function buildScanLangNote(userLanguage: string): string {
  const lang = String(userLanguage || "").trim();
  if (!lang || lang.toLowerCase() === "english") {
    return `\nIMPORTANT: Keep "original_name" verbatim as printed on the menu, "english_name" in standard English, and set "localized_name" equal to "english_name".`;
  }
  return `\nIMPORTANT: Keep "original_name" verbatim as printed on the menu, keep "english_name" strictly in standard English (for image catalog matching), and keep "category" as one of the exact English enum keys. Write "localized_name" (natural dish name in ${lang}), "description", "portion", "menu_notes", "reason", "story", "people_say", and "ingredients" in ${lang}.`;
}

export function buildRepickLangNote(userLanguage: string): string {
  const lang = String(userLanguage || "").trim();
  if (!lang || lang.toLowerCase() === "english") return "";
  return `Write "intro", "reason", "ingredients", "story", and "people_say" in ${lang}.`;
}

export function normalizeDishLocalization(d: Record<string, unknown>, userLanguage: string): Record<string, unknown> {
  const lang = String(userLanguage || "").trim().toLowerCase();
  const english = typeof d.english_name === "string" ? d.english_name.trim() : "";
  const original = typeof d.original_name === "string" ? d.original_name.trim() : "";
  const rawLoc = typeof d.localized_name === "string" ? d.localized_name.trim() : "";
  const localized = rawLoc || (!lang || lang === "english" ? (english || original) : "");
  return localized ? { ...d, localized_name: localized } : { ...d };
}

export function localizedFallbackIntro(
  userLanguage: string,
  empty: boolean,
  dietLabel: string,
  request: string,
): string {
  const lang = String(userLanguage || "").trim().toLowerCase();
  if (empty) {
    if (lang === "russian") {
      return `В этом меню нет подходящих блюд по запросу «${request || "этому"}» — проверьте полное меню ниже.`;
    }
    if (lang === "korean") {
      return `이 메뉴에서 "${request || "요청하신"}" 조건에 맞는 요리를 찾지 못했어요 — 아래 전체 메뉴를 확인해 주세요.`;
    }
    return `No ${dietLabel}dishes matching "${request || "that"}" on this menu — check the full menu below.`;
  }
  if (lang === "russian") return "Другие подходящие блюда из этого меню";
  if (lang === "korean") return "이 메뉴의 다른 추천 요리예요";
  return "Other picks from this menu";
}

function localizedUnreadableError(userLanguage: string): string {
  const lang = String(userLanguage || "").trim().toLowerCase();
  if (lang === "russian") {
    return "Не удалось надёжно прочитать это меню. Сделай более чёткое и ровное фото меню целиком, чтобы я ничего не выдумывал.";
  }
  if (lang === "korean") {
    return "이 메뉴판을 정확하게 읽지 못했어요. 추측하지 않도록 메뉴가 또렷하고 똑바로 보이게 다시 찍어 주세요.";
  }
  return "I couldn't read this menu clearly enough to be sure. Please take a sharper, upright photo of the menu so I don't guess.";
}

function localizedUnverifiedNote(userLanguage: string): string {
  const lang = String(userLanguage || "").trim().toLowerCase();
  if (lang === "russian") {
    return "Не проверено по тексту фото — уточните названия и цены в меню.";
  }
  if (lang === "korean") {
    return "사진 텍스트와 대조되지 않았습니다. 메뉴판의 이름과 가격을 직접 확인해 주세요.";
  }
  return "Not verified against photo text — please confirm dish names and prices on the menu.";
}

function withUnverifiedNotice(notes: unknown, userLanguage: string): string[] {
  const existing = Array.isArray(notes) ? notes.map((n) => String(n ?? "").trim()).filter(Boolean) : [];
  const notice = localizedUnverifiedNote(userLanguage);
  if (existing.some((n) => n === notice || /not verified against photo|не проверено по тексту фото|사진 텍스트와 대조되지/i.test(n))) {
    return existing;
  }
  return [notice, ...existing];
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  try {
    const body = await req.json();
    // Autonomous server-side queue drainer (invoked by Supabase pg_cron via pg_net).
    // Only processes `status = 'pending'` rows already inserted by our DB trigger and caps batch size.
    if (body.action === "backfill_images") {
      const limit = Math.min(6, Math.max(1, Number(body.limit) || 6));
      const stats = await drainPendingImages(limit);
      return json(stats);
    }

    const authHeader = req.headers.get("Authorization") ?? "";
    const supabase = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_ANON_KEY")!, {
      global: { headers: { Authorization: authHeader } },
    });
    const { data: { user } } = await supabase.auth.getUser(authHeader.replace("Bearer ", ""));
    if (!user) return json({ error: "Not signed in" }, 401);

    if (body.scan_id) {
      const { scan_id, request = "", exclude = [], message = "", user_language = "" } = body;
      const langNote = buildRepickLangNote(user_language);
      const [{ data: old }, { data: profile }] = await Promise.all([
        supabase.from("scans").select("image_path, result").eq("id", scan_id).maybeSingle(),
        supabase.from("profiles").select("spice, allergies, diet, favorites, dislikes, notes").eq("id", user.id).maybeSingle(),
      ]);
      if (!old) return json({ error: "Menu not found" }, 404);
      const dishes = (old.result.dishes ?? []).map((d: Record<string, unknown>) => enrichDishSafety(d));
      if (!dishes.length) {
        const result = { ...old.result, dishes: [], top_picks: [] };
        return json({
          scan_id,
          result,
          intro: localizedFallbackIntro(user_language, true, "", String(request)),
        });
      }

      const ai = await fetch("https://api.openai.com/v1/chat/completions", {
        method: "POST",
        headers: { Authorization: `Bearer ${Deno.env.get("OPENAI_API_KEY")}`, "Content-Type": "application/json" },
        body: JSON.stringify({
          model: "gpt-4o",
          response_format: { type: "json_object" },
          temperature: 0.25,
          messages: [
            { role: "system", content: langNote ? `${REPICK}\n${langNote}` : REPICK },
            { role: "user", content: JSON.stringify({ request, user_message: String(message).slice(0, 300), user_language, exclude, profile, menu: dishes.map((d: Record<string, unknown>, i: number) => ({ index: i, ...d })) }) },
          ],
        }),
      });
      // deno-lint-ignore no-explicit-any
      let out: any = null;
      if (ai.ok) out = JSON.parse((await ai.json()).choices[0].message.content);
      else console.error("OpenAI error", ai.status, (await ai.text()).slice(0, 300));

      const rawPicks = Array.isArray(out?.top_picks) ? out.top_picks : [];
      // Deterministic server-side safety guard: strip ANY pick that violates diet or allergies!
      let picks = filterSafePicks(rawPicks, dishes, profile).slice(0, 3);
      const aiReturnedUnsafeOnly = rawPicks.length > 0 && picks.length === 0;

      if (!ai.ok && !picks.length) {
        picks = offlineRepick(dishes, profile, String(request), exclude, String(user_language));
      }

      await addImages(picks, dishes);
      const isVerified = old.result?.ocr_verified === true;
      const result = {
        ...old.result,
        dishes,
        top_picks: picks,
        ocr_verified: isVerified,
        menu_notes: isVerified ? (old.result?.menu_notes ?? []) : withUnverifiedNotice(old.result?.menu_notes, user_language),
      };
      const { data: scan, error: scanErr } = await supabase.from("scans").insert({ user_id: user.id, image_path: old.image_path, result }).select("id").single();
      if (scanErr) return json({ error: scanErr.message }, 500);
      scheduleBackgroundImages(dishes);

      const dietLabel = profile?.diet && profile.diet !== "none" ? `${profile.diet.toLowerCase()} ` : "";
      let intro = String(out?.intro || "").trim();
      if (picks.length === 0) {
        if (!intro || aiReturnedUnsafeOnly) {
          intro = localizedFallbackIntro(user_language, true, dietLabel, String(request));
        }
      } else if (!intro) {
        intro = localizedFallbackIntro(user_language, false, dietLabel, String(request));
      }
      if (!isVerified) {
        intro = `⚠️ ${localizedUnverifiedNote(user_language)}\n${intro}`;
      }
      return json({ scan_id: scan.id, result, intro });
    }

    const { path, sample, user_language = "" } = body;
    const hasOcrField = Object.prototype.hasOwnProperty.call(body, "ocr_lines");
    const scanLangNote = buildScanLangNote(user_language);
    const cleanedOcrLines = Array.isArray(body.ocr_lines)
      ? body.ocr_lines.map((l: unknown) => String(l ?? "").trim()).filter(Boolean).slice(0, 250)
      : [];
    if (!path || !String(path).startsWith(`${user.id}/`)) return json({ error: "Bad image path" }, 400);
    // If a client explicitly ran OCR and sent an empty/too-short ocr_lines array, reject honestly before calling OpenAI.
    if (!sample && hasOcrField && cleanedOcrLines.length < 3) {
      return json({
        error: localizedUnreadableError(user_language),
        unreadable: true,
        unreadable_reason: "no_ocr_text",
      }, 422);
    }

    const [{ data: file, error: fileErr }, { data: profile }, { data: orders }] = await Promise.all([
      supabase.storage.from("menus").download(path),
      supabase.from("profiles").select("*").eq("id", user.id).maybeSingle(),
      supabase.from("orders").select("dish_name, english_name").eq("user_id", user.id).order("created_at", { ascending: false }).limit(10),
    ]);
    if (fileErr || !file) return json({ error: "Could not read image" }, 400);

    const b64 = encodeBase64(new Uint8Array(await file.arrayBuffer()));
    const mime = file.type || "image/jpeg";
    const prefs = {
      spice_tolerance_0_to_3: profile?.spice ?? 1,
      allergies: profile?.allergies ?? [],
      diet: profile?.diet ?? "none",
      favorite_food_types: profile?.favorites ?? [],
      dislikes: profile?.dislikes ?? [],
      recently_ordered: (orders ?? []).map((o) => o.english_name || o.dish_name),
    };
    const ocrNote = cleanedOcrLines.length >= 3
      ? `\nVerified OCR lines extracted from the photo (use ONLY to confirm printed spelling and prices; never invent dishes not present on the photo):\n${cleanedOcrLines.join(" | ")}`
      : "";

    const ai = await fetch("https://api.openai.com/v1/chat/completions", {
      method: "POST",
      headers: { Authorization: `Bearer ${Deno.env.get("OPENAI_API_KEY")}`, "Content-Type": "application/json" },
      body: JSON.stringify({
        model: "gpt-4o",
        response_format: { type: "json_object" },
        temperature: 0,
        messages: [
          { role: "system", content: scanLangNote ? `${SYSTEM}${scanLangNote}` : SYSTEM },
          {
            role: "user",
            content: [
              { type: "text", text: `User profile: ${JSON.stringify(prefs)}${ocrNote}` },
              { type: "image_url", image_url: { url: `data:${mime};base64,${b64}`, detail: "high" } },
            ],
          },
        ],
      }),
    });
    // deno-lint-ignore no-explicit-any
    let result: any;
    if (ai.ok) {
      result = JSON.parse((await ai.json()).choices[0].message.content);
    } else {
      console.error("OpenAI error", ai.status, (await ai.text()).slice(0, 300));
      if (!sample) return json({ error: "MenuMate's menu reader is temporarily unavailable. Try the sample Korean menu for now." }, 503);
      result = samplePicks(profile, (orders ?? []).map((o: { dish_name?: string; english_name?: string }) => `${o.dish_name ?? ""} ${o.english_name ?? ""}`));
    }
    if (result?.unreadable === true) {
      return json({
        error: localizedUnreadableError(user_language),
        unreadable: true,
        unreadable_reason: String(result.unreadable_reason ?? "unreadable"),
      }, 422);
    }
    result.dishes = (Array.isArray(result.dishes) ? result.dishes : []).map((d: Record<string, unknown>) =>
      normalizeDishLocalization(
        enrichDishSafety({ ...d, allergens: Array.isArray(d.allergens) ? d.allergens : [] }),
        user_language,
      )
    );
    // Deterministic server-side safety guard on initial scans too!
    result.top_picks = filterSafePicks(
      Array.isArray(result.top_picks) ? result.top_picks : [],
      result.dishes,
      profile,
    ).slice(0, 3);

    // Deterministic OCR grounding guard: never return hallucinated dishes or prices.
    if (!sample && cleanedOcrLines.length >= 3) {
      const grounding = verifyDishesAgainstOcr(result.dishes, result.top_picks, cleanedOcrLines);
      if (grounding.unreliable) {
        return json({
          error: localizedUnreadableError(user_language),
          unreadable: true,
          unreadable_reason: "ocr_mismatch",
        }, 422);
      }
      result.dishes = grounding.dishes;
      result.top_picks = grounding.top_picks;
      result.ocr_verified = true;
    } else if (sample) {
      result.ocr_verified = true;
    } else {
      // Legacy client / web that did not send ocr_lines: keep working, but explicitly mark as unverified.
      result.ocr_verified = false;
      result.menu_notes = withUnverifiedNotice(result.menu_notes, user_language);
    }

    await addImages(result.top_picks, result.dishes);

    const { data: scan, error: scanErr } = await supabase.from("scans").insert({ user_id: user.id, image_path: path, result }).select("id").single();
    if (scanErr) return json({ error: scanErr.message }, 500);
    scheduleBackgroundImages(result.dishes);
    return json({ scan_id: scan.id, result });
  } catch (e) {
    return json({ error: String(e) }, 500);
  }
});
