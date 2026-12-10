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
