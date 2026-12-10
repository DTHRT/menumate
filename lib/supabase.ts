"use client";
import { createClient } from "@supabase/supabase-js";

export const supabase = createClient(
  process.env.NEXT_PUBLIC_SUPABASE_URL!,
  process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY!
);

export async function ensureUser() {
  const { data } = await supabase.auth.getSession();
  if (data.session?.user) return data.session.user;
  const { data: anon, error } = await supabase.auth.signInAnonymously();
  if (anon.user) return anon.user;
  window.location.replace(`/login?next=${encodeURIComponent(location.pathname + location.search)}`);
  throw error ?? new Error("Sign-in failed");
}

export async function signOut() {
  localStorage.removeItem("menumate-chat-v1");
  await supabase.auth.signOut();
  window.location.href = "/";
}

export type Profile = {
  id: string;
  spice: number;
  allergies: string[];
  diet: string;
  favorites: string[];
  dislikes: string[];
  notes?: string;
};

export type Dish = {
  original_name: string;
  english_name: string;
  description: string;
  spice: number;
  price: string;
  allergens?: string[];
  kcal?: number;
};

export type Pick = {
  index: number;
  reason: string;
  ingredients?: string[];
  story?: string;
  people_say?: string;
  image?: string;
};

export type ScanResult = {
  restaurant_language?: string;
  currency?: string;
  dishes: Dish[];
  country?: string;
  top_picks: Pick[];
};

export async function getProfile(userId: string) {
  const { data } = await supabase.from("profiles").select("*").eq("id", userId).maybeSingle();
  return data as Profile | null;
}
