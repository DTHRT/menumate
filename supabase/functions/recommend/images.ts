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

const QUALIFIER_TOKENS = new Set([
  "house", "housemade", "homemade", "handmade", "chef", "chefs", "signature",
  "special", "specialty", "original", "traditional", "authentic", "classic",
  "famous", "premium", "select", "selected", "aged", "fresh", "extra", "addon",
  "refill", "bonus", "set", "combo", "serving", "servings", "portion", "portions",
  "plate", "bowl", "cup", "glass", "bottle", "draft", "can", "piece", "pieces",
  "pcs", "pc", "single", "double", "triple", "half", "full", "large", "medium",
  "small", "regular", "mini", "jumbo", "king", "xl", "xxl", "style", "recipe",
  "by", "the", "of", "with", "in", "a", "an", "and", "or", "for", "our", "my",
  "korean", "hanwoo", "domestic", "us", "usa", "prime", "grade", "percent",
  "abv", "proof", "vol", "seasoned", "marinated", "la",
]);

const TOKEN_SYNONYMS: Record<string, string> = {
  jjigae: "stew",
  chigae: "stew",
  jigae: "stew",
  ramyeon: "ramen",
  ramyun: "ramen",
  topokki: "tteokbokki",
  dukbokki: "tteokbokki",
  samgyupsal: "samgyeopsal",
  kalbi: "galbi",
  naengmyun: "naengmyeon",
  donkatsu: "tonkatsu",
  gyoza: "dumpling",
  mandu: "dumpling",
  dumplings: "dumpling",
  noodle: "noodles",
  rib: "ribs",
  wing: "wings",
};

const CANONICAL_FAMILIES: [RegExp, string][] = [
  [/^(?:kimchi)-(?:stew|soup)$/, "kimchi-stew"],
  [/^(?:doenjang|soybean-paste|fermented-soybean)-(?:stew|soup)$/, "doenjang-stew"],
  [/^(?:sundubu|soondubu|soft-tofu)-(?:stew|soup)$/, "sundubu-stew"],
  [/^(?:budae|army-base|army)-(?:stew|soup)$/, "budae-stew"],
  [/^(?:grilled-)?pork-belly$/, "samgyeopsal"],
  [/^(?:dwaeji|pork)-(?:galbi|ribs)$/, "pork-galbi"],
  [/^(?:so|beef)-(?:short-)?(?:galbi|ribs)$/, "beef-galbi"],
  [/^cold-(?:buckwheat-)?noodles$/, "naengmyeon"],
  [/^spicy-cold-(?:buckwheat-)?noodles$/, "bibim-naengmyeon"],
  [/^(?:steamed|white|plain)-rice$/, "steamed-rice"],
  [/^(?:scorched|crispy)-rice$/, "nurungji"],
];

const DISH_TYPE_HEADS = new Set([
  "stew", "soup", "noodles", "ramen", "rice", "pancake", "salad",
  "dumpling", "galbi", "ribs", "belly", "samgyeopsal", "bulgogi",
  "bibimbap", "tteokbokki", "tonkatsu", "curry", "pasta", "pizza",
  "burger", "steak", "taco", "sushi", "sashimi", "cake", "tiramisu",
  "beer", "soju", "wine", "makgeolli", "tea", "coffee", "espresso", "soda", "water",
]);

export function normalizeSlug(s: string): string {
  return s
    .replace(/\s*\(.*?\)/g, "")
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-+|-+$/g, "");
}

/**
 * Strips possessives ("Kim's", "Grandma's"), recipe/style/house qualifiers,
 * and weights/sizes/counts/ABV so variants of the same dish share one
 * canonical illustration key without merging distinct dishes.
 */
export function canonicalSlug(s: string): string {
  if (!s) return "";
  const cleaned = s
    .replace(/\s*\(.*?\)/g, " ")
    .replace(/\b[a-zA-Z]+(?:'s|’s)\b/g, " ")
    .replace(/\b\d+(?:\.\d+)?\s*(?:kg|g|mg|ml|l|oz|lb|lbs|cm|pcs|pc|ea|%)\b/gi, " ")
    .replace(/\b\d+\s*[-~]\s*\d+\b/g, " ")
    .replace(/\b\d+\b/g, " ")
    .toLowerCase();

  const rawTokens = cleaned.split(/[^a-z0-9]+/).filter(Boolean);
  const filtered: string[] = [];
  for (const tok of rawTokens) {
    const mapped = TOKEN_SYNONYMS[tok] ?? tok;
    if (QUALIFIER_TOKENS.has(mapped)) continue;
    if (filtered[filtered.length - 1] !== mapped) filtered.push(mapped);
  }
  const joined = filtered.join("-");
  if (!joined) return normalizeSlug(s);

  for (const [pattern, family] of CANONICAL_FAMILIES) {
    if (pattern.test(joined)) return family;
  }
  return joined;
}

export function cleanOriginalName(original: string): string {
  return original
    .replace(/\s*\(.*?\)/g, " ")
    .replace(/\d+(?:\.\d+)?\s*(?:kg|g|ml|l|인분|잔|병|도|%)/gi, " ")
    .replace(/(?:^|\s)(?:특선|원조|전통|수제|명품|최상급|선별|숙성|국내산|미국산|한우|한돈|고기추가|추가|곱배기)(?=\s|$)/g, " ")
    .replace(/\s+/g, " ")
    .trim()
    .toLowerCase();
}

function canonicalCoreTokens(s: string): Set<string> {
  return new Set(canonicalSlug(s).split("-").filter((t) => t.length >= 2));
}

function isCompatibleDishFamily(a: Set<string>, b: Set<string>): boolean {
  if (a.size === 0 || b.size === 0) return false;
  let overlap = 0;
  for (const t of a) if (b.has(t)) overlap++;
  if (overlap === 0) return false;

  // Never cross distinct dish-type heads (e.g. kimchi-stew vs kimchi-fried-rice).
  const headsA = [...a].filter((t) => DISH_TYPE_HEADS.has(t));
  const headsB = [...b].filter((t) => DISH_TYPE_HEADS.has(t));
  if (headsA.length > 0 && headsB.length > 0 && !headsA.some((h) => headsB.includes(h))) {
    return false;
  }

  const smaller = Math.min(a.size, b.size);
  const union = a.size + b.size - overlap;
  // Exact subset of the canonical dish name (e.g. "kimchi-stew" inside "pork-kimchi-stew")
  if (smaller >= 2 && overlap === smaller) return true;
  // Single-word iconic dish (e.g. "bibimbap" inside "dolsot-bibimbap", "soju" inside "distilled-soju")
  if (smaller === 1 && overlap === 1 && (headsA.length > 0 || headsB.length > 0)) return true;
  // High Jaccard overlap for longer variant names
  return overlap >= 2 && overlap / union >= 0.66;
}

function candidateTerms(english: string, original: string, wikiTitle: string): string[] {
  const raw = [english, original, wikiTitle]
    .map((s) => s.replace(/\s*\(.*?\)/g, "").trim().toLowerCase())
    .filter(Boolean);
  const cleanOrig = cleanOriginalName(original);
  const slugs = [english, wikiTitle].map(normalizeSlug).filter(Boolean);
  const canonicals = [english, wikiTitle].map(canonicalSlug).filter(Boolean);
  return [...new Set([...raw, ...(cleanOrig ? [cleanOrig] : []), ...slugs, ...canonicals])];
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

  const exactSlug = normalizeSlug(english || wikiTitle);
  const canonSlug = canonicalSlug(english || wikiTitle);
  const lookupSlugs = [...new Set([exactSlug, canonSlug].filter(Boolean))];

  if (lookupSlugs.length > 0) {
    const { data } = await sb
      .from("dish_images")
      .select("slug, public_url")
      .in("slug", lookupSlugs)
      .eq("status", "ready")
      .neq("public_url", "")
      .limit(2);
    if (data && data.length > 0) {
      const exactHit = data.find((r) => r.slug === exactSlug) ?? data[0];
      if (exactHit?.public_url) return exactHit.public_url;
    }
  }

  const cleanOrig = cleanOriginalName(original);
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

  // Variant-family fallback: share an existing ready studio illustration when
  // the canonical dish family matches (e.g. "Kim's Kimchi Stew" -> "kimchi-stew").
  const queryTokens = canonicalCoreTokens(english || wikiTitle);
  if (queryTokens.size > 0) {
    const { data: readyRows } = await sb
      .from("dish_images")
      .select("slug, english_name, public_url")
      .eq("status", "ready")
      .neq("public_url", "")
      .limit(500);
    if (readyRows && readyRows.length > 0) {
      let bestUrl: string | null = null;
      let bestScore = 0;
      for (const row of readyRows) {
        const rowTokens = canonicalCoreTokens(row.english_name || row.slug);
        if (!isCompatibleDishFamily(queryTokens, rowTokens)) continue;
        let overlap = 0;
        for (const t of queryTokens) if (rowTokens.has(t)) overlap++;
        const score = overlap / (queryTokens.size + rowTokens.size - overlap);
        if (score > bestScore && row.public_url) {
          bestScore = score;
          bestUrl = row.public_url;
        }
      }
      if (bestUrl) return bestUrl;
    }
  }

  return null;
}

async function generateAndCache(
  english: string,
  original: string,
  wikiTitle: string,
  description: string,
): Promise<string | null> {
  const existing = await lookupInDb(english, original, wikiTitle);
  if (existing) return existing;

  const openaiKey = Deno.env.get("OPENAI_API_KEY");
  const sb = getServiceClient();
  const sbUrl = Deno.env.get("SUPABASE_URL");
  if (!openaiKey || !sb || !sbUrl) return null;

  const slug = canonicalSlug(english || wikiTitle || original) || normalizeSlug(english || wikiTitle || original);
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
    const slug = canonicalSlug(english || original) || normalizeSlug(english || original);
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
 * reuses any existing ready canonical illustration before calling OpenAI,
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
        const eng = row.english_name ?? "";
        const orig = row.original_name ?? "";
        const sharedUrl = await lookupInDb(eng, orig, "");
        if (sharedUrl) {
          await sb
            .from("dish_images")
            .update({
              public_url: sharedUrl,
              status: "ready",
              updated_at: new Date().toISOString(),
            })
            .eq("slug", row.slug);
          return sharedUrl;
        }
        const url = await generateAndCache(eng, orig, "", row.description ?? "");
        if (url && row.slug !== (canonicalSlug(eng || orig) || normalizeSlug(eng || orig))) {
          await sb
            .from("dish_images")
            .update({
              public_url: url,
              status: "ready",
              updated_at: new Date().toISOString(),
            })
            .eq("slug", row.slug);
        } else if (!url) {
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
