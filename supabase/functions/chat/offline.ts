import { reconcileOnboarding } from "./onboarding.ts";

// Template replies used when OpenAI is unavailable, so the demo keeps working.
type P = { spice?: number; allergies?: string[]; diet?: string; favorites?: string[]; dislikes?: string[]; notes?: string } | null;
type Dish = { original_name?: string; english_name?: string; localized_name?: string };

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

function howToOrder(dish: Dish, country?: string, language?: string, userLanguage = "") {
  const display = dish.localized_name || dish.english_name || dish.original_name || "";
  const name = (dish.original_name || dish.english_name || "이거").replace(/\s*\(.*?\)/g, "");
  const lang = String(userLanguage || "").trim().toLowerCase();
  if (isKorea(country, language)) {
    if (lang === "russian") {
      return {
        reply: `Как заказать **${display}** в Корее:\n\n- **Позвать официанта:** скажите **«저기요!»** (чогиё) или нажмите кнопку вызова на столе.\n- **Сказать:** **«${name} 하나 주세요»** (… хана чусеё — «одну порцию, пожалуйста»).\n- Закуски (панчхан) и вода бесплатные; оплата обычно на кассе при выходе.\n\n**На столе есть планшет или кнопка вызова?**`,
        quick_replies: ["Есть планшет", "Есть кнопка вызова", "Нет, ничего"],
      };
    }
    if (lang === "korean") {
      return {
        reply: `**${display}** 주문 방법:\n\n- **직원 호출:** **"저기요!"**라고 부르거나 테이블 호출 벨을 눌러주세요.\n- **주문하기:** **"${name} 하나 주세요"**라고 말씀하시면 돼요.\n- 밑반찬과 물은 보통 무료이며, 계산은 나가실 때 카운터에서 해요.\n\n**테이블에 태블릿이나 호출 벨이 있나요?**`,
        quick_replies: ["태블릿 있어요", "호출 벨 있어요", "둘 다 없어요"],
      };
    }
    return {
      reply: `Here's how to order **${display}** in Korea:\n\n- **Call the server:** say **"저기요!"** (jeo-gi-yo, "excuse me!") or press the call bell on your table.\n- **Order:** **"${name} 하나 주세요"** (… hana ju-se-yo), "one ${display}, please".\n- Side dishes (banchan) and water are free and refillable; you usually pay at the counter on the way out.\n\n**Is there a tablet or a call bell on your table?**`,
      quick_replies: ["Yes, there's a tablet", "There's a call bell", "No, nothing"],
    };
  }
  if (lang === "russian") {
    return {
      reply: `Чтобы заказать **${display}**, покажите официанту **${name}** в меню или нажмите **Показать официанту** ниже.`,
      quick_replies: [],
    };
  }
  if (lang === "korean") {
    return {
      reply: `**${display}**를 주문하려면 메뉴판에서 **${name}**를 가리키거나 아래 **직원에게 보여주기**를 눌러주세요.`,
      quick_replies: [],
    };
  }
  return {
    reply: `To order **${display}**: catch the server's eye, point at **${name}** on the menu, and hold up one finger. Or tap **Show the server** below to show the dish name in the local language.`,
    quick_replies: [],
  };
}

export function offlineReply(task: string, messages: { role: string; content: string }[], context: { dish?: Dish; country?: string; language?: string; scanId?: string }, profile: P, userLanguage = "") {
  const users = messages.filter((m) => m.role !== "assistant").map((m) => String(m.content));
  const last = users[users.length - 1] || "";
  const lang = String(userLanguage || "").trim().toLowerCase();
  if (task === "onboard") {
    const p = parseProfile(users, null);
    return {
      reply: "",
      quick_replies: [],
      profile_update: reconcileOnboarding(users, { ...p, allergies: [], diet: "none" }),
    };
  }
  if (context.scanId && /other|different|another|else|more options|instead|soup|noodle|rice|stew|другие|друго|ещё|еще|покажи|хочу|суп|лапш|рис|다른|국물/i.test(last))
    return {
      reply: lang === "russian" ? "Подбираю другие варианты 👇" : lang === "korean" ? "다른 메뉴를 골라볼게요 👇" : "Sure, here are other options 👇",
      quick_replies: [],
      profile_update: null,
      repick: last,
    };
  if (context.dish && /order|закаж|how do i|주문/i.test(last)) return { ...howToOrder(context.dish, context.country, context.language, userLanguage), profile_update: null };
  if (/tablet|планшет|키오스크|kiosk/i.test(last) && !/\bno\b|нет|없/i.test(last)) {
    const dishName = (context.dish?.original_name || (lang === "russian" ? "название блюда" : lang === "korean" ? "메뉴 이름" : "the dish name")).replace(/\s*\(.*?\)/g, "");
    if (lang === "russian") {
      return { reply: `Общая подсказка (не проверено по меню этого ресторана):\n\nНайдите **${dishName}** на планшете, выберите количество и нажмите **주문하기** (заказать).`, quick_replies: [], profile_update: null };
    }
    if (lang === "korean") {
      return { reply: `일반 주문 안내(이 매장 메뉴 기준 확인 아님):\n\n태블릿에서 **${dishName}**를 선택하고 수량을 맞춘 뒤 **주문하기**를 눌러주세요.`, quick_replies: [], profile_update: null };
    }
    return { reply: `General ordering tip (not verified against this restaurant's menu):\n\nLook for **${dishName}** on the tablet, set the quantity, and tap **주문하기** (order).`, quick_replies: [], profile_update: null };
  }
  if (/bell|кнопк|звон|벨/i.test(last)) {
    const dishName = (context.dish?.original_name || "이거").replace(/\s*\(.*?\)/g, "");
    if (lang === "russian") {
      return { reply: `Общая подсказка (не проверено по меню этого ресторана): нажмите кнопку вызова 🔔 и покажите блюдо или скажите **«${dishName} 하나 주세요»**.`, quick_replies: [], profile_update: null };
    }
    if (lang === "korean") {
      return { reply: `일반 주문 안내(이 매장 메뉴 기준 확인 아님): 호출 벨 🔔을 누르고 직원에게 메뉴를 보여주거나 **"${dishName} 하나 주세요"**라고 말씀해 주세요.`, quick_replies: [], profile_update: null };
    }
    return { reply: `General ordering tip (not verified against this restaurant's menu): press the bell 🔔, then show the dish or say **"${dishName} 하나 주세요"**.`, quick_replies: [], profile_update: null };
  }
  if (/^no|nothing|нет|ничего|둘 다 없/i.test(last)) {
    if (lang === "russian") {
      return { reply: `Общая подсказка (не проверено по меню этого ресторана): поднимите руку, скажите **«저기요!»** и нажмите **Показать официанту** ниже.`, quick_replies: [], profile_update: null };
    }
    if (lang === "korean") {
      return { reply: `일반 주문 안내(이 매장 메뉴 기준 확인 아님): 손을 들고 **"저기요!"**라고 부른 뒤 아래 **직원에게 보여주기**를 보여주세요.`, quick_replies: [], profile_update: null };
    }
    return { reply: `General ordering tip (not verified against this restaurant's menu): raise your hand, say **"저기요!"**, and tap **Show the server** below.`, quick_replies: [], profile_update: null };
  }
  if (NEG.test(last) || /love|like|prefer|vegetarian|vegan|spic|люблю|остр|предпоч/i.test(last)) {
    const p = parseProfile([last], profile);
    return { reply: `Got it. Your taste now: ${summary(p)}. I'll use this for your next menu.`, quick_replies: [], profile_update: p };
  }
  if (context.scanId) {
    if (lang === "russian") {
      return { reply: "ИИ-чат временно недоступен, поэтому я не могу подтвердить детали блюд, цены или аллергены по этому меню. Попробуй снова чуть позже или проверь состав напрямую у официанта.", quick_replies: [], profile_update: null };
    }
    if (lang === "korean") {
      return { reply: "AI 채팅이 일시적으로 불안정해 이 메뉴의 상세 정보, 가격, 알레르기를 확인할 수 없어요. 잠시 후 다시 시도하거나 직원에게 직접 확인해 주세요.", quick_replies: [], profile_update: null };
    }
    return { reply: "AI chat is temporarily unavailable, so I can't verify dish details, prices, or allergens from this menu right now. Please try again in a moment or confirm directly with the server.", quick_replies: [], profile_update: null };
  }
  if (lang === "russian") {
    return { reply: "ИИ-чат временно недоступен — сейчас я не могу отвечать на свободные вопросы, но ты можешь попробовать пример меню или повторить чуть позже.", quick_replies: ["Попробовать пример корейского меню"], profile_update: null };
  }
  if (lang === "korean") {
    return { reply: "AI 채팅이 일시적으로 불안정해요. 잠시 후 다시 시도하거나 샘플 한국 메뉴를 체험해 볼 수 있어요.", quick_replies: ["샘플 한국 메뉴 체험하기"], profile_update: null };
  }
  return { reply: "AI chat is temporarily unavailable right now — please try again in a moment, or try the sample Korean menu.", quick_replies: ["Try a sample Korean menu"], profile_update: null };
}
