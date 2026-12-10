const cache = new Map<string, Promise<string | null>>();

export function wikiImage(title: string) {
  const t = title.replace(/\s*\(.*?\)/g, "").trim();
  if (!cache.has(t)) {
    cache.set(t, fetch(`https://en.wikipedia.org/api/rest_v1/page/summary/${encodeURIComponent(t.replace(/ /g, "_"))}`)
      .then((r) => (r.ok ? r.json() : null))
      .then((w) => w?.thumbnail?.source || null)
      .catch(() => null));
  }
  return cache.get(t)!;
}
