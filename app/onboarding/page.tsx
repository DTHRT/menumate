"use client";
import { Suspense, useEffect, useState } from "react";
import { useRouter, useSearchParams } from "next/navigation";
import { ensureUser, getProfile, supabase } from "@/lib/supabase";
import { Spinner } from "@/lib/ui";

const ALLERGIES = ["Peanuts", "Tree nuts", "Shellfish", "Fish", "Dairy", "Eggs", "Gluten", "Soy", "Sesame"];
const DIETS = ["None", "Vegetarian", "Vegan", "Pescatarian", "Halal", "No pork", "No beef"];
const FAVORITES = ["Noodles", "Rice dishes", "Soups & stews", "Grilled meat", "Seafood", "Fried food", "Veggies", "Street food", "Sweet"];
const DISLIKES = ["Organ meat", "Raw fish", "Mushrooms", "Cilantro", "Seaweed", "Very sour", "Fermented", "Bitter greens", "Bones"];
const SPICE = [
  { v: 0, label: "No spice", icon: "🥛" },
  { v: 1, label: "Mild", icon: "🌶️" },
  { v: 2, label: "Medium", icon: "🌶️🌶️" },
  { v: 3, label: "Bring the fire", icon: "🌶️🌶️🌶️" },
];

function Chips({ options, value, onChange }: { options: string[]; value: string[]; onChange: (v: string[]) => void }) {
  return (
    <div className="flex flex-wrap gap-2">
      {options.map((o) => {
        const on = value.includes(o);
        return (
          <button
            key={o}
            type="button"
            onClick={() => onChange(on ? value.filter((x) => x !== o) : [...value, o])}
            className={`rounded-full border-2 px-4 py-2 text-sm font-medium ${on ? "border-orange-600 bg-orange-600 text-white" : "border-stone-200 bg-white"}`}
          >
            {o}
          </button>
        );
      })}
    </div>
  );
}

function Onboarding() {
  const router = useRouter();
  const next = useSearchParams().get("next") || "/scan";
  const [step, setStep] = useState(0);
  const [spice, setSpice] = useState(1);
  const [allergies, setAllergies] = useState<string[]>([]);
  const [diet, setDiet] = useState("None");
  const [favorites, setFavorites] = useState<string[]>([]);
  const [dislikes, setDislikes] = useState<string[]>([]);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState("");

  useEffect(() => {
    ensureUser().then(async (u) => {
      const p = await getProfile(u.id);
      if (p) {
        setSpice(p.spice);
        setAllergies(p.allergies);
        setDiet(p.diet === "none" ? "None" : p.diet);
        setFavorites(p.favorites);
        setDislikes(p.dislikes);
      }
    }).catch((e) => setError(e.message));
  }, []);

  async function save() {
    setSaving(true);
    try {
      const u = await ensureUser();
      const { error } = await supabase.from("profiles").upsert({
        id: u.id, spice, allergies, diet: diet === "None" ? "none" : diet, favorites, dislikes, updated_at: new Date().toISOString(),
      });
      if (error) throw error;
      router.replace(next);
    } catch (e) {
      setError((e as Error).message);
      setSaving(false);
    }
  }

  const steps = [
    { q: "How much spice can you handle?", body: (
      <div className="grid grid-cols-2 gap-3">
        {SPICE.map((s) => (
          <button key={s.v} type="button" onClick={() => { setSpice(s.v); setStep(1); }}
            className={`rounded-2xl border-2 p-4 text-left ${spice === s.v ? "border-orange-600 bg-orange-100" : "border-stone-200 bg-white"}`}>
            <div className="text-2xl">{s.icon}</div><div className="font-semibold">{s.label}</div>
          </button>
        ))}
      </div>) },
    { q: "Any allergies?", hint: "Tap all that apply, or skip.", body: <Chips options={ALLERGIES} value={allergies} onChange={setAllergies} /> },
    { q: "Do you follow a diet?", body: (
      <div className="flex flex-wrap gap-2">
        {DIETS.map((d) => (
          <button key={d} type="button" onClick={() => { setDiet(d); setStep(3); }}
            className={`rounded-full border-2 px-4 py-2 text-sm font-medium ${diet === d ? "border-orange-600 bg-orange-600 text-white" : "border-stone-200 bg-white"}`}>{d}</button>
        ))}
      </div>) },
    { q: "What do you love eating?", hint: "Pick a few favorites.", body: <Chips options={FAVORITES} value={favorites} onChange={setFavorites} /> },
    { q: "Anything you'd rather avoid?", hint: "We'll never pick these.", body: <Chips options={DISLIKES} value={dislikes} onChange={setDislikes} /> },
  ];
  const last = step === steps.length - 1;

  if (saving) return <Spinner label="Saving your taste profile…" />;
  return (
    <div className="flex flex-1 flex-col gap-6 py-8">
      <div className="flex gap-1.5">
        {steps.map((_, i) => <div key={i} className={`h-1.5 flex-1 rounded-full ${i <= step ? "bg-orange-600" : "bg-orange-200"}`} />)}
      </div>
      <p className="text-sm text-stone-500">Question {step + 1} of {steps.length}</p>
      <h1 className="text-2xl font-bold">{steps[step].q}</h1>
      {steps[step].hint && <p className="-mt-4 text-sm text-stone-500">{steps[step].hint}</p>}
      {steps[step].body}
      {error && <p className="text-sm text-red-600">{error}</p>}
      <div className="mt-auto flex gap-3">
        {step > 0 && <button type="button" onClick={() => setStep(step - 1)} className="rounded-2xl border-2 border-stone-200 bg-white px-5 py-4 font-semibold">Back</button>}
        <button type="button" onClick={() => (last ? save() : setStep(step + 1))}
          className="flex-1 rounded-2xl bg-orange-600 px-5 py-4 text-lg font-semibold text-white">{last ? "Done — let's eat" : "Next"}</button>
      </div>
    </div>
  );
}

export default function Page() {
  return <Suspense fallback={<Spinner />}><Onboarding /></Suspense>;
}
