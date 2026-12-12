import { createClient } from "npm:@supabase/supabase-js@2";
import { offlineReply } from "./offline.ts";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

const ALLERGENS = ["Peanuts", "Tree nuts", "Shellfish", "Fish", "Dairy", "Eggs", "Gluten", "Soy", "Sesame"];

const ALLERGY_SYNONYMS: [RegExp, string][] = [
  [/peanut|арахис/i, "Peanuts"],
  [/tree ?nut|almond|walnut|cashew|pistachio|hazelnut|\bnuts?\b|орех/i, "Tree nuts"],
  [/shellfish|shrimp|prawn|crab|lobster|clam|mussel|oyster|squid|octopus|креветк|краб|моллюск|морепродукт/i, "Shellfish"],
  [/\bfish|рыб/i, "Fish"],
  [/dairy|milk|cheese|lactose|молок|лактоз|сыр/i, "Dairy"],
  [/\beggs?\b|яйц/i, "Eggs"],
  [/gluten|wheat|глютен|пшениц/i, "Gluten"],
  [/\bsoy|tofu|сои|соя/i, "Soy"],
  [/sesame|кунжут/i, "Sesame"],
];

function normalizeAllergies(raw: unknown): string[] {
  if (!Array.isArray(raw)) return [];
  const out = new Set<string>();
  for (const item of raw) {
    const s = String(item ?? "").trim();
    if (!s) continue;
    const exact = ALLERGENS.find((a) => a.toLowerCase() === s.toLowerCase());
    if (exact) {
      out.add(exact);
      continue;
    }
    for (const [re, canonical] of ALLERGY_SYNONYMS) {
      if (re.test(s)) out.add(canonical);
    }
  }
  return [...out];
}

const SYSTEM = `You are MenuMate, an ultra-concise food buddy for travelers.
Always answer in the user's language (default English).
STRICT BREVITY RULES:
- Max 1-2 short sentences (under 35 words total), OR at most 3 tiny bullets (under 8 words each).
- Zero filler: NEVER say "Great!", "Sure!", "Feel free to...", "I've noted that...", or repeat what the user just said. Put only actionable facts in bold (**bold**), max 1 emoji.
- FOOD SAFETY: NEVER say a dish is safe if it may contain the user's allergens or violate their diet (including hidden broths, sauces, eggs, or fish cakes). When someone has allergies, remind them to confirm with the server.
- NO HALLUCINATION: NEVER invent dishes, prices, drinks, or menu details that are not in the scanned menu context. If you cannot verify a dish, price, or allergen from the scanned menu, say so honestly.
Respond with JSON only: {"reply":"...","quick_replies":["short","options"],"profile_update":null,"repick":null}
- repick: if a menu was scanned and the user asks for other/different dishes (e.g. "something else", "soup", "no meat", "покажи другие"), set it to a short English description ("different dishes", "soup", "vegetarian") and make reply 4-6 words like "Other picks from this menu 👇". Otherwise null.
- quick_replies: 0-3 short tappable answers (2-4 words each), else [].
- profile_update: when the user states or changes food preferences, return the FULL updated profile:
  {"spice":0-3,"allergies":[subset of ${ALLERGENS.join(", ")}],"diet":"none|Vegetarian|Vegan|Pescatarian|Halal|No pork|No beef|<other>","favorites":["..."],"dislikes":["..."],"notes":"short taste note"}
  merged with the current profile. Otherwise null.
- When the user picked a dish to order, reply with a tiny 3-bullet cheat sheet (no intro paragraph):
  - **Call server:** native phrase + romanization (or call bell / table tablet)
  - **Say:** "<original dish name> 하나 주세요" (or local equivalent for "one <dish>, please")
  - **Local tip:** 1 key habit (e.g. pay at counter, free water/banchan)
  Then 1 short follow-up question (≤8 words) with quick_replies.`;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  try {
    const authHeader = req.headers.get("Authorization") ?? "";
    const supabase = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_ANON_KEY")!, {
      global: { headers: { Authorization: authHeader } },
    });
    const { data: { user } } = await supabase.auth.getUser(authHeader.replace("Bearer ", ""));
    if (!user) return json({ error: "Not signed in" }, 401);

    const { task = "chat", messages = [], context = {}, user_language = "" } = await req.json();
    const [{ data: profile }, { data: orders }] = await Promise.all([
      supabase.from("profiles").select("spice, allergies, diet, favorites, dislikes, notes").eq("id", user.id).maybeSingle(),
      supabase.from("orders").select("dish_name, english_name").eq("user_id", user.id).order("created_at", { ascending: false }).limit(10),
    ]);

    const facts = [
      user_language ? `User's preferred app language: ${user_language}. Always write reply, cheat-sheet headings, and quick_replies in ${user_language} (while keeping the restaurant's original dish name and native ordering phrase verbatim).` : "",
      `Current profile: ${profile ? JSON.stringify(profile) : "none yet"}`,
      `Recently ordered: ${JSON.stringify((orders ?? []).map((o) => o.english_name || o.dish_name))}`,
      context.dish ? `The user just chose to order: ${JSON.stringify(context.dish)} at a restaurant in ${context.country || "unknown country"} (menu language: ${context.language || "unknown"}).` : "",
      context.scanId ? "A menu has been scanned and the user sees top picks from it, so new picks from the same menu are possible (use repick)." : "",
      context.country ? `Last scanned menu was from: ${context.country} (${context.language || ""}).` : "",
      task === "onboard"
        ? "TASK: The messages are the onboarding Q&A. Build the user's profile from their answers (unknown spice -> 1) and return it in profile_update. reply: ONE ultra-short line (<=18 words) summarizing saved taste + inviting them to snap a menu (e.g. 'Saved: noodles & grill, mild spice, no shellfish. Snap any menu 📸'). quick_replies: []"
        : "",
    ].filter(Boolean).join("\n");

    const ai = await fetch("https://api.openai.com/v1/chat/completions", {
      method: "POST",
      headers: { Authorization: `Bearer ${Deno.env.get("OPENAI_API_KEY")}`, "Content-Type": "application/json" },
      body: JSON.stringify({
        model: "gpt-4o",
        response_format: { type: "json_object" },
        temperature: 0.5,
        messages: [
          { role: "system", content: SYSTEM },
          { role: "system", content: facts },
          ...messages.slice(-14).map((m: { role: string; content: string }) => ({
            role: m.role === "assistant" ? "assistant" : "user",
            content: String(m.content).slice(0, 2000),
          })),
        ],
      }),
    });
    // deno-lint-ignore no-explicit-any
    let out: any;
    if (ai.ok) out = JSON.parse((await ai.json()).choices[0].message.content);
    else {
      console.error("OpenAI error", ai.status, (await ai.text()).slice(0, 300));
      out = offlineReply(task, messages, context, profile, user_language);
    }

    let saved = false;
    const pu = out.profile_update;
    if (pu && typeof pu === "object") {
      const row = {
        id: user.id,
        spice: Math.max(0, Math.min(3, Math.round(Number(pu.spice ?? profile?.spice ?? 1)))),
        allergies: normalizeAllergies(pu.allergies ?? profile?.allergies ?? []),
        diet: typeof pu.diet === "string" && pu.diet ? pu.diet : "none",
        favorites: Array.isArray(pu.favorites) ? pu.favorites.map(String).slice(0, 12) : [],
        dislikes: Array.isArray(pu.dislikes) ? pu.dislikes.map(String).slice(0, 12) : [],
        notes: typeof pu.notes === "string" ? pu.notes.slice(0, 500) : "",
        updated_at: new Date().toISOString(),
      };
      const { error } = await supabase.from("profiles").upsert(row);
      saved = !error;
    }
    return json({
      reply: String(out.reply ?? ""),
      quick_replies: Array.isArray(out.quick_replies) ? out.quick_replies.slice(0, 3).map(String) : [],
      profile_saved: saved,
      repick: typeof out.repick === "string" && out.repick && context.scanId ? out.repick : null,
    });
  } catch (e) {
    return json({ error: String(e) }, 500);
  }
});
