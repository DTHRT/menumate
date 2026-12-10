"use client";
import { Suspense, useEffect, useRef, useState } from "react";
import Link from "next/link";
import { useRouter, useSearchParams } from "next/navigation";
import { ensureUser, getProfile, supabase } from "@/lib/supabase";
import { Spinner } from "@/lib/ui";

const MESSAGES = ["Reading the menu…", "Translating every dish…", "Checking your allergies…", "Matching your taste…", "Picking your top 3…"];

async function shrink(file: Blob): Promise<Blob> {
  try {
    const bmp = await createImageBitmap(file);
    const max = 1600;
    const scale = Math.min(1, max / Math.max(bmp.width, bmp.height));
    const canvas = document.createElement("canvas");
    canvas.width = Math.round(bmp.width * scale);
    canvas.height = Math.round(bmp.height * scale);
    canvas.getContext("2d")!.drawImage(bmp, 0, 0, canvas.width, canvas.height);
    return await new Promise((res) => canvas.toBlob((b) => res(b || file), "image/jpeg", 0.85));
  } catch {
    return file;
  }
}

function Scan() {
  const router = useRouter();
  const sample = useSearchParams().get("sample") === "1";
  const input = useRef<HTMLInputElement>(null);
  const [ready, setReady] = useState(false);
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState(0);
  const [error, setError] = useState("");
  const [preview, setPreview] = useState("");
  const [taste, setTaste] = useState("");
  const started = useRef(false);

  useEffect(() => {
    ensureUser().then(async (u) => {
      const p = await getProfile(u.id);
      if (!p) return router.replace(`/onboarding?next=${encodeURIComponent(sample ? "/scan?sample=1" : "/scan")}`);
      setReady(true);
      const spice = ["no spice", "mild", "medium spice", "extra hot"][p.spice] ?? "mild";
      setTaste([spice, p.diet !== "none" ? p.diet.toLowerCase() : "", p.allergies.length ? `no ${p.allergies.join("/").toLowerCase()}` : "", ...p.favorites.slice(0, 2).map((f) => f.toLowerCase())].filter(Boolean).join(" · "));
      if (sample && !started.current) {
        started.current = true;
        const blob = await (await fetch("/sample-menu.jpg")).blob();
        run(blob);
      }
    }).catch((e) => setError(e.message));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  useEffect(() => {
    if (!busy) return;
    const t = setInterval(() => setMsg((m) => (m + 1) % MESSAGES.length), 2200);
    return () => clearInterval(t);
  }, [busy]);

  async function run(file: Blob) {
    setBusy(true);
    setError("");
    setPreview(URL.createObjectURL(file));
    try {
      const u = await ensureUser();
      const img = await shrink(file);
      const path = `${u.id}/${Date.now()}.jpg`;
      const up = await supabase.storage.from("menus").upload(path, img, { contentType: "image/jpeg" });
      if (up.error) throw up.error;
      const { data, error } = await supabase.functions.invoke("recommend", { body: { path } });
      if (error) {
        let detail = error.message;
        try { detail = (await (error as { context: Response }).context.json()).error || detail; } catch {}
        throw new Error(detail);
      }
      router.push(`/results/${data.scan_id}`);
    } catch (e) {
      setError((e as Error).message || "Something went wrong");
      setBusy(false);
    }
  }

  if (busy) return (
    <div className="flex flex-1 flex-col items-center justify-center gap-2">
      {preview && (
        // eslint-disable-next-line @next/next/no-img-element
        <img src={preview} alt="Your menu" className="max-h-72 rounded-2xl object-contain opacity-80 shadow-lg animate-pulse" />
      )}
      <Spinner label={MESSAGES[msg]} />
      <p className="text-xs text-stone-400">This takes about 10–20 seconds</p>
    </div>
  );

  return (
    <div className="flex flex-1 flex-col gap-6 py-8">
      <div className="flex items-center justify-between">
        <Link href="/" className="font-bold text-orange-600">🍜 MenuMate</Link>
        <div className="flex gap-3 text-sm text-stone-500">
          <Link href="/history">History</Link>
          <Link href="/onboarding?next=/scan">My taste</Link>
        </div>
      </div>
      <h1 className="text-3xl font-bold">Show me the menu</h1>
      <p className="text-stone-600">Take a clear photo of the menu (any language). One page at a time works best.</p>
      {taste && (
        <Link href="/onboarding?next=/scan" className="-mt-2 rounded-xl bg-white px-3 py-2 text-sm text-stone-600 ring-1 ring-orange-100">
          Your taste: <span className="font-medium text-stone-800">{taste}</span> <span className="text-orange-600">· edit</span>
        </Link>
      )}
      {!ready && !error && <Spinner />}
      {ready && (
        <>
          <input ref={input} type="file" accept="image/*" capture="environment" className="hidden"
            onChange={(e) => e.target.files?.[0] && run(e.target.files[0])} />
          <button type="button" onClick={() => input.current?.click()}
            className="flex aspect-[4/3] flex-col items-center justify-center gap-2 rounded-3xl border-4 border-dashed border-orange-300 bg-white text-orange-700">
            <span className="text-6xl">📸</span>
            <span className="text-lg font-semibold">Take or upload a photo</span>
          </button>
          <button type="button" onClick={async () => run(await (await fetch("/sample-menu.jpg")).blob())}
            className="rounded-2xl border-2 border-orange-600 bg-white px-6 py-3 font-semibold text-orange-700">🇰🇷 Use the sample Korean menu</button>
        </>
      )}
      {error && <p className="rounded-xl bg-red-50 p-3 text-sm text-red-700">{error}</p>}
    </div>
  );
}

export default function Page() {
  return <Suspense fallback={<Spinner />}><Scan /></Suspense>;
}
