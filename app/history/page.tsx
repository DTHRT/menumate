"use client";
import { useEffect, useState } from "react";
import Link from "next/link";
import { ensureUser, supabase, type ScanResult } from "@/lib/supabase";
import { Spinner } from "@/lib/ui";

type Scan = { id: string; created_at: string; result: ScanResult | null };
type Order = { id: string; dish_name: string; english_name: string | null; created_at: string };

export default function History() {
  const [scans, setScans] = useState<Scan[] | null>(null);
  const [orders, setOrders] = useState<Order[]>([]);

  useEffect(() => {
    ensureUser().then(async () => {
      const [s, o] = await Promise.all([
        supabase.from("scans").select("id, created_at, result").order("created_at", { ascending: false }).limit(20),
        supabase.from("orders").select("id, dish_name, english_name, created_at").order("created_at", { ascending: false }).limit(30),
      ]);
      setScans((s.data as Scan[]) || []);
      setOrders((o.data as Order[]) || []);
    });
  }, []);

  if (!scans) return <Spinner label="Loading your food diary…" />;
  return (
    <div className="flex flex-col gap-6 py-8">
      <div className="flex items-center justify-between">
        <Link href="/" className="font-bold text-orange-600">🍜 MenuMate</Link>
        <Link href="/scan" className="text-sm font-semibold text-orange-700">+ New menu</Link>
      </div>
      <h1 className="text-3xl font-bold">Your food diary</h1>
      <section>
        <h2 className="mb-2 text-lg font-bold">🍽️ Dishes you ordered</h2>
        {orders.length === 0 ? (
          <p className="text-sm text-stone-500">Nothing yet. Tap “I ordered this” on a dish and MenuMate will learn your taste.</p>
        ) : (
          <div className="flex flex-wrap gap-2">
            {orders.map((o) => (
              <span key={o.id} className="rounded-full bg-white px-3 py-1.5 text-sm ring-1 ring-orange-100">
                {o.english_name || o.dish_name} <span className="text-stone-400">{o.dish_name}</span>
              </span>
            ))}
          </div>
        )}
      </section>
      <section>
        <h2 className="mb-2 text-lg font-bold">📸 Menus you scanned</h2>
        {scans.length === 0 ? (
          <p className="text-sm text-stone-500">No menus yet.</p>
        ) : (
          <ul className="flex flex-col gap-2">
            {scans.map((s) => {
              const picks = (s.result?.top_picks || []).map((p) => s.result?.dishes[p.index]?.english_name).filter(Boolean);
              return (
                <li key={s.id}>
                  <Link href={`/results/${s.id}`} className="block rounded-2xl bg-white p-4 ring-1 ring-orange-100">
                    <div className="text-xs text-stone-500">
                      {new Date(s.created_at).toLocaleString()} · {s.result?.dishes.length ?? 0} dishes{s.result?.restaurant_language ? ` · ${s.result.restaurant_language}` : ""}
                    </div>
                    <div className="font-semibold">{picks.join(" · ") || "View menu"}</div>
                  </Link>
                </li>
              );
            })}
          </ul>
        )}
      </section>
    </div>
  );
}
