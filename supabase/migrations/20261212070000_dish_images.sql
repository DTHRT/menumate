-- Unified studio plate-style dish image catalog + public Storage bucket.
insert into storage.buckets (id, name, public)
values ('dish-images', 'dish-images', true)
on conflict (id) do update set public = true;

do $$
begin
  if not exists (
    select 1 from pg_policies
    where schemaname = 'storage' and tablename = 'objects' and policyname = 'Public read dish-images'
  ) then
    create policy "Public read dish-images"
      on storage.objects for select
      using (bucket_id = 'dish-images');
  end if;
end $$;

create table if not exists public.dish_images (
  slug text primary key,
  english_name text not null,
  original_name text not null default '',
  aliases text[] not null default '{}',
  storage_path text not null,
  public_url text not null,
  style_version text not null default 'plate-v1',
  created_at timestamptz not null default now()
);

create index if not exists dish_images_aliases_gin on public.dish_images using gin (aliases);
create index if not exists dish_images_original_name_idx on public.dish_images (lower(original_name));

alter table public.dish_images enable row level security;

do $$
begin
  if not exists (
    select 1 from pg_policies
    where schemaname = 'public' and tablename = 'dish_images' and policyname = 'Public read dish_images'
  ) then
    create policy "Public read dish_images"
      on public.dish_images for select
      to anon, authenticated
      using (true);
  end if;
end $$;
