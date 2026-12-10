import { createClient } from "npm:@supabase/supabase-js@2";
import { encodeBase64 } from "jsr:@std/encoding@1/base64";
import { samplePicks } from "./fallback.ts";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

const SYSTEM = `You are MenuMate, a friendly food expert who reads restaurant menus in any language.
Read EVERY dish on the menu photo. Respond with JSON only, shaped exactly like:
{"restaurant_language":"Korean","currency":"KRW","dishes":[{"original_name":"","english_name":"","description":"one short line on what it is","spice":0,"price":"12,000","allergens":["Shellfish"]}],
"country":"South Korea",
"top_picks":[{"index":0,"reason":"one short line why this fits this user","ingredients":["beef","soy sauce","pear","garlic"],"story":"1-2 sentences of origin/history","people_say":"1 sentence on what diners and reviewers typically say about it","wiki_title":"Bulgogi"}]}
Rules: spice is 0 (none) to 3 (very hot). price is the text as printed, or "" if none. allergens lists likely allergens using only these names: Peanuts, Tree nuts, Shellfish, Fish, Dairy, Eggs, Gluten, Soy, Sesame (empty array if none). top_picks has exactly 3 entries (fewer only if the menu has fewer dishes), "index" points into dishes. wiki_title is the exact English Wikipedia article title for the dish (or the closest dish type).
Never pick dishes that contain the user's allergens, break their diet, contain their dislikes, or exceed their spice tolerance. Prefer their favorite food types and dishes similar to what they ordered before. Reasons should feel personal (mention their taste or past orders).`;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  try {
    const authHeader = req.headers.get("Authorization") ?? "";
    const supabase = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_ANON_KEY")!, {
      global: { headers: { Authorization: authHeader } },
    });
    const { data: { user } } = await supabase.auth.getUser(authHeader.replace("Bearer ", ""));
    if (!user) return json({ error: "Not signed in" }, 401);

    const { path, sample } = await req.json();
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
        model: "gpt-4o",
        response_format: { type: "json_object" },
        temperature: 0.4,
        messages: [
          { role: "system", content: SYSTEM },
          {
            role: "user",
            content: [
              { type: "text", text: `User profile: ${JSON.stringify(prefs)}` },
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
      if (!sample) return json({ error: "Mandu's menu reader (OpenAI) is temporarily unavailable. Try the sample Korean menu for now!" }, 503);
      result = samplePicks(profile, (orders ?? []).map((o: { dish_name?: string; english_name?: string }) => `${o.dish_name ?? ""} ${o.english_name ?? ""}`));
    }
    result.dishes = (Array.isArray(result.dishes) ? result.dishes : []).map((d: Record<string, unknown>) => ({ ...d, allergens: Array.isArray(d.allergens) ? d.allergens : [] }));
    result.top_picks = (Array.isArray(result.top_picks) ? result.top_picks : [])
      .filter((p: { index: number }) => Number.isInteger(p.index) && p.index >= 0 && p.index < result.dishes.length)
      .slice(0, 3);

    await Promise.all(result.top_picks.map(async (p: { wiki_title?: string; image?: string }) => {
      if (!p.wiki_title || p.image) return;
      try {
        const r = await fetch(`https://en.wikipedia.org/api/rest_v1/page/summary/${encodeURIComponent(p.wiki_title.replace(/ /g, "_"))}`, {
          headers: { "User-Agent": "MenuMate/1.0 (https://menumate-gamma.vercel.app)" },
          signal: AbortSignal.timeout(3500),
        });
        if (!r.ok) return;
        const w = await r.json();
        p.image = w.thumbnail?.source || w.originalimage?.source;
      } catch { /* no image */ }
    }));

    const { data: scan, error: scanErr } = await supabase.from("scans").insert({ user_id: user.id, image_path: path, result }).select("id").single();
    if (scanErr) return json({ error: scanErr.message }, 500);
    return json({ scan_id: scan.id, result });
  } catch (e) {
    return json({ error: String(e) }, 500);
  }
});
