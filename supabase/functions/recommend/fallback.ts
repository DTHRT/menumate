import { SAMPLE } from "./sample.ts";

type Profile = { spice?: number; allergies?: string[]; diet?: string; favorites?: string[]; dislikes?: string[]; notes?: string } | null;

const MEATY: Record<string, string[]> = {
  vegetarian: ["meat", "pork", "beef", "chicken", "seafood"],
  vegan: ["meat", "pork", "beef", "chicken", "seafood"],
  pescatarian: ["meat", "pork", "beef", "chicken"],
  halal: ["pork"],
  "no pork": ["pork"],
  "no beef": ["beef"],
};

// Keyword picks over an already-read menu, used for "show me other options / I want soup" when OpenAI is down.
// deno-lint-ignore no-explicit-any
export function offlineRepick(dishes: any[], profile: Profile, request: string, exclude: number[]) {
  const spice = profile?.spice ?? 1;
  const allergies = profile?.allergies ?? [];
  const syn: Record<string, string> = { суп: "soup stew", soup: "soup stew jjigae tang guk", лапш: "noodle", noodle: "noodle", мяс: "meat pork beef", рис: "rice", rice: "rice bap", остр: "spicy", рыб: "fish", курин: "chicken", веге: "vegetable tofu" };
  const req = request.toLowerCase();
  const words = [...req.split(/[^a-zа-я]+/).filter((w) => w.length > 2), ...Object.entries(syn).filter(([k]) => req.includes(k)).flatMap(([, v]) => v.split(" "))];
  const scored = dishes.map((d, index) => {
    const text = `${d.english_name} ${d.description}`.toLowerCase();
    const hits = words.filter((w) => text.includes(w)).length;
    const safe = !(d.allergens ?? []).some((a: string) => allergies.includes(a)) && (d.spice ?? 0) <= spice;
    return { index, d, hits, score: hits * 20 + (safe ? 50 : 0) - (exclude.includes(index) ? 100 : 0) + Math.random() };
  }).sort((a, b) => b.score - a.score).slice(0, 3);
  return scored.map(({ index, d, hits }) => ({
    index,
    reason: `${hits ? `Matches "${request}"` : "Something different"}${(d.spice ?? 0) <= spice ? ", fits your spice level" : ""}${allergies.length ? `, free of ${allergies.join(", ").toLowerCase()}` : ""}.`,
    ingredients: [], story: "", people_say: "", wiki_title: d.english_name,
  }));
}

// Rule-based picks over the cached sample menu, used when OpenAI is unavailable.
export function samplePicks(profile: Profile, ordered: string[]) {
  const spice = profile?.spice ?? 1;
  const allergies = profile?.allergies ?? [];
  const diet = (profile?.diet ?? "none").toLowerCase();
  const banned = Object.entries(MEATY).filter(([k]) => diet.includes(k)).flatMap(([, v]) => v);
  const words = (xs: string[] = []) => xs.flatMap((x) => x.toLowerCase().split(/[^a-z]+/)).filter((w) => w.length > 2);
  const favs = [...words(profile?.favorites), ...words([profile?.notes ?? ""])];
  const dislikes = words(profile?.dislikes);
  const dishes = SAMPLE.dishes.map((d) => ({ ...d, allergens: [...d.allergens], ingredients: [...d.ingredients], contains: [...d.contains] }));

  const scored = dishes.map((d, index) => {
    const text = `${d.english_name} ${d.description} ${d.ingredients.join(" ")} ${d.contains.join(" ")}`.toLowerCase();
    const allergenHit = d.allergens.filter((a) => allergies.includes(a));
    const ok = !allergenHit.length && d.spice <= spice && !d.contains.some((c) => banned.includes(c)) && !dislikes.some((w) => text.includes(w));
    const liked = favs.filter((w) => text.includes(w.replace(/s$/, "")));
    const again = ordered.some((o) => o && (o.includes(d.original_name) || o.toLowerCase().includes(d.english_name.toLowerCase())));
    return { index, d, ok, liked: [...new Set(liked)], again, score: (ok ? 100 : 0) + liked.length * 10 + (again ? -5 : 0) + d.spice };
  }).sort((a, b) => b.score - a.score);

  const top_picks = scored.slice(0, 3).map(({ index, d, liked, again }) => {
    const bits = [
      liked.length ? `You love ${liked.slice(0, 2).join(" & ")}` : "",
      d.spice <= spice ? (d.spice === 0 ? "not spicy at all" : `spice ${d.spice}/3 fits your tolerance`) : "",
      allergies.length ? `free of ${allergies.join(", ").toLowerCase()}` : "",
      again ? "a new take on what you ordered before" : "",
    ].filter(Boolean);
    const reason = bits.length ? bits.join(", ").replace(/^./, (c) => c.toUpperCase()) + "." : "A classic Korean favorite that's easy to love.";
    return { index, reason, ingredients: d.ingredients, story: d.story, people_say: d.people_say, wiki_title: d.wiki_title, image: d.image ?? undefined };
  });

  return {
    restaurant_language: SAMPLE.restaurant_language,
    currency: SAMPLE.currency,
    country: SAMPLE.country,
    dishes: dishes.map(({ ingredients: _i, story: _s, people_say: _p, wiki_title: _w, image: _im, contains: _c, ...d }) => d),
    top_picks,
    offline: true,
  };
}
