const H = { "User-Agent": "MenuMate/1.0 (https://menumate-gamma.vercel.app)" };
const UA_FOOD = /dish|food|soup|stew|cuisine|noodle|porridge|rice|pancake|dumpling|salad|bread|cake|dessert|drink|beverage|snack|sauce|curry|barbecue|kebab|sandwich|pasta|sushi|liquor|tea\b|coffee|wine|beer|spirit/i;
const BAD_FILE = /ingredient|logo|map|diagram|raw|living|market|sign|menu|\.svg|\.png/i;
const NOT_DISH = /paste|condiment|ingredient|species|genus|plant|animal|seasoning|spice\b|sauce/i;
const cache = new Map<string, Promise<string | null>>();

const clean = (s: string) => s.replace(/\s*\(.*?\)/g, "").trim();

async function wikiLead(title: string) {
  const r = await fetch(`https://en.wikipedia.org/api/rest_v1/page/summary/${encodeURIComponent(clean(title).replace(/ /g, "_"))}`, { headers: H, signal: AbortSignal.timeout(3000) });
  if (!r.ok) return null;
  const w = await r.json();
  const about = `${w.description ?? ""} ${w.extract?.slice(0, 200) ?? ""}`;
  return UA_FOOD.test(about) && !NOT_DISH.test(w.description ?? "") ? w.thumbnail?.source ?? null : null;
}

async function commons(q: string) {
  const u = `https://commons.wikimedia.org/w/api.php?action=query&format=json&origin=*&generator=search&gsrnamespace=6&gsrlimit=6&gsrsearch=${encodeURIComponent(`${clean(q)} filetype:bitmap`)}&prop=imageinfo&iiprop=url&iiurlwidth=400`;
  const r = await fetch(u, { headers: H, signal: AbortSignal.timeout(3000) });
  if (!r.ok) return null;
  const pages = Object.values((await r.json()).query?.pages ?? {}) as { title: string; index: number; imageinfo?: { thumburl?: string }[] }[];
  const hit = pages.sort((a, b) => a.index - b.index).find((p) => !BAD_FILE.test(p.title) && p.imageinfo?.[0]?.thumburl);
  return hit?.imageinfo?.[0]?.thumburl ?? null;
}

// Best-effort photo of the dish itself: the Wikipedia lead image only when the article is about food, else a Commons photo search.
export function dishImage(english: string, original = "", wikiTitle = "") {
  const key = `${english}|${original}|${wikiTitle}`;
  if (!cache.has(key)) {
    cache.set(key, (async () => {
      for (const f of [() => wikiLead(english), () => (wikiTitle && wikiTitle !== english ? wikiLead(wikiTitle) : null), () => commons(`${english} food`), () => (original ? commons(original) : null)]) {
        try { const src = await f(); if (src) return src; } catch { /* next */ }
      }
      return null;
    })());
  }
  return cache.get(key)!;
}

export const wikiImage = (english: string, original = "") => dishImage(english, original);
