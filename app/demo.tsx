"use client";

import { useEffect, useRef, useState } from "react";
import { Mandu } from "@/lib/mascot";

const W = "https://thumb.wikimedia.org/wikipedia/commons/thumb";
const PICKS = [
  { name: "Bulgogi", ko: "불고기", why: "You love grilled meat", img: `${W}/c/ce/Bulgogi_2.jpg/330px-Bulgogi_2.jpg` },
  { name: "Bibimbap", ko: "비빔밥", why: "Veggies + rice, mild", img: `${W}/4/44/Dolsot-bibimbap.jpg/330px-Dolsot-bibimbap.jpg` },
  { name: "Japchae", ko: "잡채", why: "Noodles, no shellfish", img: `${W}/c/c8/Polish_Korean_Cuisine_and_Culture_Exchanges_Gradmother%E2%80%99s_Recipes_05.jpg/330px-Polish_Korean_Cuisine_and_Culture_Exchanges_Gradmother%E2%80%99s_Recipes_05.jpg` },
];
const LAST = 8;

export function Demo() {
  const [step, setStep] = useState(0);
  const box = useRef<HTMLDivElement>(null);
  useEffect(() => {
    const t = setTimeout(() => setStep((s) => (s >= LAST ? 0 : s + 1)), step === 0 ? 700 : step === 2 ? 2200 : step >= LAST ? 3500 : 1600);
    return () => clearTimeout(t);
  }, [step]);
  useEffect(() => { box.current?.scrollTo({ top: box.current.scrollHeight, behavior: "smooth" }); }, [step]);

  const bot = (children: React.ReactNode, mood: "happy" | "think" = "happy") => (
    <div className="flex animate-[pop_.35s_ease-out] gap-1.5">
      <Mandu mood={mood} size={22} className="shrink-0" />
      <div className="min-w-0 flex-1 text-[11px] leading-snug">{children}</div>
    </div>
  );
  const me = (children: React.ReactNode) => <div className="flex animate-[pop_.35s_ease-out] justify-end">{children}</div>;

  return (
    <div aria-label="Animated demo of MenuMate" className="mx-auto w-[260px] rounded-[2.2rem] bg-stone-900 p-2 shadow-2xl ring-1 ring-stone-700">
      <div className="flex h-[500px] flex-col overflow-hidden rounded-[1.8rem] bg-white">
        <div className="flex items-center gap-1 border-b border-stone-100 px-3 py-2 text-xs font-bold text-orange-600"><Mandu size={18} />MenuMate</div>
        <div ref={box} className="flex-1 space-y-2.5 overflow-hidden px-2.5 py-3">
          {bot(<p>Hi! I&apos;m <b>Mandu</b> 🥟 Snap a menu and I&apos;ll pick dishes for you.</p>)}
          {step >= 1 && me(
            // eslint-disable-next-line @next/next/no-img-element
            <img src="/sample-menu.jpg" alt="" className="h-24 rounded-xl object-cover shadow" />,
          )}
          {step === 2 && bot(<p className="text-stone-500">Reading 14 dishes… <span className="animate-pulse">●●●</span></p>, "think")}
          {step >= 3 && bot(
            <>
              <p>Your <b>top 3</b> 👇</p>
              <div className="mt-1.5 flex gap-1.5 overflow-hidden">
                {PICKS.map((p, i) => (
                  <div key={p.name} className={`w-[42%] shrink-0 overflow-hidden rounded-lg bg-white shadow ring-1 ring-stone-200 transition ${step >= 4 && i === 0 ? "ring-2 ring-orange-500" : ""}`}>
                    {/* eslint-disable-next-line @next/next/no-img-element */}
                    <img src={p.img} alt="" className="h-14 w-full object-cover" />
                    <div className="p-1">
                      <p className="truncate text-[9px] font-semibold text-orange-700">✨ {p.why}</p>
                      <p className="text-[10px] font-bold">{p.name} <span className="font-normal text-stone-400">{p.ko}</span></p>
                    </div>
                  </div>
                ))}
              </div>
            </>,
          )}
          {step >= 5 && me(<div className="rounded-2xl bg-stone-100 px-2.5 py-1.5 text-[11px]">I&apos;ll order Bulgogi!</div>)}
          {step >= 6 && bot(<p>Say <b>&quot;저기요!&quot;</b> (jeogiyo) to call the server, then <b>&quot;불고기 하나 주세요&quot;</b> 🙌</p>)}
          {step >= 7 && bot(
            <div className="rounded-xl bg-stone-900 px-2.5 py-2 text-white">
              <p className="text-[8px] uppercase tracking-wide text-stone-400">🙋 Show the server</p>
              <p className="text-lg font-bold">불고기</p>
              <p className="text-[9px] text-red-300">저는 갑각류 알레르기가 있어요</p>
            </div>,
          )}
        </div>
        <div className="m-2 flex items-center gap-1.5 rounded-full border border-stone-200 p-1 text-[10px] text-stone-400">
          <span className={`flex h-6 w-6 items-center justify-center rounded-full bg-stone-100 ${step === 0 ? "animate-pulse ring-2 ring-orange-400" : ""}`}>📷</span>
          Message MenuMate or snap a menu…
        </div>
      </div>
    </div>
  );
}
