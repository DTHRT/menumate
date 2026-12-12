import { createClient } from "npm:@supabase/supabase-js@2";

const STYLE_PROMPT = (dish: string, orig: string, desc: string) =>
  `Editorial studio food photography of ${dish}${orig ? ` (${orig})` : ""}${desc ? `, ${desc}` : ""}. ` +
  `Served cleanly on a single minimalist matte white ceramic plate or bowl centered on a soft warm light-cream stone surface. ` +
  `45-degree angle, soft diffused natural daylight, shallow depth of field, vibrant appetizing fresh colors, ultra-clean uncluttered composition. ` +
  `No text, no watermarks, no hands, no people, no menu cards, no messy background.`;

const memCache = new Map<string, Promise<string | null>>();

function getServiceClient() {
  const url = Deno.env.get("SUPABASE_URL");
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !key) return null;
  return createClient(url, key, { auth: { persistSession: false } });
}

export function normalizeSlug(s: string): string {
  return s
    .replace(/\s*\(.*?\)/g, "")
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-+|-+$/g, "");
}

function candidateTerms(english: string, original: string, wikiTitle: string): string[] {
  const raw = [english, original, wikiTitle]
    .map((s) => s.replace(/\s*\(.*?\)/g, "").trim().toLowerCase())
    .filter(Boolean);
  const slugs = [english, wikiTitle].map(normalizeSlug).filter(Boolean);
  return [...new Set([...raw, ...slugs])];
}

async function lookupInDb(
  english: string,
  original: string,
  wikiTitle: string,
): Promise<string | null> {
  const sb = getServiceClient();
  if (!sb) return null;

  const terms = candidateTerms(english, original, wikiTitle);
  if (terms.length === 0) return null;

  const slug = normalizeSlug(english || wikiTitle);
  if (slug) {
    const { data } = await sb
      .from("dish_images")
      .select("public_url")
      .eq("slug", slug)
      .maybeSingle();
    if (data?.public_url) return data.public_url;
  }

  // Exact match on original_name (e.g. Korean/Japanese/Chinese menu text)
  const cleanOrig = original.replace(/\s*\(.*?\)/g, "").trim();
  if (cleanOrig) {
    const { data } = await sb
      .from("dish_images")
      .select("public_url")
      .ilike("original_name", cleanOrig)
      .limit(1)
      .maybeSingle();
    if (data?.public_url) return data.public_url;
  }

  // Overlap match on aliases array (e.g. "Doenjang Stew" -> "doenjang-jjigae")
  const { data: aliasHits } = await sb
    .from("dish_images")
    .select("public_url")
    .overlaps("aliases", terms)
    .limit(1);
  if (aliasHits?.[0]?.public_url) return aliasHits[0].public_url;

  return null;
}

async function generateAndCache(
  english: string,
  original: string,
  wikiTitle: string,
  description: string,
): Promise<string | null> {
  const openaiKey = Deno.env.get("OPENAI_API_KEY");
  const sb = getServiceClient();
  const sbUrl = Deno.env.get("SUPABASE_URL");
  if (!openaiKey || !sb || !sbUrl) return null;

  const slug = normalizeSlug(english || wikiTitle || original);
  if (!slug) return null;

  try {
    const res = await fetch("https://api.openai.com/v1/images/generations", {
      method: "POST",
      headers: {
        Authorization: `Bearer ${openaiKey}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        model: "gpt-image-2",
        prompt: STYLE_PROMPT(english || original, original, description),
        size: "1024x1024",
        quality: "medium",
      }),
      signal: AbortSignal.timeout(45000),
    });
    if (!res.ok) return null;
    const data = await res.json();
    const item = data?.data?.[0];

    let bytes: Uint8Array | null = null;
    if (item?.b64_json) {
      const bin = atob(item.b64_json);
      bytes = new Uint8Array(bin.length);
      for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
    } else if (item?.url) {
      const imgRes = await fetch(item.url, { signal: AbortSignal.timeout(20000) });
      if (imgRes.ok) bytes = new Uint8Array(await imgRes.arrayBuffer());
    }
    if (!bytes || bytes.length === 0) return null;

    const storagePath = `dishes/${slug}.png`;
    const { error: upErr } = await sb.storage
      .from("dish-images")
      .upload(storagePath, bytes, { contentType: "image/png", upsert: true });
    if (upErr) return null;

    const publicUrl = `${sbUrl}/storage/v1/object/public/dish-images/${storagePath}`;
    const aliases = candidateTerms(english, original, wikiTitle);

    await sb.from("dish_images").upsert({
      slug,
      english_name: english || original,
      original_name: original,
      aliases,
      storage_path: storagePath,
      public_url: publicUrl,
      style_version: "plate-v1",
    });

    return publicUrl;
  } catch {
    return null;
  }
}

/**
 * Resolves a unified studio plate photo for a dish:
 * 1. Matches against our Supabase `dish_images` DB first (slug, original_name, aliases).
 * 2. If unseen and `generateIfMissing` is true, generates once via OpenAI in our studio plate
 *    style, stores in Supabase Storage `dish-images`, and indexes in `public.dish_images`.
 * Never falls back to random Wikipedia/Wikimedia photos.
 */
export function dishImage(
  english: string,
  original = "",
  wikiTitle = "",
  description = "",
  generateIfMissing = false,
): Promise<string | null> {
  const key = `${english}|${original}|${wikiTitle}|${generateIfMissing ? "gen" : "db"}`;
  if (!memCache.has(key)) {
    memCache.set(
      key,
      (async () => {
        const hit = await lookupInDb(english, original, wikiTitle);
        if (hit) return hit;
        if (generateIfMissing) {
          return await generateAndCache(english, original, wikiTitle, description);
        }
        return null;
      })(),
    );
  }
  return memCache.get(key)!;
}

export const wikiImage = (english: string, original = "") => dishImage(english, original);
