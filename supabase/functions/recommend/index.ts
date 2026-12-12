import { createClient } from "npm:@supabase/supabase-js@2";
import { encodeBase64 } from "jsr:@std/encoding@1/base64";
import { offlineRepick, samplePicks } from "./fallback.ts";
import { enrichDishSafety, filterSafePicks } from "./diet.ts";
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
Read EVERY SINGLE ITEM on the menu photo — including mains/meat/BBQ, add-ons/extras, appetizers, side dishes, soups/noodles, desserts, soft drinks, AND all alcoholic drinks (soju, beer, draft beer, distilled soju, makgeolli, wine, cocktails, etc.). NEVER skip beverages, alcohol, add-ons, or side items!
Respond with JSON only, shaped exactly like:
{"restaurant_language":"","currency":"","menu_notes":[],"dishes":[{"original_name":"","english_name":"","description":"<=10 words on what it is (include promo/discount note if any)","category":"mains","portion":"","spice":0,"price":"","kcal":0,"allergens":[],"contains":[]}],
"country":"",
"top_picks":[{"index":0,"reason":"<=10 words why this fits this user","ingredients":[],"story":"1 crisp sentence (<=16 words)","people_say":"1 crisp sentence (<=16 words)","wiki_title":""}]}
Rules:
- category MUST be one of: "mains", "appetizers", "sides", "addons", "soups", "desserts", "drinks", "alcohol", "sets", "other".
  - Put main entrees/BBQ/meat in "mains"; extra portions/toppings/add-ons in "addons"; starters/small plates in "appetizers"; rice/noodles/side dishes in "sides"; stews/soups in "soups"; non-alcoholic beverages (soda, tonic, juice, tea, coffee, water) in "drinks"; beer, soju, makgeolli, wine, spirits, cocktails in "alcohol".
- MULTI-SIZE, SLASH & DISCOUNT ITEMS:
  - If an item lists two or more distinct sizes/weights with separate prices, output a separate entry for each size with "portion" set to that size/weight/serving count so the user can pick the exact size to order.
  - If an item combines two choices with a slash (e.g. "A / B"), split them into separate selectable items with the same price; each split item's "original_name" MUST be only its single choice (e.g. "A" on one entry and "B" on the other — NEVER keep "/" or both names on either entry).
  - If an item shows an original/regular price alongside a discounted/sale/promo price (whether crossed out, separated by an arrow, or labeled with a discount/sale badge), output ONLY ONE entry using the active discounted price in "price" and mention the original price in "description" — never emit two entries for regular vs. sale price.
- EXACT PRICE OCR: Transcribe every single digit of each price directly from the image — pay close attention to leading digits and non-zero hundreds/tens digits (e.g. ,700 vs ,000, ,500 vs ,000). Never round, guess, or copy a neighboring item's price. If a price is genuinely unreadable or not printed, use "".
- menu_notes: array of short restaurant-wide notices actually printed on this menu (such as cover/table/self-bar fees, minimum orders, or multi-buy promos), or [] if none are printed. Never invent notices, and never add restaurant-wide fees/notices as items in "dishes".
- portion: weight, serving count, or volume actually printed for that item, else "".
- spice is 0 (none) to 3 (very hot). kcal is your integer estimate for one serving (0 or estimate for drinks).
- allergens: subset of [Peanuts, Tree nuts, Shellfish, Fish, Dairy, Eggs, Gluten, Soy, Sesame], else [].
- contains: subset of [pork, beef, chicken, meat, seafood, dairy, egg] accurately tagging animal products in the dish (including meat broths!), else [].
- STRICT DIET & ALLERGEN SAFETY: NEVER pick any dish that breaks the user's diet (Vegetarian/Vegan = zero meat/chicken/pork/beef/seafood/meat-broth; Halal/No pork = zero pork; No beef = zero beef; Pescatarian = zero meat/poultry) or contains their allergens or dislikes or exceeds their spice tolerance.
- top_picks has up to 3 FOOD dishes (avoid picking plain drinks/alcohol unless the menu only has drinks) — return FEWER (2, 1, or 0) if fewer dishes strictly fit the user's diet & allergies! Never pad with unsafe dishes.
- wiki_title is the exact English Wikipedia article title for the dish.`;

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
      const langNote = user_language ? `Write intro, reasons, story, and people_say in ${user_language}.` : "";
      const [{ data: old }, { data: profile }] = await Promise.all([
        supabase.from("scans").select("image_path, result").eq("id", scan_id).maybeSingle(),
        supabase.from("profiles").select("spice, allergies, diet, favorites, dislikes, notes").eq("id", user.id).maybeSingle(),
      ]);
      if (!old) return json({ error: "Menu not found" }, 404);
      const dishes = (old.result.dishes ?? []).map((d: Record<string, unknown>) => enrichDishSafety(d));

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
        picks = offlineRepick(dishes, profile, String(request), exclude);
      }

      await addImages(picks, dishes);
      const result = { ...old.result, dishes, top_picks: picks };
      const { data: scan, error: scanErr } = await supabase.from("scans").insert({ user_id: user.id, image_path: old.image_path, result }).select("id").single();
      if (scanErr) return json({ error: scanErr.message }, 500);
      scheduleBackgroundImages(dishes);

      const dietLabel = profile?.diet && profile.diet !== "none" ? `${profile.diet.toLowerCase()} ` : "";
      let intro = String(out?.intro || "").trim();
      if (picks.length === 0) {
        if (!intro || aiReturnedUnsafeOnly) {
          intro = `No ${dietLabel}dishes matching "${request || "that"}" on this menu — check the full menu below.`;
        }
      } else if (!intro) {
        intro = "Other picks from this menu";
      }
      return json({ scan_id: scan.id, result, intro });
    }

    const { path, sample, user_language = "" } = body;
    const scanLangNote = user_language && user_language !== "English"
      ? `\nIMPORTANT: Keep "english_name" in standard English (for image catalog matching) and "category" as one of the exact English enum keys, but translate and write ALL of "description", "portion", every string in "menu_notes", "reason", "story", "people_say", and "ingredients" in ${user_language} (never leave "menu_notes" or "portion" in English or the menu's original language).`
      : "";
    if (!path || !String(path).startsWith(`${user.id}/`)) return json({ error: "Bad image path" }, 400);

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

    const ai = await fetch("https://api.openai.com/v1/chat/completions", {
      method: "POST",
      headers: { Authorization: `Bearer ${Deno.env.get("OPENAI_API_KEY")}`, "Content-Type": "application/json" },
      body: JSON.stringify({
        model: "gpt-5.4",
        response_format: { type: "json_object" },
        temperature: 0,
        messages: [
          { role: "system", content: scanLangNote ? `${SYSTEM}${scanLangNote}` : SYSTEM },
          {
            role: "user",
            content: [
              {
                type: "text",
                text: `User profile: ${JSON.stringify(prefs)}${user_language && user_language !== "English" ? `\nOutput language for description, portion, menu_notes, reason, story, people_say, and ingredients: ${user_language}.` : ""}`,
              },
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
    result.dishes = (Array.isArray(result.dishes) ? result.dishes : []).map((d: Record<string, unknown>) =>
      enrichDishSafety({ ...d, allergens: Array.isArray(d.allergens) ? d.allergens : [] })
    );
    // Deterministic server-side safety guard on initial scans too!
    result.top_picks = filterSafePicks(
      Array.isArray(result.top_picks) ? result.top_picks : [],
      result.dishes,
      profile,
    ).slice(0, 3);

    await addImages(result.top_picks, result.dishes);

    const { data: scan, error: scanErr } = await supabase.from("scans").insert({ user_id: user.id, image_path: path, result }).select("id").single();
    if (scanErr) return json({ error: scanErr.message }, 500);
    scheduleBackgroundImages(result.dishes);
    return json({ scan_id: scan.id, result });
  } catch (e) {
    return json({ error: String(e) }, 500);
  }
});
