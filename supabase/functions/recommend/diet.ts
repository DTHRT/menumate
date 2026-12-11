export type UserProfile = {
  spice?: number;
  allergies?: string[];
  diet?: string;
  favorites?: string[];
  dislikes?: string[];
  notes?: string;
} | null;

// deno-lint-ignore no-explicit-any
export type DishRecord = Record<string, any>;

const POULTRY_RE = /\b(chicken|turkey|duck|poultry|hen|wings?|samgyetang|dakgalbi|dak ?galbi|dakdoritang|yangnyeom|chimaek)\b|삼계탕|닭갈비|닭|치킨|오리/i;
const BEEF_RE = /\b(beef|steak|brisket|oxtail|veal|bulgogi|galbi|galbitang|seolleongtang|gomtang|yukgaejang|hanwoo|chadol|kalbi|short ribs?)\b|불고기|갈비|갈비탕|설렁탕|곰탕|육개장|소고기|쇠고기|한우/i;
const PORK_RE = /\b(pork|bacon|ham|sausage|lard|prosciutto|pancetta|samgyeopsal|jeyuk|bossam|jokbal|gamjatang|tonkatsu|donkatsu|sundae|chashu|char siu|carnitas)\b|삼겹살|제육|보쌈|족발|감자탕|돈까스|돈가스|돼지|순대|베이컨|햄/i;
const OTHER_MEAT_RE = /\b(meat|lamb|mutton|venison|goat|rabbit|offal|tripe|intestine|gopchang|makchang|bone broth|meat broth|beef broth|chicken broth|pork broth)\b|고기|곱창|막창|육수|양고기/i;
const SEAFOOD_RE = /\b(seafood|fish|shrimp|prawns?|crabs?|lobsters?|clams?|mussels?|oysters?|squid|octopus|calamari|anchov(?:y|ies)|salmon|tuna|mackerel|cod|eel|scallops?|shellfish|caviar|roe|haemul|ojingeo|nakji|jjamppong|eomuk|fish ?cakes?)\b|해물|새우|조개|오징어|낙지|문어|생선|어묵|멸치|굴|게|전복|고등어|연어|참치/i;

// Deterministic inference for all 9 canonical allergens
const ALLERGEN_RULES: [string, RegExp][] = [
  ["Peanuts", /\b(peanuts?|satay|pad thai|kung pao|peanut butter|peanut sauce)\b|땅콩/i],
  ["Tree nuts", /\b(tree ?nuts?|almonds?|walnuts?|cashews?|pistachios?|hazelnuts?|pecans?|macadamia|pine ?nuts?|chestnuts?|pesto|praline)\b|아몬드|호두|캐슈|피스타치오|잣|밤|견과/i],
  ["Shellfish", /\b(shellfish|shrimp|prawns?|crab|lobster|clams?|mussels?|oysters?|squid|octopus|calamari|scallops?|crawfish|crayfish|krill|haemul|ojingeo|nakji|jjamppong|seafood)\b|해물|새우|조개|오징어|낙지|문어|굴|게|전복/i],
  ["Fish", /\b(fish|fish ?cakes?|fish ?sauce|anchov(?:y|ies)|salmon|tuna|mackerel|cod|eel|sardines?|bonito|dashi|sashimi|eomuk|myeolchi|katsuobushi)\b|생선|어묵|멸치|고등어|연어|참치|장어|젓갈/i],
  ["Dairy", /\b(dairy|milk|cheese|cream|butter|yogurt|yoghurt|whey|casein|mozzarella|parmesan|cheddar|ricotta|paneer|ghee|alfredo|carbonara|latte|cappuccino|ice ?cream)\b|치즈|우유|크림|버터|요거트/i],
  ["Eggs", /\b(eggs?|omelette|omelet|mayo|mayonnaise|custard|meringue|carbonara|gyeran|tamago|bibimbap|pajeon|sundubu|naengmyeon|gimbap)\b|계란|달걀|지단/i],
  ["Gluten", /\b(gluten|wheat|flour|bread|pasta|spaghetti|ramen|udon|soba|noodles?|dumplings?|mandu|gyoza|pajeon|pancakes?|tempura|tonkatsu|donkatsu|katsu|batter|breaded|croissant|baguette|pizza|soy ?sauce|gochujang|tteokbokki)\b|밀가루|국수|라면|우동|만두|파전|전|돈까스|돈가스|빵/i],
  ["Soy", /\b(soy|soya|soybean|tofu|edamame|miso|tempeh|doenjang|ganjang|soy ?sauce|teriyaki|sundubu|bulgogi|japchae|galbi|kimchi ?jjigae)\b|두부|된장|간장|순두부|콩/i],
  ["Sesame", /\b(sesame|tahini|gimbap|kimbap|bibimbap|japchae|bulgogi|hummus)\b|참기름|들기름|깨|참깨/i],
];

export function inferContains(dish: DishRecord, pickIngredients?: string[]): Set<string> {
  const found = new Set<string>();
  const existing = Array.isArray(dish?.contains) ? dish.contains : [];
  for (const c of existing) {
    if (typeof c === "string" && c.trim()) found.add(c.toLowerCase().trim());
  }

  const allergens = inferAllergens(dish, pickIngredients);
  for (const a of allergens) {
    const low = String(a).toLowerCase();
    if (low.includes("shellfish") || low.includes("fish")) found.add("seafood");
    if (low.includes("dairy")) found.add("dairy");
    if (low.includes("egg")) found.add("egg");
  }

  const haystack = [
    dish?.english_name,
    dish?.original_name,
    dish?.description,
    ...(Array.isArray(dish?.ingredients) ? dish.ingredients : []),
    ...(Array.isArray(pickIngredients) ? pickIngredients : []),
  ]
    .filter((v) => typeof v === "string")
    .join(" ");

  if (POULTRY_RE.test(haystack)) {
    found.add("chicken");
    found.add("meat");
  }
  if (BEEF_RE.test(haystack)) {
    found.add("beef");
    found.add("meat");
  }
  if (PORK_RE.test(haystack)) {
    found.add("pork");
    found.add("meat");
  }
  if (OTHER_MEAT_RE.test(haystack)) {
    found.add("meat");
  }
  if (SEAFOOD_RE.test(haystack)) {
    found.add("seafood");
  }
  if (ALLERGEN_RULES.find(([k]) => k === "Dairy")![1].test(haystack)) {
    found.add("dairy");
  }
  if (ALLERGEN_RULES.find(([k]) => k === "Eggs")![1].test(haystack)) {
    found.add("egg");
  }

  return found;
}

export function inferAllergens(dish: DishRecord, pickIngredients?: string[]): string[] {
  const set = new Set<string>();
  const existing = Array.isArray(dish?.allergens) ? dish.allergens : [];
  for (const a of existing) {
    if (typeof a === "string" && a.trim()) set.add(a.trim());
  }

  const haystack = [
    dish?.english_name,
    dish?.original_name,
    dish?.description,
    ...(Array.isArray(dish?.ingredients) ? dish.ingredients : []),
    ...(Array.isArray(pickIngredients) ? pickIngredients : []),
  ]
    .filter((v) => typeof v === "string")
    .join(" ");

  for (const [label, re] of ALLERGEN_RULES) {
    if (re.test(haystack)) set.add(label);
  }
  return [...set];
}

export function enrichDishSafety(dish: DishRecord): DishRecord {
  const allergens = inferAllergens(dish);
  const enriched = { ...dish, allergens };
  return { ...enriched, contains: [...inferContains(enriched)] };
}

export function dishViolatesProfile(
  dish: DishRecord,
  profile: UserProfile,
  pickIngredients?: string[],
): string | null {
  if (!dish || !profile) return null;

  // 1. Strict allergen check (both explicit AND deterministically inferred)
  const userAllergies = (profile.allergies ?? []).map((a) => a.toLowerCase().trim()).filter(Boolean);
  const dishAllergens = inferAllergens(dish, pickIngredients).map((a) => a.toLowerCase().trim());
  for (const ua of userAllergies) {
    if (dishAllergens.some((da) => da === ua || da.includes(ua) || ua.includes(da))) {
      return `contains ${ua}`;
    }
  }

  // 2. Strict diet check
  const diet = (profile.diet ?? "none").toLowerCase().trim();
  const contains = inferContains(dish, pickIngredients);

  if (diet && diet !== "none") {
    if (diet.includes("vegan")) {
      if (
        contains.has("meat") ||
        contains.has("pork") ||
        contains.has("beef") ||
        contains.has("chicken") ||
        contains.has("seafood") ||
        contains.has("dairy") ||
        contains.has("egg")
      ) {
        return "not vegan";
      }
    } else if (diet.includes("vegetarian") || diet.includes("veggie")) {
      if (
        contains.has("meat") ||
        contains.has("pork") ||
        contains.has("beef") ||
        contains.has("chicken") ||
        contains.has("seafood")
      ) {
        return "not vegetarian";
      }
    } else if (diet.includes("pescatarian")) {
      if (contains.has("meat") || contains.has("pork") || contains.has("beef") || contains.has("chicken")) {
        return "not pescatarian";
      }
    } else if (diet.includes("halal") || diet.includes("no pork") || diet.includes("kosher")) {
      if (contains.has("pork")) {
        return "contains pork";
      }
    } else if (diet.includes("no beef")) {
      if (contains.has("beef")) {
        return "contains beef";
      }
    }
  }

  // 3. Strict dislikes check
  const dislikes = (profile.dislikes ?? []).map((w) => w.toLowerCase().trim()).filter((w) => w.length >= 3);
  if (dislikes.length) {
    const haystack = [
      dish?.english_name,
      dish?.original_name,
      dish?.description,
      ...(Array.isArray(dish?.ingredients) ? dish.ingredients : []),
      ...(Array.isArray(pickIngredients) ? pickIngredients : []),
    ]
      .filter((v) => typeof v === "string")
      .join(" ")
      .toLowerCase();
    for (const d of dislikes) {
      if (haystack.includes(d)) return `contains disliked ${d}`;
    }
  }

  // 4. Spice tolerance guard
  if (typeof profile.spice === "number" && typeof dish.spice === "number" && dish.spice > profile.spice) {
    return `too spicy (${dish.spice} > ${profile.spice})`;
  }

  return null;
}

// deno-lint-ignore no-explicit-any
export function filterSafePicks(picks: any[], dishes: DishRecord[], profile: UserProfile) {
  const seen = new Set<number>();
  return picks.filter((p) => {
    if (!Number.isInteger(p?.index) || p.index < 0 || p.index >= dishes.length) return false;
    if (seen.has(p.index)) return false;
    const dish = dishes[p.index];
    if (dishViolatesProfile(dish, profile, Array.isArray(p?.ingredients) ? p.ingredients : undefined)) {
      return false;
    }
    seen.add(p.index);
    return true;
  });
}
