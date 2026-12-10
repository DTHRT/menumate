import Link from "next/link";
import { Mandu } from "@/lib/mascot";
import { Demo } from "./demo";
import { Comic } from "./comic";

const COMIC: { src: string; caption: string }[] = [
  { src: "/comic/1-confused.webp", caption: "A menu you can't read." },
  { src: "/comic/2-allergy.webp", caption: "Peanuts? Shrimp? No way to tell." },
  { src: "/comic/3-snap.webp", caption: "Snap the menu. Mandu reads it for you." },
  { src: "/comic/4-picks.webp", caption: "3 dishes picked for your taste, allergy-safe." },
  { src: "/comic/5-order.webp", caption: "Order with confidence. Enjoy!" },
];

const STEPS = [
  { icon: "💬", title: "Tell Mandu your taste", text: "A 30-second chat: what you love, allergies, how spicy." },
  { icon: "📸", title: "Snap any menu", text: "Korean, Japanese, Thai… GPT-4o reads and translates every dish." },
  { icon: "🥟", title: "Get your top 3", text: "Photos, what's in it, why it fits you — and how to order it." },
];

export default function Home() {
  return (
    <div className="flex flex-1 flex-col gap-10 py-8 lg:w-[min(72rem,calc(100vw-4rem))] lg:self-center lg:gap-16 lg:py-10">
      <nav className="flex items-center justify-between">
        <div className="flex items-center gap-2 text-lg font-bold text-orange-600"><Mandu size={34} /> MenuMate</div>
        <Link href="/login?next=/chat" className="rounded-full px-3 py-1.5 text-sm font-semibold text-orange-700 ring-1 ring-orange-300">Log in</Link>
      </nav>

      <section className="flex flex-col items-center gap-10 lg:min-h-[80vh] lg:flex-row lg:justify-between lg:gap-12">
        <div className="flex flex-col items-center gap-6 text-center lg:max-w-xl lg:items-start lg:text-left">
        <span className="rounded-full bg-orange-100 px-3 py-1 text-sm font-semibold text-orange-700">🥟 Your AI food buddy for any menu</span>
        <h1 className="text-4xl font-extrabold leading-tight tracking-tight sm:text-5xl lg:text-6xl">
          Snap any menu.
          <br />
          <span className="text-orange-600">Get 3 dishes you&apos;ll love.</span>
        </h1>
        <p className="max-w-xl text-stone-600 lg:text-lg">
          Can&apos;t read the menu? Mandu reads it for you and picks the dishes that fit your taste and allergies,
          then tells you exactly what to say to order.
        </p>
        <div className="flex w-full flex-col gap-3 sm:w-auto sm:flex-row lg:flex-col xl:flex-row">
          <Link href="/login?next=/chat" className="rounded-2xl bg-orange-600 px-6 py-4 text-center text-lg font-semibold text-white shadow-lg active:scale-[0.98]">
            💬 Start chatting — free
          </Link>
          <Link href="/login?next=%2Fchat%3Fsample%3D1" className="rounded-2xl border-2 border-orange-600 bg-white px-6 py-4 text-center text-lg font-semibold text-orange-700 active:scale-[0.98]">
            🇰🇷 Try a sample Korean menu
          </Link>
        </div>
        </div>
        <div className="shrink-0"><Demo /></div>
      </section>

      <section id="comic" className="flex flex-col gap-6">
        <div className="text-center">
          <h2 className="text-2xl font-bold lg:text-4xl">Lost in the menu? 😵</h2>
          <p className="mt-1 text-stone-500">Every traveler knows this moment. Here&apos;s how Mandu fixes it.</p>
        </div>
        <Comic panels={COMIC} />
      </section>

      <section className="flex flex-col gap-3">
        <h2 className="text-xl font-bold lg:text-3xl">How it works</h2>
        <div className="flex flex-col gap-3 lg:grid lg:grid-cols-3">
        {STEPS.map((s, i) => (
          <div key={s.title} className="flex items-start gap-3 rounded-2xl bg-white p-4 shadow-sm ring-1 ring-orange-100">
            <div className="flex h-11 w-11 shrink-0 items-center justify-center rounded-full bg-orange-100 text-2xl">{s.icon}</div>
            <div>
              <p className="font-semibold">{i + 1}. {s.title}</p>
              <p className="text-sm text-stone-600">{s.text}</p>
            </div>
          </div>
        ))}
        </div>
      </section>

      <ul className="grid grid-cols-3 gap-2 text-center text-xs text-stone-600">
        <li className="rounded-xl bg-white p-3"><div className="text-2xl">🌍</div>Any language</li>
        <li className="rounded-xl bg-white p-3"><div className="text-2xl">🥜</div>Allergy-safe</li>
        <li className="rounded-xl bg-white p-3"><div className="text-2xl">🙋</div>Order like a local</li>
      </ul>
      <p className="text-center text-xs text-stone-400">Built with Supabase (Auth · Postgres + RLS · Storage · Edge Functions) · Next.js · GPT-4o</p>
    </div>
  );
}
