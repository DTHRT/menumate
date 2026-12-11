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

const POULTRY_RE = /\b(chicken|turkey|duck|poultry|hen|wings?|samgyetang|dakgalbi|dakdoritang|yangnyeom|chimaek)\b|삼계탕|닭갈비|닭|치킨|오리/i;
const BEEF_RE = /\b(beef|steak|brisket|oxtail|veal|bulgogi|galbi|galbitang|seolleongtang|gomtang|yukgaejang|hanwoo|chadol|kalbi|short ribs?)\b|불고기|갈비|갈비탕|설렁탕|곰탕|육개장|소고기|쇠고기|한우/i;
const PORK_RE = /\b(pork|bacon|ham|sausage|lard|prosciutto|pancetta|samgyeopsal|jeyuk|bossam|jokbal|gamjatang|tonkatsu|donkatsu|sundae|chashu|char siu|carnitas)\b|삼겹살|제육|보쌈|족발|감자탕|돈까스|돈가스|돼지|순대|베이컨|햄/i;
const OTHER_MEAT_RE = /\b(meat|lamb|mutton|venison|goat|rabbit|offal|tripe|intestine|gopchang|makchang|bone broth|meat broth|beef broth|chicken broth|pork broth)\b|고기|곱창|막창|육수|양고기/i;
const SEAFOOD_RE = /\b(seafood|fish|shrimp|prawn|crab|lobster|clam|mussel|oyster|squid|octopus|calamari|anchovy|salmon|tuna|mackerel|cod|eel|scallop|shellfish|caviar|roe|haemul|ojingeo|nakji|jjamppong|eomuk)\b|해물|새우|조개|오징어|낙지|문어|생선|어묵|멸치|굴|게|전복|고등어|연어|참치/i;
const DAIRY_EGG_RE = /\b(egg|eggs|omelette|cheese|milk|cream|butter|yogurt|honey|mayo|mayonnaise|dairy|whey|casein)\b|계란|달걀|치즈|우유|크림|버터|꿀/i;

export function inferContains(dish: DishRecord, pickIngredients?: string[]): Set<string> {
  const found = new Set<string>();
  const existing = Array.isArray(dish?.contains) ? dish.contains : [];
  for (const c of existing) {
    if (typeof c === "string" && c.trim()) found.add(c.toLowerCase().trim());
  }

  const allergens = Array.isArray(dish?.allergens) ? dish.allergens : [];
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
  if (DAIRY_EGG_RE.test(haystack)) {
    found.add("dairy_or_egg");
  }

  return found;
}

export function dishViolatesProfile(
  dish: DishRecord,
  profile: UserProfile,
  pickIngredients?: string[],
): string | null {
  if (!dish || !profile) return null;

  // 1. Strict allergen check
  const userAllergies = (profile.allergies ?? []).map((a) => a.toLowerCase().trim()).filter(Boolean);
  const dishAllergens = (Array.isArray(dish.allergens) ? dish.allergens : []).map((a: unknown) =>
    String(a).toLowerCase().trim()
  );
  for (const ua of userAllergies) {
    if (dishAllergens.some((da: string) => da === ua || da.includes(ua) || ua.includes(da))) {
      return `contains ${ua}`;
    }
  }

  // 2. Strict diet check
  const diet = (profile.diet ?? "none").toLowerCase().trim();
  if (!diet || diet === "none") return null;

  const contains = inferContains(dish, pickIngredients);

  if (diet.includes("vegan")) {
    if (
      contains.has("meat") ||
      contains.has("pork") ||
      contains.has("beef") ||
      contains.has("chicken") ||
      contains.has("seafood") ||
      contains.has("dairy") ||
      contains.has("egg") ||
      contains.has("dairy_or_egg")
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
