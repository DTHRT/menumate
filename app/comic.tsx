"use client";

import { useEffect, useState } from "react";

export type Panel = { src: string; caption: string };

export function Comic({ panels }: { panels: Panel[] }) {
  const [i, setI] = useState(0);
  const [paused, setPaused] = useState(false);
  useEffect(() => {
    if (paused) return;
    const t = setTimeout(() => setI((x) => (x + 1) % panels.length), 3500);
    return () => clearTimeout(t);
  }, [i, paused, panels.length]);
  const problem = i < 2;

  return (
    <div className="mx-auto flex w-full max-w-4xl flex-col gap-3 lg:flex-row lg:gap-5" onMouseEnter={() => setPaused(true)} onMouseLeave={() => setPaused(false)}>
      <figure className="relative flex-1 overflow-hidden rounded-3xl bg-white shadow-lg ring-1 ring-orange-100">
        <div className="relative aspect-square lg:aspect-[4/3]">
          {panels.map((p, n) => (
            // eslint-disable-next-line @next/next/no-img-element
            <img key={p.src} src={p.src} alt={p.caption}
              className={`absolute inset-0 h-full w-full object-cover transition-opacity duration-700 ${n === i ? "opacity-100" : "opacity-0"}`} />
          ))}
          <span className={`absolute left-4 top-4 rounded-full px-3 py-1 text-xs font-bold uppercase tracking-wide text-white shadow ${problem ? "bg-stone-700" : "bg-orange-600"}`}>
            {problem ? "😣 The problem" : "🥟 With Mandu"}
          </span>
        </div>
        <figcaption className="flex items-center gap-3 p-4 text-lg font-bold lg:text-2xl">
          <span className={`flex h-9 w-9 shrink-0 items-center justify-center rounded-full text-base text-white ${problem ? "bg-stone-600" : "bg-orange-500"}`}>{i + 1}</span>
          {panels[i].caption}
        </figcaption>
        <div className="absolute inset-x-0 bottom-0 h-1 bg-orange-100">
          <div key={`${i}-${paused}`} className={`h-full bg-orange-500 ${paused ? "w-full" : "animate-[grow_3.5s_linear]"}`} />
        </div>
      </figure>
      <ol className="grid grid-cols-5 gap-2 lg:flex lg:w-48 lg:flex-col">
        {panels.map((p, n) => (
          <li key={p.src}>
            <button type="button" onClick={() => setI(n)} aria-label={`Step ${n + 1}: ${p.caption}`}
              className={`relative flex w-full items-center gap-2 overflow-hidden rounded-xl text-left transition lg:bg-white lg:p-1.5 lg:shadow-sm ${n === i ? "ring-2 ring-orange-500" : "opacity-60 hover:opacity-100"}`}>
              {/* eslint-disable-next-line @next/next/no-img-element */}
              <img src={p.src} alt="" className={`aspect-square w-full rounded-lg object-cover lg:w-14 ${n < 2 ? "grayscale-[40%]" : ""}`} />
              <span className={`absolute left-1 top-1 flex h-5 w-5 items-center justify-center rounded-full text-[11px] font-bold text-white lg:static lg:shrink-0 ${n < 2 ? "bg-stone-600" : "bg-orange-500"}`}>{n + 1}</span>
              <span className="hidden text-xs font-medium leading-tight text-stone-700 lg:block">{p.caption}</span>
            </button>
          </li>
        ))}
      </ol>
    </div>
  );
}
