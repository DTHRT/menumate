create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  spice int not null default 1 check (spice between 0 and 3),
  allergies text[] not null default '{}',
  diet text not null default 'none',
  favorites text[] not null default '{}',
  dislikes text[] not null default '{}',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table if not exists public.scans (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  image_path text not null,
  result jsonb,
  created_at timestamptz not null default now()
);
create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  scan_id uuid references public.scans(id) on delete set null,
  dish_name text not null,
  english_name text,
  created_at timestamptz not null default now()
);
create index if not exists orders_user_created on public.orders(user_id, created_at desc);
create index if not exists scans_user_created on public.scans(user_id, created_at desc);
alter table public.profiles enable row level security;
alter table public.scans enable row level security;
alter table public.orders enable row level security;
create policy "own profile" on public.profiles for all to authenticated using (id = auth.uid()) with check (id = auth.uid());
create policy "own scans" on public.scans for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "own orders" on public.orders for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values ('menus','menus',false, 10485760, array['image/jpeg','image/png','image/webp','image/heic','image/heif']) on conflict (id) do nothing;
create policy "menus own upload" on storage.objects for insert to authenticated with check (bucket_id = 'menus' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "menus own read" on storage.objects for select to authenticated using (bucket_id = 'menus' and (storage.foldername(name))[1] = auth.uid()::text);
