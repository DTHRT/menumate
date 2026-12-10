// Template replies used when OpenAI is unavailable, so the demo keeps working.
type P = { spice?: number; allergies?: string[]; diet?: string; favorites?: string[]; dislikes?: string[]; notes?: string } | null;
type Dish = { original_name?: string; english_name?: string };

const ALLERGY: [RegExp, string][] = [
  [/peanut|арахис/i, "Peanuts"], [/tree ?nut|\bnuts?\b|орех/i, "Tree nuts"],
  [/shellfish|shrimp|prawn|crab|lobster|clam|mussel|креветк|краб|моллюск|морепродукт/i, "Shellfish"],
  [/\bfish|рыб/i, "Fish"], [/dairy|milk|cheese|lactose|молок|лактоз|сыр/i, "Dairy"], [/\beggs?\b|яйц/i, "Eggs"],
  [/gluten|wheat|глютен|пшениц/i, "Gluten"], [/\bsoy|сои|соя/i, "Soy"], [/sesame|кунжут/i, "Sesame"],
];
const FOOD: [RegExp, string][] = [
  [/noodle|лапш|рамен|ramen/i, "noodles"], [/grill|bbq|barbecue|гриль|шашлык|жарен/i, "grilled meat"], [/\bmeat|мяс/i, "meat"],
  [/seafood|морепродукт/i, "seafood"], [/\brice|рис/i, "rice"], [/soup|stew|суп|рагу/i, "soups & stews"],
  [/dumpling|пельмен|манты|mandu/i, "dumplings"], [/chicken|куриц|курин/i, "chicken"], [/beef|говядин/i, "beef"],
  [/pork|свинин/i, "pork"], [/tofu|тофу/i, "tofu"], [/vegetable|veggie|овощ/i, "vegetables"], [/mushroom|гриб/i, "mushrooms"],
  [/cilantro|coriander|кинз/i, "cilantro"], [/onion|лук/i, "onion"], [/offal|потрох|ливер/i, "offal"], [/sweet|сладк/i, "sweet dishes"],
];
const NEG = /hate|don'?t like|dislike|can'?t stand|not a fan|allerg|\bno\b|without|не люблю|ненавиж|не ем|без|аллерг/i;

export function parseProfile(texts: string[], cur: P) {
  const all = texts.join(". ");
  const p = {
    spice: cur?.spice ?? 1,
    allergies: [...(cur?.allergies ?? [])],
    diet: cur?.diet ?? "none",
    favorites: [...(cur?.favorites ?? [])],
    dislikes: [...(cur?.dislikes ?? [])],
    notes: [cur?.notes, ...texts].filter(Boolean).join(" | ").slice(-500),
  };
  if (!/no allerg|нет аллерг|без аллерг/i.test(all)) for (const [re, a] of ALLERGY) if (re.test(all) && !p.allergies.includes(a)) p.allergies.push(a);
  if (/no spice|not spicy|не остр|без остр|zero/i.test(all)) p.spice = 0;
  else if (/bring it|very spicy|extra hot|🔥|очень остр|люблю остр|\bhot\b/i.test(all)) p.spice = 3;
  else if (/medium|средн/i.test(all)) p.spice = 2;
  else if (/mild|слегка|немного|чуть|little/i.test(all)) p.spice = 1;
  if (/vegan|веган/i.test(all)) p.diet = "Vegan";
  else if (/vegetarian|вегетариан/i.test(all)) p.diet = "Vegetarian";
  else if (/pescatarian|пескетариан/i.test(all)) p.diet = "Pescatarian";
  else if (/halal|халял/i.test(all)) p.diet = "Halal";
  else if (/no pork|без свинин/i.test(all)) p.diet = "No pork";
  for (const seg of all.split(/[.,;!?\n]|\bbut\b|\bно\b|\bа\b/i)) {
    const neg = NEG.test(seg);
    for (const [re, f] of FOOD) if (re.test(seg)) {
      const [add, rm] = neg ? [p.dislikes, p.favorites] : [p.favorites, p.dislikes];
      if (!add.includes(f)) add.push(f);
      const i = rm.indexOf(f); if (i >= 0) rm.splice(i, 1);
    }
  }
  return p;
}

const summary = (p: ReturnType<typeof parseProfile>) => [
  p.favorites.length ? `you love **${p.favorites.join(", ")}**` : "",
  p.dislikes.length ? `you'd rather skip **${p.dislikes.join(", ")}**` : "",
  p.allergies.length ? `allergies: **${p.allergies.join(", ")}**` : "no allergies",
  p.diet !== "none" ? `diet: **${p.diet}**` : "",
  `spice: **${["none", "mild", "medium", "extra hot"][p.spice]}**`,
].filter(Boolean).join(" · ");

const isKorea = (c?: string, l?: string) => /korea/i.test(c || "") || /korean/i.test(l || "");

function howToOrder(dish: Dish, country?: string, language?: string) {
  const name = (dish.original_name || dish.english_name || "이거").replace(/\s*\(.*?\)/g, "");
  if (isKorea(country, language))
    return {
      reply: `Here's how to order **${dish.english_name}** in Korea:\n\n- **Call the server:** say **"저기요!"** (jeo-gi-yo, "excuse me!") or press the call bell on your table.\n- **Order:** **"${name} 하나 주세요"** (… hana ju-se-yo), "one ${dish.english_name}, please".\n- Side dishes (banchan) and water are free and refillable; you usually pay at the counter on the way out.\n\n**Is there a tablet or a call bell on your table?**`,
      quick_replies: ["Yes, there's a tablet", "There's a call bell", "No, nothing"],
    };
  return {
    reply: `To order **${dish.english_name}**: catch the server's eye, point at **${name}** on the menu, and hold up one finger. Or tap **Show the server** below to show the dish name in the local language.`,
    quick_replies: [],
  };
}

export function offlineReply(task: string, messages: { role: string; content: string }[], context: { dish?: Dish; country?: string; language?: string; scanId?: string }, profile: P) {
  const users = messages.filter((m) => m.role !== "assistant").map((m) => String(m.content));
  const last = users[users.length - 1] || "";
  if (task === "onboard") {
    const p = parseProfile(users, null);
    return { reply: `Saved! ${summary(p)}. You can change your preferences anytime, just tell me in the chat. Now snap a photo of a menu 📸`, quick_replies: [], profile_update: p };
  }
  if (context.scanId && /other|different|another|else|more options|instead|soup|noodle|rice|stew|другие|друго|ещё|еще|покажи|хочу|суп|лапш|рис/i.test(last))
    return { reply: "Sure, here are other options 👇", quick_replies: [], profile_update: null, repick: last };
  if (context.dish && /order|закаж|how do i/i.test(last)) return { ...howToOrder(context.dish, context.country, context.language), profile_update: null };
  if (/tablet|планшет|키오스크|kiosk/i.test(last) && !/\bno\b|нет/i.test(last))
    return { reply: `Easy: order right on the tablet 👍\n\n- Look for **${(context.dish?.original_name || "the dish name").replace(/\s*\(.*?\)/g, "")}** or its photo (the language button, often 🌐 or "EN", switches to English).\n- Tap it, set the quantity, then tap **주문하기** (ju-mun-ha-gi, "order").\n- Need water or more side dishes? Many tablets have a **호출** (call staff) button too.`, quick_replies: [], profile_update: null };
  if (/bell|кнопк|звон/i.test(last))
    return { reply: `Press the bell 🔔, and when the server comes, show them the dish or say **"${(context.dish?.original_name || "이거").replace(/\s*\(.*?\)/g, "")} 하나 주세요"** (... hana ju-se-yo, "one, please").`, quick_replies: [], profile_update: null };
  if (/^no|nothing|нет|ничего/i.test(last))
    return { reply: `No problem: raise your hand and say **"저기요!"** (jeo-gi-yo). When they come, point at the dish or tap **Show the server** below.`, quick_replies: [], profile_update: null };
  if (NEG.test(last) || /love|like|prefer|vegetarian|vegan|spic|люблю|остр|предпоч/i.test(last)) {
    const p = parseProfile([last], profile);
    return { reply: `Got it. Your taste now: ${summary(p)}. I'll use this for your next menu.`, quick_replies: [], profile_update: p };
  }
  return { reply: "I'm in light mode right now 🥟 I can still read the **sample Korean menu**, update your taste (e.g. \"I'm allergic to shrimp\"), and help you order a dish you picked.", quick_replies: ["Try a sample Korean menu"], profile_update: null };
}
