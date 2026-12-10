"use client";
import type { Dish } from "@/lib/supabase";

export const PLEASE: Record<string, string> = {
  Korean: "이거 주세요", Japanese: "これをください", Chinese: "我要这个", Thai: "ขออันนี้", Vietnamese: "Cho tôi món này",
  Spanish: "Quiero esto, por favor", French: "Je voudrais ceci, s'il vous plaît", Italian: "Vorrei questo, per favore", German: "Das hätte ich gern",
};

const ALLERGY_KO: Record<string, string> = {
  Peanuts: "땅콩", "Tree nuts": "견과류", Shellfish: "갑각류·조개류", Fish: "생선", Dairy: "유제품",
  Eggs: "계란", Gluten: "밀(글루텐)", Soy: "대두(콩)", Sesame: "참깨",
};

export function ShowServer({ dish, lang, allergies = [], onClose }: { dish: Dish; lang?: string; allergies?: string[]; onClose: () => void }) {
  const ko = lang === "Korean";
  return (
    <div onClick={onClose} className="fixed inset-0 z-[60] flex flex-col items-center justify-center gap-6 bg-white p-8 text-center">
      <p className="text-sm text-stone-400">Turn your phone to the server</p>
      <div className="text-6xl font-extrabold leading-tight break-keep">{dish.original_name}</div>
      {lang && PLEASE[lang] && <div className="text-3xl font-semibold text-orange-600">{PLEASE[lang]}</div>}
      <div className="text-lg text-stone-500">{dish.english_name}{dish.price ? ` · ${dish.price}` : ""}</div>
      {allergies.length > 0 && (
        <div className="mt-2 w-full max-w-sm rounded-2xl border-2 border-red-300 bg-red-50 p-4">
          {ko ? (
            <>
              <div className="text-2xl font-bold text-red-700 break-keep">저는 {allergies.map((a) => ALLERGY_KO[a] || a).join(", ")} 알레르기가 있어요.</div>
              <div className="mt-1 text-lg font-semibold text-red-700 break-keep">빼 주실 수 있나요?</div>
            </>
          ) : <div className="text-2xl font-bold text-red-700">Allergy: {allergies.join(", ")}</div>}
          <div className="mt-2 text-sm text-red-600">I&apos;m allergic to {allergies.join(", ").toLowerCase()}. Can you leave it out?</div>
        </div>
      )}
      <p className="mt-10 text-xs text-stone-400">Tap anywhere to close</p>
    </div>
  );
}
