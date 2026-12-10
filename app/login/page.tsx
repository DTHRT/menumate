"use client";
import { Suspense, useEffect, useState } from "react";
import Link from "next/link";
import { useRouter, useSearchParams } from "next/navigation";
import { supabase } from "@/lib/supabase";
import { Mandu } from "@/lib/mascot";

function Login() {
  const router = useRouter();
  const next = useSearchParams().get("next") || "/chat";
  const [mode, setMode] = useState<"signup" | "signin">("signup");
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");

  useEffect(() => {
    supabase.auth.getSession().then(({ data }) => { if (data.session && !data.session.user.is_anonymous) router.replace(next); });
  }, [next, router]);

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError("");
    const { data: s } = await supabase.auth.getSession();
    const { error } = mode === "signup"
      ? s.session?.user.is_anonymous
        ? await supabase.auth.updateUser({ email, password })
        : await supabase.auth.signUp({ email, password })
      : await supabase.auth.signInWithPassword({ email, password });
    if (error) { setError(error.message); setBusy(false); return; }
    router.replace(next);
  }

  async function guest() {
    setBusy(true);
    const { error } = await supabase.auth.signInAnonymously();
    if (error) { setError(error.message); setBusy(false); return; }
    router.replace(next);
  }

  return (
    <div className="flex flex-1 flex-col justify-center gap-6 py-10">
      <Link href="/" className="flex flex-col items-center gap-2 text-center">
        <Mandu size={88} mood="happy" />
        <span className="text-2xl font-extrabold text-orange-600">MenuMate</span>
      </Link>
      <div className="rounded-3xl bg-white p-5 shadow-sm ring-1 ring-orange-100">
        <div className="mb-4 grid grid-cols-2 rounded-2xl bg-stone-100 p-1 text-sm font-semibold">
          {(["signup", "signin"] as const).map((m) => (
            <button key={m} type="button" onClick={() => { setMode(m); setError(""); }}
              className={`rounded-xl py-2 ${mode === m ? "bg-white shadow text-stone-900" : "text-stone-500"}`}>
              {m === "signup" ? "Create account" : "Log in"}
            </button>
          ))}
        </div>
        <form onSubmit={submit} className="flex flex-col gap-3">
          <input type="email" required autoComplete="email" placeholder="Email" value={email} onChange={(e) => setEmail(e.target.value)}
            className="rounded-xl border border-stone-200 px-4 py-3 outline-none focus:border-orange-500" />
          <input type="password" required minLength={6} autoComplete={mode === "signup" ? "new-password" : "current-password"} placeholder="Password (6+ characters)"
            value={password} onChange={(e) => setPassword(e.target.value)}
            className="rounded-xl border border-stone-200 px-4 py-3 outline-none focus:border-orange-500" />
          {error && <p className="text-sm text-red-600">{error}</p>}
          <button disabled={busy} className="rounded-xl bg-orange-600 py-3 font-semibold text-white disabled:opacity-60">
            {busy ? "…" : mode === "signup" ? "Create account" : "Log in"}
          </button>
        </form>
        <div className="my-4 flex items-center gap-3 text-xs text-stone-400"><div className="h-px flex-1 bg-stone-200" />or<div className="h-px flex-1 bg-stone-200" /></div>
        <button type="button" disabled={busy} onClick={guest}
          className="w-full rounded-xl border-2 border-orange-600 py-3 font-semibold text-orange-700 disabled:opacity-60">
          ⚡ Try as guest — no sign-up
        </button>
      </div>
      <p className="text-center text-xs text-stone-400">Secured by Supabase Auth · your taste profile is private (RLS)</p>
    </div>
  );
}

export default function LoginPage() {
  return <Suspense><Login /></Suspense>;
}
