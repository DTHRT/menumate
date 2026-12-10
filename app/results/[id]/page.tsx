"use client";
import { use, useEffect, useState } from "react";
import Link from "next/link";
import { ensureUser, getProfile, supabase, type Dish, type ScanResult } from "@/lib/supabase";
import { Peppers, Spinner } from "@/lib/ui";

function AllergyWarning({ dish, allergies }: { dish: Dish; allergies: string[] }) {
  const hit = (dish.allergens || []).filter((a) => allergies.includes(a));
  if (!hit.length) return null;
  return <span className="rounded-full bg-red-100 px-2 py-0.5 text-xs font-semibold text-red-700">⚠️ Contains {hit.join(", ").toLowerCase()}</span>;
}

const PLEASE: Record<string, string> = {
  Korean: "이거 주세요", Japanese: "これをください", Chinese: "我要这个", Thai: "ขออันนี้", Vietnamese: "Cho tôi món này",
  Spanish: "Quiero esto, por favor", French: "Je voudrais ceci, s'il vous plaît", Italian: "Vorrei questo, per favore", German: "Das hätte ich gern",
};

function ShowServer({ dish, lang, onClose }: { dish: Dish; lang?: string; onClose: () => void }) {
  return (
    <div onClick={onClose} className="fixed inset-0 z-50 flex flex-col items-center justify-center gap-6 bg-white p-8 text-center">
      <p className="text-sm text-stone-400">Turn your phone to the server</p>
      <div className="text-6xl font-extrabold leading-tight break-keep">{dish.original_name}</div>
      {lang && PLEASE[lang] && <div className="text-3xl font-semibold text-orange-600">{PLEASE[lang]}</div>}
      <div className="text-lg text-stone-500">{dish.english_name}{dish.price ? ` · ${dish.price}` : ""}</div>
      <p className="mt-10 text-xs text-stone-400">Tap anywhere to close</p>
    </div>
  );
}

function OrderButton({ dish, scanId, big }: { dish: Dish; scanId: string; big?: boolean }) {
  const [state, setState] = useState<"idle" | "saving" | "done">("idle");
  async function order() {
    setState("saving");
    await ensureUser();
    const { error } = await supabase.from("orders").insert({ scan_id: scanId, dish_name: dish.original_name, english_name: dish.english_name });
    setState(error ? "idle" : "done");
  }
  return (
    <button type="button" disabled={state !== "idle"} onClick={order}
      className={`${big ? "w-full py-3 text-base" : "shrink-0 whitespace-nowrap px-3 py-1.5 text-xs"} rounded-xl font-semibold ${state === "done" ? "bg-green-600 text-white" : big ? "bg-orange-600 text-white" : "border border-orange-600 text-orange-700"}`}>
      {state === "done" ? "✓ Ordered — I'll remember" : state === "saving" ? "Saving…" : "I ordered this"}
    </button>
  );
}

export default function Results({ params }: { params: Promise<{ id: string }> }) {
  const { id } = use(params);
  const [result, setResult] = useState<ScanResult | null>(null);
  const [error, setError] = useState("");
  const [allergies, setAllergies] = useState<string[]>([]);
  const [showing, setShowing] = useState<Dish | null>(null);

  useEffect(() => {
    ensureUser().then(async (u) => {
      getProfile(u.id).then((p) => p && setAllergies(p.allergies));
      const { data, error } = await supabase.from("scans").select("result").eq("id", id).maybeSingle();
      if (error || !data) setError(error?.message || "Scan not found");
      else setResult(data.result as ScanResult);
    }).catch((e) => setError(e.message));
  }, [id]);

  if (error) return <p className="py-10 text-red-600">{error}</p>;
  if (!result) return <Spinner label="Loading your picks…" />;
  const medals = ["🥇", "🥈", "🥉"];

  return (
    <div className="flex flex-col gap-6 py-8">
      {showing && <ShowServer dish={showing} lang={result.restaurant_language} onClose={() => setShowing(null)} />}
      <div className="flex items-center justify-between">
        <Link href="/" className="font-bold text-orange-600">🍜 MenuMate</Link>
        <Link href="/scan" className="text-sm font-semibold text-orange-700">+ New menu</Link>
      </div>
      <h1 className="text-3xl font-bold">Your top 3</h1>
      <div className="flex flex-col gap-4">
        {result.top_picks.map((p, i) => {
          const d = result.dishes[p.index];
          if (!d) return null;
          return (
            <div key={i} className="rounded-3xl bg-white p-5 shadow-md ring-1 ring-orange-100">
              <div className="flex items-start justify-between gap-3">
                <div>
                  <div className="text-sm text-stone-500">{medals[i]} Pick {i + 1}</div>
                  <h2 className="text-2xl font-bold">{d.english_name}</h2>
                  <div className="text-lg text-stone-600">{d.original_name}</div>
                </div>
                {d.price && <div className="shrink-0 rounded-full bg-orange-100 px-3 py-1 text-sm font-semibold text-orange-800">{d.price}</div>}
              </div>
              <p className="mt-2 text-stone-700">{d.description}</p>
              <p className="mt-3 rounded-xl bg-orange-50 p-3 text-sm text-orange-900">💡 {p.reason}</p>
              <div className="mt-3 flex items-center justify-between gap-3">
                <Peppers n={d.spice} />
              </div>
              <div className="mt-3"><OrderButton dish={d} scanId={id} big /></div>
              <button type="button" onClick={() => setShowing(d)} className="mt-2 w-full rounded-xl border-2 border-stone-200 py-2.5 text-sm font-semibold text-stone-700">🙋 Show to server: <span className="text-stone-900">{d.original_name}</span></button>
            </div>
          );
        })}
      </div>
      <h2 className="mt-4 text-xl font-bold">Full menu ({result.dishes.length} dishes)</h2>
      {allergies.length > 0 && <p className="-mt-4 text-sm text-stone-500">Dishes that may contain your allergens ({allergies.join(", ").toLowerCase()}) are flagged ⚠️. Always double-check with staff.</p>}
      <ul className="flex flex-col divide-y divide-orange-100 rounded-3xl bg-white px-4">
        {result.dishes.map((d, i) => (
          <li key={i} className="flex items-start justify-between gap-3 py-3">
            <div className="min-w-0">
              <div className="font-semibold">{d.english_name} <span className="font-normal text-stone-500">· {d.original_name}</span></div>
              <div className="text-sm text-stone-600">{d.description}</div>
              <div className="mt-1 flex flex-wrap items-center gap-3 text-sm"><Peppers n={d.spice} /><AllergyWarning dish={d} allergies={allergies} />{d.price && <span className="text-stone-500">{d.price}</span>}</div>
            </div>
            <OrderButton dish={d} scanId={id} />
          </li>
        ))}
      </ul>
    </div>
  );
}
