"use client";
import { Suspense, useEffect, useRef, useState } from "react";
import Link from "next/link";
import { useSearchParams } from "next/navigation";
import { ensureUser, getProfile, signOut, supabase, type Dish, type Pick, type Profile, type ScanResult } from "@/lib/supabase";
import { Peppers } from "@/lib/ui";
import { ShowServer } from "@/lib/serve";
import { wikiImage } from "@/lib/wiki";
import { Mandu, type Mood } from "@/lib/mascot";

type Msg = {
  id: string;
  role: "assistant" | "user";
  text?: string;
  image?: string;
  scan?: { id: string; result: ScanResult };
  quick?: string[];
  mood?: Mood;
  serve?: Dish;
  lang?: string;
};

const QUESTIONS = [
  { text: "Hi, I'm **Mandu** 🥟, your MenuMate food buddy! I'll read any menu for you and pick dishes you'll actually love.\n\nFirst, a few quick questions. **What kinds of food do you love — and anything you can't stand?**", quick: ["Love noodles & grilled meat", "Seafood lover, no offal", "I'll eat anything"] },
  { text: "Got it. **Any allergies or diet rules?** (e.g. peanuts, shellfish, vegetarian, halal, no pork)", quick: ["No allergies", "Shellfish allergy", "Vegetarian"] },
  { text: "Last one: **how do you handle spice?** 🌶️", quick: ["No spice please", "Mild", "Medium", "Bring it on 🔥"] },
];
const STATUS = ["Reading the menu…", "Translating every dish…", "Checking your allergies…", "Matching your taste…", "Finding dish photos…"];
async function fnError(e: unknown) {
  try {
    const body = await (e as { context?: Response }).context?.json();
    if (body?.error) return String(body.error);
  } catch { /* not json */ }
  return "Mandu had a hiccup";
}
const uid = () => Math.random().toString(36).slice(2);
const STORE = "menumate-chat-v1";

function md(text: string) {
  return text.split("\n").map((line, i) => {
    const bullet = /^\s*[-•]\s+/.test(line);
    const parts = line.replace(/^\s*[-•]\s+/, "").split(/(\*\*[^*]+\*\*)/g).map((p, j) =>
      p.startsWith("**") && p.endsWith("**") ? <strong key={j}>{p.slice(2, -2)}</strong> : <span key={j}>{p}</span>);
    if (!line.trim()) return <div key={i} className="h-2" />;
    return bullet ? <div key={i} className="flex gap-2 pl-1"><span>•</span><span>{parts}</span></div> : <p key={i}>{parts}</p>;
  });
}

async function shrink(file: Blob): Promise<Blob> {
  try {
    const bmp = await createImageBitmap(file);
    const scale = Math.min(1, 1600 / Math.max(bmp.width, bmp.height));
    const c = document.createElement("canvas");
    c.width = Math.round(bmp.width * scale);
    c.height = Math.round(bmp.height * scale);
    c.getContext("2d")!.drawImage(bmp, 0, 0, c.width, c.height);
    return await new Promise((res) => c.toBlob((b) => res(b || file), "image/jpeg", 0.85));
  } catch {
    return file;
  }
}

function toDataUrl(b: Blob): Promise<string> {
  return new Promise((res) => { const r = new FileReader(); r.onload = () => res(String(r.result)); r.readAsDataURL(b); });
}

function DishImage({ pick, dish, className, small }: { pick: Pick; dish: Dish; className: string; small?: boolean }) {
  const [src, setSrc] = useState<string | null | undefined>(pick.image);
  useEffect(() => { if (pick.image) setSrc(pick.image); else wikiImage(dish.english_name, dish.original_name).then(setSrc); }, [pick.image, dish.english_name]);
  if (src)
    // eslint-disable-next-line @next/next/no-img-element
    return <img src={src} alt={dish.english_name} loading="lazy" onError={() => setSrc(null)} className={`${className} object-cover`} />;
  return <div className={`${className} flex items-center justify-center bg-gradient-to-br from-orange-200 to-amber-100 ${small ? "text-2xl" : "text-6xl"}`}>🍽️</div>;
}

function FullMenu({ scan, allergies, onOpen }: { scan: { id: string; result: ScanResult }; allergies: string[]; onOpen: (p: Pick, rank: number) => void }) {
  const [open, setOpen] = useState(false);
  const { result } = scan;
  return (
    <div className="rounded-2xl ring-1 ring-stone-200">
      <button type="button" onClick={() => setOpen(!open)} className="flex w-full items-center justify-between px-4 py-2.5 text-sm font-semibold text-orange-700">
        <span>📋 Full translated menu ({result.dishes.length} dishes)</span>
        <span className={`transition ${open ? "rotate-180" : ""}`}>▾</span>
      </button>
      {open && (
        <ul className="grid grid-cols-1 divide-y divide-stone-100 border-t border-stone-100 lg:grid-cols-2 lg:divide-y-0">
          {result.dishes.map((d, i) => {
            const rank = result.top_picks.findIndex((p) => p.index === i);
            const pick = rank >= 0 ? result.top_picks[rank] : { index: i, reason: "" };
            const hit = (d.allergens || []).filter((a) => allergies.includes(a));
            return (
              <li key={i}>
                <button type="button" onClick={() => onOpen(pick, rank)} className="flex w-full items-center gap-3 px-3 py-2.5 text-left hover:bg-stone-50">
                  <DishImage pick={pick} dish={d} className="h-14 w-14 shrink-0 rounded-xl" small />
                  <span className="min-w-0 flex-1">
                    <span className="flex items-baseline justify-between gap-2">
                      <span className="truncate font-semibold">{d.english_name}</span>
                      <span className="shrink-0 text-sm text-stone-500">{d.price}</span>
                    </span>
                    <span className="block truncate text-xs text-stone-500">
                      {d.original_name} · <Peppers n={d.spice} />{d.kcal ? ` · ~${d.kcal} kcal` : ""}
                      {rank >= 0 && <span className="ml-1.5 rounded-full bg-orange-100 px-1.5 font-semibold text-orange-700">#{rank + 1} for you</span>}
                    </span>
                    {hit.length > 0
                      ? <span className="block text-xs font-semibold text-red-700">⚠️ Contains {hit.join(", ").toLowerCase()}</span>
                      : <span className="block truncate text-xs text-stone-500">{d.description}</span>}
                  </span>
                </button>
              </li>
            );
          })}
        </ul>
      )}
    </div>
  );
}

function Carousel({ scan, allergies, onOpen }: { scan: { id: string; result: ScanResult }; allergies: string[]; onOpen: (p: Pick, rank: number) => void }) {
  const { result } = scan;
  return (
    <div className="-mx-4 flex snap-x snap-mandatory gap-3 overflow-x-auto px-4 pb-2 [scrollbar-width:none]">
      {result.top_picks.map((p, i) => {
        const d = result.dishes[p.index];
        if (!d) return null;
        const hit = (d.allergens || []).filter((a) => allergies.includes(a));
        return (
          <button key={i} type="button" onClick={() => onOpen(p, i)}
            className="w-[78%] shrink-0 lg:w-[calc(33.333%-0.5rem)] snap-center overflow-hidden rounded-2xl bg-white text-left shadow-md ring-1 ring-stone-200 active:scale-[0.98]">
            <div className="relative">
              <DishImage pick={p} dish={d} className="h-40 w-full" />
              <span className="absolute left-2 top-2 rounded-full bg-orange-600 px-2 py-0.5 text-xs font-bold text-white">#{i + 1} for you</span>
            </div>
            <div className="space-y-1 p-3">
              <p className="line-clamp-2 text-sm font-semibold text-orange-700">✨ {p.reason}</p>
              <div className="flex items-baseline justify-between gap-2">
                <h3 className="truncate text-lg font-bold">{d.english_name}</h3>
                <span className="shrink-0 text-sm text-stone-500">{d.price}</span>
              </div>
              <p className="truncate text-sm text-stone-500">{d.original_name} · <Peppers n={d.spice} />{d.kcal ? ` · ~${d.kcal} kcal` : ""}</p>
              {hit.length > 0 && <p className="text-xs font-semibold text-red-700">⚠️ Contains {hit.join(", ").toLowerCase()}</p>}
              <p className="pt-1 text-xs font-medium text-stone-400">Tap for details →</p>
            </div>
          </button>
        );
      })}
    </div>
  );
}

function DishSheet({ pick, dish, rank, lang, allergies, onClose, onChoose, onServe }: {
  pick: Pick; dish: Dish; rank: number; lang?: string; allergies: string[];
  onClose: () => void; onChoose: () => void; onServe: () => void;
}) {
  const hit = (dish.allergens || []).filter((a) => allergies.includes(a));
  return (
    <div className="fixed inset-0 z-50 flex items-end justify-center bg-black/50 lg:items-center" onClick={onClose}>
      <div onClick={(e) => e.stopPropagation()} className="max-h-[92dvh] w-full max-w-md overflow-y-auto rounded-t-3xl bg-white pb-6 lg:max-w-lg lg:rounded-3xl shadow-2xl animate-[slideup_.25s_ease-out]">
        <div className="relative">
          <DishImage pick={pick} dish={dish} className="h-60 w-full" />
          <button type="button" onClick={onClose} aria-label="Close" className="absolute right-3 top-3 flex h-9 w-9 items-center justify-center rounded-full bg-black/50 text-lg text-white">✕</button>
          {rank >= 0 && <span className="absolute left-3 top-3 rounded-full bg-orange-600 px-2.5 py-1 text-xs font-bold text-white">#{rank + 1} pick for you</span>}
        </div>
        <div className="space-y-4 px-5 pt-4">
          <div>
            <h2 className="text-2xl font-extrabold">{dish.english_name}</h2>
            <p className="text-stone-500">{dish.original_name} · {dish.price} · <Peppers n={dish.spice} />{dish.kcal ? ` · ~${dish.kcal} kcal` : ""}</p>
          </div>
          {pick.reason && (
            <div className="rounded-2xl bg-orange-50 p-3 ring-1 ring-orange-200">
              <p className="text-xs font-bold uppercase tracking-wide text-orange-600">Why it fits you</p>
              <p className="font-medium">{pick.reason}</p>
            </div>
          )}
          {hit.length > 0 && <p className="rounded-xl bg-red-50 p-3 text-sm font-semibold text-red-700">⚠️ Contains {hit.join(", ").toLowerCase()} — ask staff before ordering.</p>}
          <p className="text-stone-700">{dish.description}</p>
          {!!pick.ingredients?.length && (
            <div>
              <p className="mb-1.5 text-xs font-bold uppercase tracking-wide text-stone-400">What&apos;s in it</p>
              <div className="flex flex-wrap gap-1.5">{pick.ingredients.map((x) => <span key={x} className="rounded-full bg-stone-100 px-2.5 py-1 text-sm">{x}</span>)}</div>
            </div>
          )}
          {pick.story && (
            <div>
              <p className="mb-1 text-xs font-bold uppercase tracking-wide text-stone-400">A bit of history</p>
              <p className="text-stone-700">{pick.story}</p>
            </div>
          )}
          {pick.people_say && (
            <div>
              <p className="mb-1 text-xs font-bold uppercase tracking-wide text-stone-400">What people say</p>
              <p className="italic text-stone-700">“{pick.people_say}”</p>
            </div>
          )}
          <div className="sticky bottom-0 flex gap-2 bg-white pt-2">
            <button type="button" onClick={onServe} className="rounded-2xl border-2 border-stone-200 px-4 py-3 font-semibold" title={lang ? `Show in ${lang}` : "Show to server"}>🙋 Show</button>
            <button type="button" onClick={onChoose} className="flex-1 rounded-2xl bg-orange-600 py-3 text-lg font-semibold text-white active:scale-[0.98]">I&apos;ll order this ✓</button>
          </div>
        </div>
      </div>
    </div>
  );
}

function Chat() {
  const sample = useSearchParams().get("sample") === "1";
  const [msgs, setMsgs] = useState<Msg[]>([]);
  const [profile, setProfile] = useState<Profile | null>(null);
  const [guest, setGuest] = useState(false);
  const [step, setStep] = useState(-1); // onboarding question index, 3 = done
  const [busy, setBusy] = useState("");
  const [input, setInput] = useState("");
  const [sheet, setSheet] = useState<{ scan: { id: string; result: ScanResult }; pick: Pick; rank: number } | null>(null);
  const [serving, setServing] = useState<{ dish: Dish; lang?: string } | null>(null);
  const [ctx, setCtx] = useState<{ dish?: Dish; country?: string; language?: string; scanId?: string; shown?: number[] }>({});
  const file = useRef<HTMLInputElement>(null);
  const end = useRef<HTMLDivElement>(null);
  const boot = useRef(false);
  const msgsRef = useRef<Msg[]>([]);
  msgsRef.current = msgs;

  const push = (...m: Msg[]) => setMsgs((prev) => [...prev, ...m]);

  useEffect(() => { end.current?.scrollIntoView({ behavior: "smooth" }); }, [msgs, busy]);
  useEffect(() => {
    if (step === 3) localStorage.setItem(STORE, JSON.stringify({ msgs: msgs.map((m) => ({ ...m, image: m.image?.startsWith("data:") && m.image.length > 400_000 ? undefined : m.image })).slice(-40), ctx }));
  }, [msgs, ctx, step]);

  useEffect(() => {
    if (boot.current) return;
    boot.current = true;
    ensureUser().then(async (u) => {
      setGuest(!!u.is_anonymous);
      const p = await getProfile(u.id);
      setProfile(p);
      if (!p) {
        localStorage.removeItem(STORE);
        setStep(0);
        push({ id: uid(), role: "assistant", ...QUESTIONS[0] });
        return;
      }
      setStep(3);
      const saved = JSON.parse(localStorage.getItem(STORE) || "null");
      if (saved?.msgs?.length) { setMsgs(saved.msgs); setCtx(saved.ctx || {}); }
      else push(welcomeBack());
      if (sample) sendSample();
    }).catch((e) => push({ id: uid(), role: "assistant", text: `⚠️ ${e.message}` }));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  function welcomeBack(): Msg {
    return { id: uid(), role: "assistant", text: "Welcome back! 👋 I remember your taste.\n\n📸 **Snap or attach a photo of a menu** and I'll pick your top 3. You can also tell me anytime if your preferences change.", quick: ["Try a sample Korean menu"] };
  }

  async function callChat(task: "chat" | "onboard", history: Msg[], extra = ctx) {
    const messages = history.filter((m) => m.text).map((m) => ({ role: m.role, content: m.text! }));
    const { data, error } = await supabase.functions.invoke("chat", { body: { task, messages, context: extra } });
    if (error || data?.error) throw new Error(data?.error || (await fnError(error)));
    if (data.profile_saved) setProfile(await getProfile((await ensureUser()).id));
    return data as { reply: string; quick_replies: string[]; profile_saved: boolean; repick?: string | null };
  }

  async function send(text: string) {
    text = text.trim();
    if (!text || busy) return;
    setInput("");
    if (/sample korean menu/i.test(text) && step === 3) return sendSample();
    const userMsg: Msg = { id: uid(), role: "user", text };
    const history = [...msgsRef.current.map((m) => ({ ...m, quick: undefined })), userMsg];
    setMsgs(history);
    if (step >= 0 && step < 2) {
      setStep(step + 1);
      setTimeout(() => push({ id: uid(), role: "assistant", ...QUESTIONS[step + 1] }), 350);
      return;
    }
    setBusy(step === 2 ? "Saving your taste…" : "Thinking…");
    try {
      if (step === 2) {
        const r = await callChat("onboard", history);
        setStep(3);
        push({ id: uid(), role: "assistant", text: `✅ ${r.reply}\n\n💡 **You can change your preferences anytime** — just tell me here, e.g. "I'm vegetarian now".` , quick: ["Try a sample Korean menu"] });
        if (sample) setTimeout(sendSample, 300);
      } else {
        const r = await callChat("chat", history);
        if (r.repick && ctx.scanId) {
          setBusy("Picking new dishes…");
          const { data, error } = await supabase.functions.invoke("recommend", { body: { scan_id: ctx.scanId, request: r.repick, message: text, exclude: ctx.shown || [] } });
          if (error || data?.error) throw new Error(data?.error || (await fnError(error)));
          const result = data.result as ScanResult;
          setCtx({ ...ctx, dish: undefined, scanId: data.scan_id, shown: [...(ctx.shown || []), ...result.top_picks.map((p) => p.index)] });
          push({ id: uid(), role: "assistant", text: data.intro || r.reply, scan: { id: data.scan_id, result }, quick: ["Show me other options"] });
        } else {
          push({ id: uid(), role: "assistant", text: (r.profile_saved ? "✅ Preferences updated.\n\n" : "") + r.reply, quick: r.quick_replies });
        }
      }
    } catch (e) {
      push({ id: uid(), role: "assistant", text: `⚠️ ${(e as Error).message}. Please try again.` });
    } finally {
      setBusy("");
    }
  }

  async function sendSample() {
    const blob = await (await fetch("/sample-menu.jpg")).blob();
    scan(blob, "/sample-menu.jpg");
  }

  async function scan(raw: Blob, previewUrl?: string) {
    if (busy) return;
    setMsgs((prev) => prev.map((m) => ({ ...m, quick: undefined })));
    const small = await shrink(raw);
    push({ id: uid(), role: "user", image: previewUrl || (await toDataUrl(small)), text: undefined });
    let i = 0;
    setBusy(STATUS[0]);
    const t = setInterval(() => setBusy(STATUS[++i % STATUS.length]), 2200);
    try {
      const u = await ensureUser();
      const path = `${u.id}/${Date.now()}.jpg`;
      const up = await supabase.storage.from("menus").upload(path, small, { contentType: "image/jpeg" });
      if (up.error) throw up.error;
      const { data, error } = await supabase.functions.invoke("recommend", { body: { path, sample: previewUrl === "/sample-menu.jpg" } });
      if (error || data?.error) throw new Error(data?.error || (await fnError(error)));
      const result = data.result as ScanResult;
      const risky = result.top_picks.some((p) => (result.dishes[p.index]?.allergens || []).some((a) => (profile?.allergies || []).includes(a)));
      setCtx({ country: result.country, language: result.restaurant_language, scanId: data.scan_id, shown: result.top_picks.map((p) => p.index) });
      push({
        id: uid(), role: "assistant",
        text: `I read **${result.dishes.length} dishes**${result.restaurant_language ? ` (${result.restaurant_language})` : ""}. Here are my **top 3 for you** 👇 Tap a card for details.`,
        scan: { id: data.scan_id, result },
        mood: risky ? "warn" : "happy",
        quick: ["Show me other options", "I want a soup 🍲"],
      });
      const flagged = result.dishes.filter((d) => (d.allergens || []).some((a) => (profile?.allergies || []).includes(a)));
      if (flagged.length) push({ id: uid(), role: "assistant", mood: "warn", text: `Heads up: **${flagged.length} dish${flagged.length > 1 ? "es" : ""}** on this menu may contain your allergens (${flagged.slice(0, 3).map((d) => d.english_name).join(", ")}${flagged.length > 3 ? "…" : ""}). I kept them out of your picks.`, quick: ["Show me other options", "I want a soup 🍲"] });
    } catch (e) {
      push({ id: uid(), role: "assistant", text: `⚠️ ${(e as Error).message}`, quick: ["Try a sample Korean menu"] });
    } finally {
      clearInterval(t);
      setBusy("");
    }
  }

  async function choose() {
    if (!sheet) return;
    const { scan: s, pick } = sheet;
    const dish = s.result.dishes[pick.index];
    setSheet(null);
    supabase.from("orders").insert({ scan_id: s.id, dish_name: dish.original_name, english_name: dish.english_name }).then(() => {});
    const extra = { ...ctx, dish, country: s.result.country, language: s.result.restaurant_language };
    setCtx(extra);
    const userMsg: Msg = { id: uid(), role: "user", text: `I'll order ${dish.english_name} (${dish.original_name}). How do I order it here?` };
    const history = [...msgsRef.current.map((m) => ({ ...m, quick: undefined })), userMsg];
    setMsgs(history);
    setBusy("Thinking…");
    try {
      const r = await callChat("chat", history, extra);
      push({ id: uid(), role: "assistant", text: `Great choice — saved to your food diary 📒\n\n${r.reply}`, quick: r.quick_replies });
      push({ id: uid(), role: "assistant", text: "Or just **show your phone to the server** 👇", serve: dish, lang: s.result.restaurant_language } as Msg);
    } catch (e) {
      push({ id: uid(), role: "assistant", text: `⚠️ ${(e as Error).message}` });
    } finally {
      setBusy("");
    }
  }

  function newChat() {
    localStorage.removeItem(STORE);
    setCtx({});
    setMsgs([welcomeBack()]);
  }

  const allergies = profile?.allergies || [];
  const last = msgs[msgs.length - 1];

  return (
    <div className="-mx-5 -mb-10 flex min-h-dvh flex-col bg-white lg:fixed lg:inset-0 lg:m-0 lg:flex-row">
      <aside className="hidden w-64 shrink-0 flex-col gap-1 border-r border-stone-100 bg-stone-50 p-3 lg:flex">
        <Link href="/" className="mb-3 flex items-center gap-2 px-2 pt-1 text-lg font-bold text-orange-600"><Mandu size={32} />MenuMate</Link>
        <button type="button" onClick={newChat} disabled={step !== 3} className="rounded-xl border border-stone-200 bg-white px-3 py-2 text-left text-sm font-medium hover:bg-stone-100 disabled:opacity-50">✏️ New chat</button>
        <button type="button" onClick={() => file.current?.click()} disabled={step !== 3 || !!busy} className="rounded-xl px-3 py-2 text-left text-sm hover:bg-stone-100 disabled:opacity-50">📷 Scan a menu</button>
        <Link href="/history" className="rounded-xl px-3 py-2 text-sm hover:bg-stone-100">📒 Food diary</Link>
        {profile && (
          <div className="mt-4 rounded-xl bg-white p-3 text-xs leading-relaxed text-stone-600 ring-1 ring-stone-100">
            <p className="mb-1 font-semibold text-stone-800">Your taste</p>
            {!!profile.favorites?.length && <p>❤️ {profile.favorites.join(", ")}</p>}
            {!!profile.dislikes?.length && <p>🙅 {profile.dislikes.join(", ")}</p>}
            <p>🥜 {profile.allergies?.length ? profile.allergies.join(", ") : "No allergies"}</p>
            {profile.diet && profile.diet !== "none" && <p>🥗 {profile.diet}</p>}
            <p>🌶️ {["No spice", "Mild", "Medium", "Extra hot"][profile.spice ?? 1]}</p>
            <button type="button" onClick={() => step === 3 && send("I want to change my preferences")} className="mt-2 font-medium text-orange-700">Change in chat →</button>
          </div>
        )}
        <button type="button" onClick={signOut} className="mt-auto rounded-xl px-3 py-2 text-left text-sm text-stone-500 hover:bg-stone-100">↪ Sign out</button>
      </aside>
      <div className="flex min-h-dvh flex-1 flex-col lg:min-h-0 lg:overflow-y-auto">
      <header className="sticky top-0 z-10 flex lg:hidden items-center justify-between border-b border-stone-100 bg-white/90 px-4 py-3 backdrop-blur">
        <Link href="/" className="flex items-center gap-1.5 font-bold text-orange-600"><Mandu size={28} />MenuMate</Link>
        <div className="flex items-center gap-1 text-sm">
          <Link href="/history" className="rounded-lg px-2 py-1 text-stone-600 hover:bg-stone-100">📒 Diary</Link>
          <button type="button" onClick={signOut} className="rounded-lg px-2 py-1 text-stone-600 hover:bg-stone-100" aria-label="Sign out">↪</button>
          {step === 3 && <button type="button" onClick={newChat} className="rounded-lg px-2 py-1 text-stone-600 hover:bg-stone-100" aria-label="New chat">✏️ New</button>}
        </div>
      </header>

      <div className="flex-1 space-y-5 px-4 py-5 pb-40 lg:mx-auto lg:w-full lg:max-w-3xl lg:pt-10">
        {guest && (
          <div className="flex items-center gap-3 rounded-2xl bg-orange-50 px-4 py-3 text-sm ring-1 ring-orange-200">
            <span className="text-xl">💾</span>
            <p className="flex-1 text-stone-700">You&apos;re trying MenuMate as a guest. <b>Sign up</b> to keep your taste profile and food diary on any device.</p>
            <Link href="/login?next=/chat" className="shrink-0 rounded-xl bg-orange-600 px-3 py-1.5 font-semibold text-white">Sign up</Link>
          </div>
        )}
        {msgs.map((m) => m.role === "user" ? (
          <div key={m.id} className="flex justify-end">
            {m.image
              // eslint-disable-next-line @next/next/no-img-element
              ? <img src={m.image} alt="Menu photo" className="max-h-64 max-w-[70%] rounded-2xl object-cover shadow" />
              : <div className="max-w-[80%] whitespace-pre-wrap rounded-3xl bg-stone-100 px-4 py-2.5">{m.text}</div>}
          </div>
        ) : (
          <div key={m.id} className="flex gap-2.5">
            <Mandu mood={m.mood || (m.text?.startsWith("⚠️") ? "warn" : "happy")} size={36} className="shrink-0" />
            <div className="min-w-0 flex-1 space-y-3 pt-1 leading-relaxed">
              {m.text && <div className="space-y-1">{md(m.text)}</div>}
              {m.serve && (
                <button type="button" onClick={() => setServing({ dish: m.serve!, lang: m.lang })}
                  className="w-full rounded-2xl bg-stone-900 px-4 py-3 text-left text-white active:scale-[0.98]">
                  <span className="block text-xs uppercase tracking-wide text-stone-400">🙋 Show the server</span>
                  <span className="text-xl font-bold">{m.serve.original_name}</span>
                  {allergies.length > 0 && <span className="ml-2 text-sm text-red-300">+ allergy note</span>}
                </button>
              )}
              {m.scan && (
                <>
                  <Carousel scan={m.scan} allergies={allergies} onOpen={(pick, rank) => setSheet({ scan: m.scan!, pick, rank })} />
                  <FullMenu scan={m.scan} allergies={allergies} onOpen={(pick, rank) => setSheet({ scan: m.scan!, pick, rank })} />
                </>
              )}
              {m === last && !busy && !!m.quick?.length && (
                <div className="flex flex-wrap gap-2 pt-1">
                  {m.quick.map((q) => (
                    <button key={q} type="button" onClick={() => send(q)} className="rounded-full border border-orange-300 bg-orange-50 px-3 py-1.5 text-sm font-medium text-orange-800 active:scale-95">{q}</button>
                  ))}
                </div>
              )}
            </div>
          </div>
        ))}
        {busy && (
          <div className="flex gap-2.5">
            <Mandu mood="think" size={36} className="shrink-0 animate-pulse" />
            <div className="flex items-center gap-2 pt-1 text-stone-500">
              <span className="flex gap-1"><i className="h-2 w-2 animate-bounce rounded-full bg-stone-400" /><i className="h-2 w-2 animate-bounce rounded-full bg-stone-400 [animation-delay:.15s]" /><i className="h-2 w-2 animate-bounce rounded-full bg-stone-400 [animation-delay:.3s]" /></span>
              <span className="text-sm">{busy}</span>
            </div>
          </div>
        )}
        <div ref={end} />
      </div>

      <form onSubmit={(e) => { e.preventDefault(); send(input); }}
        className="fixed inset-x-0 bottom-0 z-20 mx-auto max-w-md bg-gradient lg:left-64 lg:max-w-3xl-to-t from-white via-white to-white/0 px-3 pb-[max(env(safe-area-inset-bottom),12px)] pt-4">
        <div className="flex items-end gap-2 rounded-3xl border border-stone-200 bg-white p-1.5 shadow-lg">
          <button type="button" disabled={step !== 3 || !!busy} onClick={() => file.current?.click()} aria-label="Snap or attach a menu photo"
            className="flex h-10 w-10 shrink-0 items-center justify-center rounded-full bg-stone-100 text-xl disabled:opacity-40">📷</button>
          <textarea value={input} onChange={(e) => setInput(e.target.value)} rows={1}
            onKeyDown={(e) => { if (e.key === "Enter" && !e.shiftKey) { e.preventDefault(); send(input); } }}
            placeholder={step === 3 ? "Message MenuMate or snap a menu…" : "Type your answer…"}
            className="max-h-32 min-h-10 flex-1 resize-none bg-transparent px-1 py-2 outline-none" />
          <button type="submit" disabled={!input.trim() || !!busy} aria-label="Send"
            className="flex h-10 w-10 shrink-0 items-center justify-center rounded-full bg-orange-600 text-lg font-bold text-white disabled:bg-stone-300">↑</button>
        </div>
        <input ref={file} type="file" accept="image/*" className="hidden"
          onChange={(e) => { const f = e.target.files?.[0]; e.target.value = ""; if (f) scan(f); }} />
      </form>
      </div>

      {sheet && (() => {
        const dish = sheet.scan.result.dishes[sheet.pick.index];
        return <DishSheet pick={sheet.pick} dish={dish} rank={sheet.rank} lang={sheet.scan.result.restaurant_language} allergies={allergies}
          onClose={() => setSheet(null)} onChoose={choose} onServe={() => setServing({ dish, lang: sheet.scan.result.restaurant_language })} />;
      })()}
      {serving && <ShowServer dish={serving.dish} lang={serving.lang} allergies={allergies} onClose={() => setServing(null)} />}
    </div>
  );
}

export default function ChatPage() {
  return <Suspense><Chat /></Suspense>;
}
