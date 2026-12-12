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
      .eq("status", "ready")
      .neq("public_url", "")
      .maybeSingle();
    if (data?.public_url) return data.public_url;
  }

  const cleanOrig = original.replace(/\s*\(.*?\)/g, "").trim();
  if (cleanOrig) {
    const { data } = await sb
      .from("dish_images")
      .select("public_url")
      .ilike("original_name", cleanOrig)
      .eq("status", "ready")
      .neq("public_url", "")
      .limit(1)
      .maybeSingle();
    if (data?.public_url) return data.public_url;
  }

  const { data: aliasHits } = await sb
    .from("dish_images")
    .select("public_url")
    .overlaps("aliases", terms)
    .eq("status", "ready")
    .neq("public_url", "")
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
      signal: AbortSignal.timeout(55000),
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
    const now = new Date().toISOString();

    await sb.from("dish_images").upsert({
      slug,
      english_name: english || original,
      original_name: original,
      description,
      aliases,
      storage_path: storagePath,
      public_url: publicUrl,
      style_version: "plate-v1",
      status: "ready",
      last_seen_at: now,
      updated_at: now,
    });

    return publicUrl;
  } catch {
    return null;
  }
}

/**
 * Resolves a unified studio plate photo for a dish:
 * 1. Matches against our Supabase `dish_images` DB first (`status = 'ready'`).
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

/**
 * Background worker invoked via `EdgeRuntime.waitUntil(...)` after every scan:
 * ensures EVERY dish on the scanned menu is tracked in `public.dish_images` and
 * generates missing studio plate photos in small parallel batches.
 */
// deno-lint-ignore no-explicit-any
export async function generateMissingForDishes(dishes: any[], concurrency = 5): Promise<void> {
  if (!Array.isArray(dishes) || dishes.length === 0) return;

  const missing: { english: string; original: string; description: string }[] = [];
  const seenSlugs = new Set<string>();

  for (const d of dishes) {
    const english = String(d?.english_name ?? "").trim();
    const original = String(d?.original_name ?? "").trim();
    const description = String(d?.description ?? "").trim();
    const slug = normalizeSlug(english || original);
    if (!slug || seenSlugs.has(slug)) continue;
    seenSlugs.add(slug);

    const existing = await lookupInDb(english, original, "");
    if (!existing) {
      missing.push({ english, original, description });
    }
  }

  for (let i = 0; i < missing.length; i += concurrency) {
    const batch = missing.slice(i, i + concurrency);
    await Promise.all(
      batch.map((item) => generateAndCache(item.english, item.original, "", item.description)),
    );
  }
}

/**
 * Drains up to `limit` pending rows in `public.dish_images` (ordered by most recently seen).
 * Atomically marks claimed rows as `generating` to prevent duplicate work across cron ticks,
 * and recovers any rows stuck in `generating` for >3 minutes.
 */
export async function drainPendingImages(limit = 6): Promise<{ processed: number; ready: number }> {
  const sb = getServiceClient();
  if (!sb) return { processed: 0, ready: 0 };

  const staleCutoff = new Date(Date.now() - 3 * 60 * 1000).toISOString();
  await sb
    .from("dish_images")
    .update({ status: "pending", updated_at: new Date().toISOString() })
    .eq("status", "generating")
    .lt("updated_at", staleCutoff);

  const { data: pending } = await sb
    .from("dish_images")
    .select("slug, english_name, original_name, description")
    .eq("status", "pending")
    .order("last_seen_at", { ascending: false })
    .limit(limit);

  if (!pending || pending.length === 0) return { processed: 0, ready: 0 };

  const slugs = pending.map((r) => r.slug);
  await sb
    .from("dish_images")
    .update({ status: "generating", updated_at: new Date().toISOString() })
    .in("slug", slugs)
    .eq("status", "pending");

  let ready = 0;
  for (let i = 0; i < pending.length; i += 3) {
    const batch = pending.slice(i, i + 3);
    const results = await Promise.all(
      batch.map(async (row) => {
        const url = await generateAndCache(
          row.english_name ?? "",
          row.original_name ?? "",
          "",
          row.description ?? "",
        );
        if (!url) {
          await sb
            .from("dish_images")
            .update({ status: "pending", updated_at: new Date().toISOString() })
            .eq("slug", row.slug)
            .eq("status", "generating");
        }
        return url;
      }),
    );
    ready += results.filter(Boolean).length;
  }
  return { processed: pending.length, ready };
}

export const wikiImage = (english: string, original = "") => dishImage(english, original);
