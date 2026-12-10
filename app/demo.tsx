"use client";

import { useEffect, useRef, useState } from "react";
import { Mandu } from "@/lib/mascot";

const W = "https://thumb.wikimedia.org/wikipedia/commons/thumb";
const PICKS = [
  { name: "Abalone Porridge", ko: "전복죽", price: "16,000", why: "Mild & comforting, Jeju's #1 dish", img: `${W}/a/a8/Korean_abalone_porridge-Jeonbokjuk-02.jpg/330px-Korean_abalone_porridge-Jeonbokjuk-02.jpg` },
  { name: "Abalone Bibimbap", ko: "생전복비빔밥", price: "13,000", why: "Fresh abalone + veggies, not spicy", img: `${W}/4/44/Dolsot-bibimbap.jpg/330px-Dolsot-bibimbap.jpg` },
  { name: "Abalone Hot Pot", ko: "생전복뚝배기", price: "13,000", why: "Hearty seafood stew you'll love", img: `${W}/6/64/Korean_stew-Two_jjigae_in_ttukbaegi-01.jpg/330px-Korean_stew-Two_jjigae_in_ttukbaegi-01.jpg` },
];
// step: 0-1 splash, 2-3 camera, 4+ chat
const TIMES = [1400, 900, 1300, 500, 900, 2200, 1500, 1300, 1300, 1400, 1500, 3200];
const LAST = TIMES.length - 1;

export function Demo() {
  const [step, setStep] = useState(0);
  const box = useRef<HTMLDivElement>(null);
  useEffect(() => {
    const t = setTimeout(() => setStep((s) => (s >= LAST ? 0 : s + 1)), TIMES[step]);
    return () => clearTimeout(t);
  }, [step]);
  useEffect(() => { box.current?.scrollTo({ top: box.current.scrollHeight, behavior: "smooth" }); }, [step]);
  const slide = step >= 8 ? 0 : step === 7 ? 2 : step === 6 ? 1 : 0;

  const bot = (children: React.ReactNode, mood: "happy" | "think" = "happy") => (
    <div className="flex animate-[pop_.35s_ease-out] gap-1.5">
      <Mandu mood={mood} size={24} className="shrink-0" />
      <div className="min-w-0 flex-1 text-[12px] leading-snug">{children}</div>
    </div>
  );
  const me = (children: React.ReactNode) => <div className="flex animate-[pop_.35s_ease-out] justify-end">{children}</div>;

  return (
    <div aria-label="Animated demo of MenuMate" className="relative mx-auto text-left w-[290px] sm:w-[310px]">
      <div className="absolute -left-[3px] top-28 h-10 w-[3px] rounded-l bg-stone-700" />
      <div className="absolute -left-[3px] top-44 h-14 w-[3px] rounded-l bg-stone-700" />
      <div className="absolute -right-[3px] top-36 h-16 w-[3px] rounded-r bg-stone-700" />
      <div className="rounded-[3rem] bg-stone-900 p-[10px] shadow-[0_30px_80px_-20px_rgba(234,88,12,.45)] ring-1 ring-stone-700">
        <div className="relative flex h-[600px] flex-col overflow-hidden rounded-[2.4rem] bg-white">
          <div className="absolute left-1/2 top-2 z-30 h-6 w-24 -translate-x-1/2 rounded-full bg-black" />
          <div className={`relative z-20 flex justify-between px-6 pb-1 pt-2.5 text-[11px] font-semibold ${step < 4 && step >= 2 ? "text-white" : "text-stone-900"}`}>
            <span>9:41</span><span>●●● ▮</span>
          </div>

          {step < 2 && (
            <div className="absolute inset-0 z-10 flex animate-[pop_.4s_ease-out] flex-col items-center justify-center gap-3 bg-gradient-to-b from-orange-400 to-orange-600 text-white">
              <div className="rounded-[1.6rem] bg-white p-3 shadow-xl"><Mandu size={64} /></div>
              <p className="text-2xl font-extrabold">MenuMate</p>
              <p className="text-xs opacity-80">Your food buddy for any menu</p>
            </div>
          )}

          {(step === 2 || step === 3) && (
            <div className="absolute inset-0 z-10 flex flex-col bg-black">
              {/* eslint-disable-next-line @next/next/no-img-element */}
              <img src="/demo-menu.jpg" alt="" className="mt-16 w-full scale-[1.35] object-cover" />
              <div className="pointer-events-none absolute inset-x-8 top-24 h-48 rounded-xl border-2 border-white/80" />
              <p className="absolute inset-x-0 top-[19rem] text-center text-xs text-white/80">Point at the menu</p>
              <div className="absolute inset-x-0 bottom-10 flex justify-center">
                <div className={`h-16 w-16 rounded-full border-4 border-white ${step === 3 ? "bg-white" : "bg-white/30"}`} />
              </div>
              {step === 3 && <div className="absolute inset-0 animate-[flash_.5s_ease-out_forwards] bg-white" />}
            </div>
          )}

          <div className="flex items-center gap-2 border-b border-stone-100 px-3 pb-2">
            <span className="text-stone-400">‹</span>
            <Mandu size={28} />
            <div className="leading-tight">
              <p className="text-[12px] font-bold">Mandu</p>
              <p className="text-[10px] text-green-600">{step === 5 ? "reading the menu…" : "online"}</p>
            </div>
          </div>
          <div ref={box} className="flex-1 space-y-2.5 overflow-hidden px-3 py-3">
            {bot(<p>Hi! I&apos;m <b>Mandu</b> 🥟 Snap any menu and I&apos;ll pick dishes for you.</p>)}
            {step >= 4 && me(
              // eslint-disable-next-line @next/next/no-img-element
              <img src="/demo-menu.jpg" alt="" className="h-24 w-36 rounded-2xl object-cover shadow" />,
            )}
            {step === 5 && bot(<p className="text-stone-500">Reading 16 dishes <span className="animate-pulse">●●●</span></p>, "think")}
            {step >= 6 && bot(
              <>
                <p>I read <b>16 dishes</b>. Your <b>top 3</b> 👇</p>
                <div className="mt-1.5 overflow-hidden">
                  <div className="flex gap-2 transition-transform duration-700" style={{ transform: `translateX(-${slide * 62}%)` }}>
                    {PICKS.map((p, i) => (
                      <div key={p.name} className={`w-[78%] shrink-0 overflow-hidden rounded-xl bg-white shadow ring-1 ${step >= 8 && i === 0 ? "ring-2 ring-orange-500" : "ring-stone-200"}`}>
                        <div className="relative">
                          {/* eslint-disable-next-line @next/next/no-img-element */}
                          <img src={p.img} alt="" className="h-24 w-full object-cover" />
                          <span className="absolute left-1.5 top-1.5 rounded-full bg-orange-600 px-1.5 text-[9px] font-bold text-white">#{i + 1} for you</span>
                        </div>
                        <div className="p-2">
                          <p className="text-[10px] font-semibold text-orange-700">✨ {p.why}</p>
                          <p className="flex justify-between text-[12px] font-bold">{p.name}<span className="font-normal text-stone-500">{p.price}</span></p>
                          <p className="text-[10px] text-stone-400">{p.ko}</p>
                        </div>
                      </div>
                    ))}
                  </div>
                </div>
              </>,
            )}
            {step >= 9 && me(<div className="rounded-2xl bg-stone-100 px-3 py-1.5 text-[12px]">I&apos;ll order the porridge!</div>)}
            {step >= 10 && bot(<p>Say <b>&quot;저기요!&quot;</b> (jeogiyo) to call the server, then <b>&quot;전복죽 하나 주세요&quot;</b> 🙌</p>)}
            {step >= 11 && bot(
              <div className="rounded-xl bg-stone-900 px-3 py-2 text-white">
                <p className="text-[9px] uppercase tracking-wide text-stone-400">🙋 Show the server</p>
                <p className="text-xl font-bold">전복죽</p>
              </div>,
            )}
          </div>
          <div className="mx-2.5 mb-5 flex items-center gap-1.5 rounded-full border border-stone-200 p-1 text-[11px] text-stone-400">
            <span className={`flex h-7 w-7 items-center justify-center rounded-full bg-stone-100 ${step >= 4 ? "" : "ring-2 ring-orange-400"}`}>📷</span>
            Message Mandu…
          </div>
          <div className="absolute bottom-1.5 left-1/2 h-1 w-28 -translate-x-1/2 rounded-full bg-stone-900" />
        </div>
      </div>
    </div>
  );
}
