const ALLERGENS: [string, RegExp][] = [
  ["Peanuts", /\bpeanuts?\b|арахис|땅콩/i],
  ["Tree nuts", /\b(?:tree[ -]?)?nuts?\b|almond|walnut|cashew|pistachio|hazelnut|орех|견과|아몬드|호두|캐슈/i],
  ["Shellfish", /shellfish|shrimp|prawn|crab|lobster|clam|mussel|oyster|squid|octopus|seafood|ракообраз|кревет|краб|моллюск|морепродукт|갑각류|조개|새우|해산물|굴|오징어|문어/i],
  ["Fish", /\bfish\b|\bseafood\b|рыб|морепродукт|생선|해산물/i],
  ["Dairy", /dairy|\bmilk\b|cheese|lactose|молок|лактоз|сыр|우유|유제품|치즈/i],
  ["Eggs", /\beggs?\b|яйц|계란|달걀/i],
  ["Gluten", /gluten|\bwheat\b|глютен|пшениц|글루텐|밀가루/i],
  ["Soy", /\bsoy(?:beans?)?\b|\btofu\b|со[ияе]|тофу|대두|두부/i],
  ["Sesame", /sesame|кунжут|참깨/i],
];

const DIETS: [string, RegExp][] = [
  ["Vegan", /\bvegans?\b|веган|비건|완전 채식/i],
  ["Vegetarian", /\bvegetarian\b|вегетариан|채식/i],
  ["Pescatarian", /\bpesc[ae]tarian\b|пескетариан|페스코|페스카/i],
  ["Halal", /\bhalal\b|халяль?|할랄/i],
  ["No pork", /\bno pork\b|без свинин|не ем свинин|돼지고기.{0,8}(?:안 먹|못 먹|제외|금지)/i],
  ["No beef", /\bno beef\b|без говядин|не ем говядин|(?:소고기|쇠고기).{0,8}(?:안 먹|못 먹|제외|금지)/i],
];

const RESTRICTION = /allerg|intoleran|can't eat|cannot eat|must avoid|аллерг|непереносим|нельзя|알레르기|알러지|못 먹/i;
const NO_RESTRICTIONS = /^(?:no allerg(?:y|ies)|no (?:dietary )?restrictions|none|нет аллерги[ий]|без аллерги[ий]|нет ограничений|알레르기 없(?:음|어요)|알레르기가 없어요|제한 없어요)[.!\s]*$/i;

export function onboardingRestrictions(answers: string[]) {
  const texts = answers.filter((answer, index) => index === 1 || RESTRICTION.test(answer));
  const restrictions = texts.filter((answer) => !NO_RESTRICTIONS.test(answer.trim())).join("\n");
  const allergies = ALLERGENS.filter(([, re]) => re.test(restrictions)).map(([name]) => name);
  const diets = DIETS.filter(([, re]) => re.test(answers.join("\n"))).map(([name]) => name);
  const diet = diets[0];
  const conflict = diets.some((other) => other !== diet && !(diet === "Vegan" && other === "Vegetarian"));
  const explicitlyNone = NO_RESTRICTIONS.test(answers[1]?.trim() ?? "");
  const reportsAllergy = restrictions.split(/[,;\n]/).some(
    (clause) => /allerg|intoleran|аллерг|непереносим|알레르기|알러지/i.test(clause) && !NO_RESTRICTIONS.test(clause.trim()),
  );
  return { allergies, diet, conflict, explicitlyNone, reportsAllergy };
}

export function reconcileOnboarding(
  answers: string[],
  parsed: { allergies?: unknown; diet?: unknown; spice?: unknown } | null | undefined,
) {
  if (!parsed || typeof parsed !== "object" || Object.keys(parsed).length === 0 || answers.length !== 3 ||
    answers.some((answer) => !answer.trim())) return null;
  const local = onboardingRestrictions(answers);
  if (local.conflict) return null;
  const items: unknown[] = Array.isArray(parsed.allergies) ? parsed.allergies : [];
  const modelAllergies: string[] = [];
  for (const item of items) {
    if (typeof item !== "string") continue;
    const trimmed = item.trim();
    if (!trimmed || NO_RESTRICTIONS.test(trimmed)) continue;
    const standard = ALLERGENS.find(([name, re]) => name.toLowerCase() === trimmed.toLowerCase() || re.test(trimmed))?.[0];
    modelAllergies.push(standard ?? trimmed);
  }
  const modelDiet = typeof parsed.diet === "string" ? parsed.diet.trim() : "";
  const diet = local.diet ?? (DIETS.find(([, re]) => re.test(modelDiet))?.[0] || modelDiet || "none");
  const allergies = [...new Set([...modelAllergies, ...local.allergies])];
  if (local.reportsAllergy && allergies.length === 0) return null;
  if (!local.explicitlyNone && allergies.length === 0 && diet.toLowerCase() === "none") return null;
  const spiceOptions = [
    /no spice|совсем не острое|안 매운맛/i,
    /\bmild\b|л[её]гкая острота|순한맛/i,
    /\bmedium\b|средне острое|보통 매운맛/i,
    /bring (?:the heat|it on)|люблю поострее|아주 매운맛/i,
  ];
  const spice = spiceOptions.findIndex((pattern) => pattern.test(answers[2]));
  return { ...parsed, allergies, diet, spice: spice < 0 ? parsed.spice : spice };
}
