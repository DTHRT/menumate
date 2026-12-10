import Link from "next/link";

export default function Home() {
  return (
    <div className="flex flex-1 flex-col justify-center gap-8 py-10">
      <div className="flex items-center gap-2 text-lg font-bold text-orange-600">
        <span className="text-3xl">🍜</span> MenuMate
      </div>
      <h1 className="text-4xl font-extrabold leading-tight">
        Snap any menu.
        <br />
        <span className="text-orange-600">Get 3 dishes you&apos;ll love.</span>
      </h1>
      <p className="text-stone-600">
        Traveling and can&apos;t read the menu? Take a photo. MenuMate translates every dish and picks the three that fit
        your taste, allergies and what you ordered before.
      </p>
      <div className="flex flex-col gap-3">
        <Link href="/chat" className="rounded-2xl bg-orange-600 px-6 py-4 text-center text-lg font-semibold text-white shadow-lg active:scale-[0.98]">
          💬 Start chatting
        </Link>
        <Link href="/chat?sample=1" className="rounded-2xl border-2 border-orange-600 bg-white px-6 py-4 text-center text-lg font-semibold text-orange-700 active:scale-[0.98]">
          🇰🇷 Try with a sample Korean menu
        </Link>
      </div>
      <ul className="grid grid-cols-3 gap-2 text-center text-xs text-stone-600">
        <li className="rounded-xl bg-white p-3"><div className="text-2xl">🌍</div>Any language</li>
        <li className="rounded-xl bg-white p-3"><div className="text-2xl">🥜</div>Allergy-safe</li>
        <li className="rounded-xl bg-white p-3"><div className="text-2xl">🧠</div>Learns your taste</li>
      </ul>
      <p className="text-center text-xs text-stone-400">Built with Supabase · Next.js · GPT-4o</p>
    </div>
  );
}
