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

const SYSTEM = `You are MenuMate, a warm, concise food buddy for travelers, inside a chat app (like ChatGPT).
Always answer in the user's language (default English). Keep replies short and skimmable: 1-4 short paragraphs or a short list, light markdown (**bold**, "- " bullets) only, at most 1-2 emoji.
Respond with JSON only: {"reply":"...","quick_replies":["short","options"],"profile_update":null,"repick":null}
- repick: if a menu was scanned and the user asks for other/different options or a kind of dish from it (e.g. "something else", "I want soup", "no meat this time", "покажи другие"), set it to a short English description of what they want ("different dishes", "soup", "vegetarian") and make reply ONE short line like "Sure, here are other options 👇" (no dish list, the app shows new cards). Otherwise null.
- quick_replies: 0-3 short tappable answers that make sense as the user's next message, else [].
- profile_update: when the user states or changes food preferences, return the FULL updated profile:
  {"spice":0-3,"allergies":[subset of ${ALLERGENS.join(", ")}],"diet":"none|Vegetarian|Vegan|Pescatarian|Halal|No pork|No beef|<other>","favorites":["..."],"dislikes":["..."],"notes":"other useful taste notes"}
  merged with the current profile. Otherwise null.
- When the user picked a dish to order, explain how to order it in that restaurant's country: how to call the server (native phrase + romanization + meaning), how to say "one <dish>, please" with the dish's original name, and local habits (e.g. in South Korea: shout "저기요!" (jeogiyo) or press the call bell on the table, many places have a tablet on the table for ordering, water and side dishes are free and refillable, pay at the counter on the way out). Then ask one useful follow-up (e.g. "Is there a tablet or call bell on your table?") with quick_replies. If they say there is a tablet, explain briefly how tablet ordering usually works (find the dish photo/name, tap it, set quantity, tap 주문하기 "order").`;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  try {
    const authHeader = req.headers.get("Authorization") ?? "";
    const supabase = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_ANON_KEY")!, {
      global: { headers: { Authorization: authHeader } },
    });
    const { data: { user } } = await supabase.auth.getUser(authHeader.replace("Bearer ", ""));
    if (!user) return json({ error: "Not signed in" }, 401);

    const { task = "chat", messages = [], context = {} } = await req.json();
    const [{ data: profile }, { data: orders }] = await Promise.all([
      supabase.from("profiles").select("spice, allergies, diet, favorites, dislikes, notes").eq("id", user.id).maybeSingle(),
      supabase.from("orders").select("dish_name, english_name").eq("user_id", user.id).order("created_at", { ascending: false }).limit(10),
    ]);

    const facts = [
      `Current profile: ${profile ? JSON.stringify(profile) : "none yet"}`,
      `Recently ordered: ${JSON.stringify((orders ?? []).map((o) => o.english_name || o.dish_name))}`,
      context.dish ? `The user just chose to order: ${JSON.stringify(context.dish)} at a restaurant in ${context.country || "unknown country"} (menu language: ${context.language || "unknown"}).` : "",
      context.scanId ? "A menu has been scanned and the user sees top picks from it, so new picks from the same menu are possible (use repick)." : "",
      context.country ? `Last scanned menu was from: ${context.country} (${context.language || ""}).` : "",
      task === "onboard"
        ? "TASK: The messages are the onboarding Q&A. Build the user's profile from their free-form answers (unknown spice -> 1) and return it in profile_update. reply: a 1-2 sentence friendly summary of what you saved, then tell them they can change preferences anytime just by telling you in the chat, then invite them to snap a photo of a menu. quick_replies: []"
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
      out = offlineReply(task, messages, context, profile);
    }

    let saved = false;
    const pu = out.profile_update;
    if (pu && typeof pu === "object") {
      const row = {
        id: user.id,
        spice: Math.max(0, Math.min(3, Math.round(Number(pu.spice ?? profile?.spice ?? 1)))),
        allergies: (Array.isArray(pu.allergies) ? pu.allergies : []).filter((a: string) => ALLERGENS.includes(a)),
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
