"use client";
import { use, useEffect, useState } from "react";
import Link from "next/link";
import { ensureUser, getProfile, supabase, type Dish, type Pick, type ScanResult } from "@/lib/supabase";
import { Peppers, Spinner } from "@/lib/ui";
import { Mandu } from "@/lib/mascot";
import { ShowServer } from "@/lib/serve";
import { wikiImage } from "@/lib/wiki";

function DishImage({ dish, src, className }: { dish: Dish; src?: string; className: string }) {
  const [img, setImg] = useState<string | null | undefined>(src);
  useEffect(() => { if (!src) wikiImage(dish.english_name, dish.original_name).then(setImg); }, [dish.english_name, src]);
  return img
    // eslint-disable-next-line @next/next/no-img-element
    ? <img src={img} alt={dish.english_name} loading="lazy" className={`${className} object-cover`} />
    : <div className={`${className} flex items-center justify-center bg-gradient-to-br from-orange-100 to-orange-200 text-3xl`}>🍽️</div>;
}

function AllergyWarning({ dish, allergies }: { dish: Dish; allergies: string[] }) {
  const hit = (dish.allergens || []).filter((a) => allergies.includes(a));
  if (!hit.length) return null;
  return <span className="rounded-full bg-red-100 px-2 py-0.5 text-xs font-semibold text-red-700">⚠️ {hit.join(", ").toLowerCase()}</span>;
}

function OrderButton({ dish, scanId, big }: { dish: Dish; scanId: string; big?: boolean }) {
  const [state, setState] = useState<"idle" | "saving" | "done">("idle");
  async function order() {
    setState("saving");
    const { error } = await supabase.from("orders").insert({ scan_id: scanId, dish_name: dish.original_name, english_name: dish.english_name });
    setState(error ? "idle" : "done");
  }
  return (
    <button type="button" disabled={state !== "idle"} onClick={order}
      className={`${big ? "flex-1 py-2.5 text-sm" : "px-3 py-1.5 text-xs"} whitespace-nowrap rounded-xl font-semibold ${state === "done" ? "bg-green-600 text-white" : big ? "bg-orange-600 text-white" : "border border-orange-300 text-orange-700 hover:bg-orange-50"}`}>
      {state === "done" ? "✓ Saved to diary" : state === "saving" ? "Saving…" : "I ordered this"}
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
      if (error || !data) setError(error?.message || "Menu not found");
      else setResult(data.result as ScanResult);
    }).catch((e) => setError(e.message));
  }, [id]);

  if (error) return <p className="py-10 text-red-600">{error}</p>;
  if (!result) return <Spinner label="Loading the menu…" />;
  const picks = result.top_picks as Pick[];
  const pickIdx = new Set(picks.map((p) => p.index));

  return (
    <div className="-mx-5 -mb-10 min-h-dvh bg-white lg:mx-0 lg:w-screen lg:self-center">
      {showing && <ShowServer dish={showing} lang={result.restaurant_language} allergies={allergies} onClose={() => setShowing(null)} />}
      <header className="sticky top-0 z-10 border-b border-stone-100 bg-white/90 backdrop-blur">
        <div className="mx-auto flex max-w-6xl items-center justify-between px-4 py-3">
          <Link href="/chat" className="rounded-lg px-2 py-1 text-sm font-semibold text-stone-700 hover:bg-stone-100">← Back to chat</Link>
          <Link href="/" className="flex items-center gap-1.5 font-bold text-orange-600"><Mandu size={28} />MenuMate</Link>
          <Link href="/history" className="rounded-lg px-2 py-1 text-sm text-stone-600 hover:bg-stone-100">📒 Diary</Link>
        </div>
      </header>

      <div className="mx-auto flex max-w-6xl flex-col gap-8 px-4 py-6">
        <section className="flex flex-col gap-4">
          <div className="flex items-center gap-2">
            <Mandu size={36} />
            <div>
              <h1 className="text-2xl font-bold">Mandu&apos;s top {picks.length} for you</h1>
              <p className="text-sm text-stone-500">{result.dishes.length} dishes read{result.restaurant_language ? ` · ${result.restaurant_language} menu` : ""}{result.currency ? ` · prices in ${result.currency}` : ""}</p>
            </div>
          </div>
          <div className="-mx-4 flex snap-x snap-mandatory gap-3 overflow-x-auto px-4 pb-2 md:mx-0 md:grid md:grid-cols-3 md:overflow-visible md:px-0">
            {picks.map((p, i) => {
              const d = result.dishes[p.index];
              if (!d) return null;
              return (
                <article key={i} className="flex w-[80%] shrink-0 snap-center flex-col overflow-hidden rounded-2xl bg-white shadow-md ring-1 ring-stone-200 md:w-auto">
                  <div className="relative">
                    <DishImage dish={d} src={p.image} className="h-44 w-full" />
                    <span className="absolute left-2 top-2 rounded-full bg-orange-600 px-2 py-0.5 text-xs font-bold text-white">#{i + 1} for you</span>
                  </div>
                  <div className="flex flex-1 flex-col gap-2 p-4">
                    <p className="text-sm font-semibold text-orange-700">✨ {p.reason}</p>
                    <div className="flex items-baseline justify-between gap-2">
                      <h2 className="text-lg font-bold">{d.english_name}</h2>
                      {d.price && <span className="shrink-0 text-sm text-stone-500">{d.price}</span>}
                    </div>
                    <p className="-mt-1 text-sm text-stone-500">{d.original_name} · <Peppers n={d.spice} />{d.kcal ? ` · ~${d.kcal} kcal` : ""}</p>
                    <p className="text-sm text-stone-700">{d.description}</p>
                    {!!p.ingredients?.length && (
                      <div className="flex flex-wrap gap-1">{p.ingredients.slice(0, 6).map((x) => <span key={x} className="rounded-full bg-stone-100 px-2 py-0.5 text-xs text-stone-600">{x}</span>)}</div>
                    )}
                    <div className="mt-auto flex gap-2 pt-2">
                      <OrderButton dish={d} scanId={id} big />
                      <button type="button" onClick={() => setShowing(d)} className="rounded-xl bg-stone-900 px-3 py-2.5 text-sm font-semibold text-white">🙋 Show server</button>
                    </div>
                  </div>
                </article>
              );
            })}
          </div>
        </section>

        <section className="flex flex-col gap-3">
          <h2 className="text-xl font-bold">Full menu <span className="font-normal text-stone-400">({result.dishes.length} dishes)</span></h2>
          {allergies.length > 0 && <p className="-mt-2 text-sm text-stone-500">Dishes that may contain your allergens ({allergies.join(", ").toLowerCase()}) are flagged ⚠️. Always double-check with staff.</p>}
          <ul className="grid gap-3 sm:grid-cols-2 lg:grid-cols-3">
            {result.dishes.map((d, i) => (
              <li key={i} className="flex gap-3 rounded-2xl bg-white p-3 shadow-sm ring-1 ring-stone-200">
                <DishImage dish={d} src={picks.find((p) => p.index === i)?.image} className="h-20 w-20 shrink-0 rounded-xl" />
                <div className="flex min-w-0 flex-1 flex-col gap-1">
                  <div className="flex items-baseline justify-between gap-2">
                    <p className="truncate font-semibold">{d.english_name}</p>
                    {d.price && <span className="shrink-0 text-sm text-stone-500">{d.price}</span>}
                  </div>
                  <p className="text-xs text-stone-500">{d.original_name}{pickIdx.has(i) && <span className="ml-1.5 rounded-full bg-orange-100 px-1.5 font-semibold text-orange-700">top pick</span>}</p>
                  <p className="line-clamp-2 text-sm text-stone-600">{d.description}</p>
                  <div className="mt-auto flex flex-wrap items-center justify-between gap-2 pt-1 text-sm">
                    <span className="flex items-center gap-2"><Peppers n={d.spice} /><AllergyWarning dish={d} allergies={allergies} /></span>
                    <span className="flex gap-1.5">
                      <button type="button" onClick={() => setShowing(d)} className="rounded-xl px-2 py-1.5 text-xs font-semibold text-stone-600 hover:bg-stone-100">🙋</button>
                      <OrderButton dish={d} scanId={id} />
                    </span>
                  </div>
                </div>
              </li>
            ))}
          </ul>
        </section>
      </div>
    </div>
  );
}
