"use client";
import type { Dish } from "@/lib/supabase";

export const PLEASE: Record<string, string> = {
  Korean: "이거 주세요", Japanese: "これをください", Chinese: "我要这个", Thai: "ขออันนี้", Vietnamese: "Cho tôi món này",
  Spanish: "Quiero esto, por favor", French: "Je voudrais ceci, s'il vous plaît", Italian: "Vorrei questo, per favore", German: "Das hätte ich gern",
};

export function ShowServer({ dish, lang, onClose }: { dish: Dish; lang?: string; onClose: () => void }) {
  return (
    <div onClick={onClose} className="fixed inset-0 z-[60] flex flex-col items-center justify-center gap-6 bg-white p-8 text-center">
      <p className="text-sm text-stone-400">Turn your phone to the server</p>
      <div className="text-6xl font-extrabold leading-tight break-keep">{dish.original_name}</div>
      {lang && PLEASE[lang] && <div className="text-3xl font-semibold text-orange-600">{PLEASE[lang]}</div>}
      <div className="text-lg text-stone-500">{dish.english_name}{dish.price ? ` · ${dish.price}` : ""}</div>
      <p className="mt-10 text-xs text-stone-400">Tap anywhere to close</p>
    </div>
  );
}
