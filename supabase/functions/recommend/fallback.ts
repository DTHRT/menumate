import { SAMPLE } from "./sample.ts";
import { dishViolatesProfile, type UserProfile } from "./diet.ts";

// Keyword picks over an already-read menu, used when OpenAI is down or returns nothing.
// Strictly respects diet & allergies — returns fewer than 3 (or 0) rather than violating diet.
// deno-lint-ignore no-explicit-any
export function offlineRepick(dishes: any[], profile: UserProfile, request: string, exclude: number[], userLanguage = "") {
  const spice = profile?.spice ?? 1;
  const allergies = profile?.allergies ?? [];
  const syn: Record<string, string> = {
    суп: "soup stew jjigae tang guk",
    soup: "soup stew jjigae tang guk",
    국물: "soup stew jjigae tang guk",
    수프: "soup stew jjigae tang guk",
    찌개: "soup stew jjigae tang guk",
    лапш: "noodle naengmyeon japchae",
    noodle: "noodle naengmyeon japchae",
    мяс: "meat pork beef chicken",
    рис: "rice bap bibimbap",
    rice: "rice bap bibimbap",
    остр: "spicy",
    рыб: "fish seafood",
    курин: "chicken",
    веге: "vegetable tofu",
  };
  const req = request.trim().toLowerCase();
  const isGenericOther =
    !req ||
    req === "different dishes" ||
    /^(other(\s+options|\s+dishes)?|different(\s+options|\s+dishes)?|more\s+options|something\s+else|другие(\s+варианты|\s+блюда)?|другое|ещ[её]\s+варианты|покажи\s+другое|что-?нибудь\s+другое|다른\s*(메뉴(\s*보기)?|옵션|요리))$/.test(req);
  const words = isGenericOther
    ? []
    : [
        ...req.split(/[^a-zа-яё가-힣]+/i).filter((w) => w.length > 2),
        ...Object.entries(syn).filter(([k]) => req.includes(k)).flatMap(([, v]) => v.split(" ")),
      ];

  const eligible = dishes
    .map((d, index) => ({ index, d }))
    .filter(({ d }) => !dishViolatesProfile(d, profile));

  const scored = eligible
    .map(({ index, d }) => {
      const text = `${d.english_name ?? ""} ${d.original_name ?? ""} ${d.description ?? ""}`.toLowerCase();
      const hits = words.filter((w) => text.includes(w)).length;
      const spiceOk = (d.spice ?? 0) <= spice;
      return {
        index,
        d,
        hits,
        score: hits * 25 + (spiceOk ? 40 : 0) - (exclude.includes(index) ? 100 : 0),
      };
    })
    .filter((item) => (words.length > 0 ? item.hits > 0 : !exclude.includes(item.index)))
    .sort((a, b) => b.score - a.score)
    .slice(0, 3);

  const lang = String(userLanguage || "").trim().toLowerCase();
  return scored.map(({ index, d, hits }) => {
    let reason: string;
    if (lang === "russian") {
      reason = `${hits ? `Подходит под «${request}»` : "Подходит под ваш вкус"}${(d.spice ?? 0) <= spice ? ", комфортная острота" : ""}${allergies.length ? `, без ${allergies.join("/").toLowerCase()}` : ""}.`;
    } else if (lang === "korean") {
      reason = `${hits ? `"${request}" 요청에 잘 맞아요` : "취향에 잘 맞아요"}${(d.spice ?? 0) <= spice ? ", 맵기도 적당해요" : ""}${allergies.length ? `, ${allergies.join("/").toLowerCase()} 제외` : ""}.`;
    } else {
      reason = `${hits ? `Matches "${request}"` : "Fits your taste"}${(d.spice ?? 0) <= spice ? ", mild enough" : ""}${allergies.length ? `, no ${allergies.join("/").toLowerCase()}` : ""}.`;
    }
    return {
      index,
      reason,
      ingredients: [],
      story: "",
      people_say: "",
      wiki_title: d.english_name,
    };
  });
}

// Rule-based picks over the cached sample menu, used when OpenAI is unavailable.
export function samplePicks(profile: UserProfile, ordered: string[]) {
  const spice = profile?.spice ?? 1;
  const allergies = profile?.allergies ?? [];
  const words = (xs: string[] = []) => xs.flatMap((x) => x.toLowerCase().split(/[^a-z]+/)).filter((w) => w.length > 2);
  const favs = [...words(profile?.favorites), ...words([profile?.notes ?? ""])];
  const dislikes = words(profile?.dislikes);
  const dishes = SAMPLE.dishes.map((d) => ({ ...d, allergens: [...d.allergens], ingredients: [...d.ingredients], contains: [...d.contains] }));

  const scored = dishes
    .map((d, index) => {
      const text = `${d.english_name} ${d.description} ${d.ingredients.join(" ")} ${d.contains.join(" ")}`.toLowerCase();
      const violation = dishViolatesProfile(d, profile, d.ingredients);
      const ok = !violation && d.spice <= spice && !dislikes.some((w) => text.includes(w));
      const liked = favs.filter((w) => text.includes(w.replace(/s$/, "")));
      const again = ordered.some((o) => o && (o.includes(d.original_name) || o.toLowerCase().includes(d.english_name.toLowerCase())));
      return { index, d, violation, ok, liked: [...new Set(liked)], again, score: (ok ? 100 : 0) + liked.length * 10 + (again ? -5 : 0) + d.spice };
    })
    .filter((item) => !item.violation)
    .sort((a, b) => b.score - a.score);

  const top_picks = scored.slice(0, 3).map(({ index, d, liked }) => {
    const bits = [
      liked.length ? `Matches ${liked.slice(0, 2).join(" & ")}` : "",
      d.spice <= spice ? (d.spice === 0 ? "mild" : `spice ${d.spice}/3`) : "",
      allergies.length ? `no ${allergies.join("/").toLowerCase()}` : "",
    ].filter(Boolean);
    const reason = bits.length ? bits.join(", ").replace(/^./, (c) => c.toUpperCase()) + "." : "Fits your taste profile.";
    return { index, reason, ingredients: d.ingredients, story: d.story, people_say: d.people_say, wiki_title: d.wiki_title, image: d.image ?? undefined };
  });

  return {
    restaurant_language: SAMPLE.restaurant_language,
    currency: SAMPLE.currency,
    country: SAMPLE.country,
    dishes: dishes.map(({ ingredients: _i, story: _s, people_say: _p, wiki_title: _w, image: _im, ...d }) => d),
    top_picks,
    offline: true,
  };
}
