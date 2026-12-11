# 🍜 MenuMate

**Snap any menu. Get 3 dishes you'll love.**

Live: https://menumate-gamma.vercel.app

Traveling in Korea (or anywhere) and can't read the menu? Take a photo. MenuMate reads every dish in any language, translates it, and picks the 3 that fit *you* — your spice tolerance, allergies, diet, favorite foods, dislikes and what you ordered before. The more you tap "I ordered this", the better the picks get.

Built solo at **Supabase Builder Day Seoul** (2026-12-10).

## How it works

1. **Instant start** — Supabase Auth anonymous sign-in, no signup.
2. **5 tap onboarding** — spice 0-3, allergies, diet, favorite food types, dislikes → `profiles` table.
3. **Snap a menu** — photo is resized in the browser and uploaded to the private Supabase Storage bucket `menus` (`<user_id>/...`).
4. **Edge Function `recommend`** — downloads the image, loads the profile and last 10 orders, asks OpenAI `gpt-4o` (vision, JSON mode) for every dish (original name, English name, one-line description, spice 0-3, price) plus 3 personal picks with reasons, and stores the result in `scans`.
5. **Results** — top 3 as big cards (with the original name to show the server) and the full translated menu. "I ordered this" saves to `orders`, which feeds the next recommendation.
6. **Food diary** — past scans and orders.

## Supabase features used

| Feature | Use |
| --- | --- |
| Auth | Anonymous sign-in |
| Postgres + RLS | `profiles`, `scans`, `orders`, every table RLS-locked to `auth.uid()` |
| Storage | `menus` bucket, per-user folder policies |
| Edge Functions | `recommend` (Deno) calling GPT-4o, `OPENAI_API_KEY` as a function secret |

Schema: [`supabase/migrations`](supabase/migrations) · Function: [`supabase/functions/recommend`](supabase/functions/recommend/index.ts)

## Stack

Next.js 15 (App Router) · Tailwind CSS 4 · Supabase · OpenAI GPT-4o · Vercel

## Run locally

```bash
cp .env.example .env.local   # fill in your Supabase URL + anon key
npm install && npm run dev
supabase functions deploy recommend && supabase secrets set OPENAI_API_KEY=...
```

## iOS app (SwiftUI)

Native SwiftUI iOS client in [`ios/`](ios/) reusing the same Supabase backend (Auth, `profiles` / `scans` / `orders` with RLS, `menus` Storage bucket, and `chat` + `recommend` Edge Functions).

```bash
open ios/MenuMate.xcodeproj   # select an iOS 17+ Simulator or device and Run (⌘R)
```

To regenerate the Xcode project after editing `ios/project.yml`:

```bash
cd ios && xcodegen generate
```
