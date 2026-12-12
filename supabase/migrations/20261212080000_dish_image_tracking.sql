-- Track every dish appearing in scans (pending -> ready) so unseen dishes
-- automatically get unified studio plate photos generated and cached.
alter table public.dish_images
  add column if not exists status text not null default 'ready',
  add column if not exists description text not null default '',
  add column if not exists seen_count integer not null default 1,
  add column if not exists last_seen_at timestamptz not null default now(),
  add column if not exists updated_at timestamptz not null default now();

create index if not exists dish_images_status_last_seen_idx
  on public.dish_images (status, last_seen_at desc);

-- Normalize a dish name into a stable slug.
create or replace function public.dish_slug(raw text)
returns text
language sql
immutable
as $$
  select trim(both '-' from regexp_replace(
    lower(regexp_replace(coalesce(raw, ''), '\s*\([^)]*\)', '', 'g')),
    '[^a-z0-9]+', '-', 'g'
  ));
$$;

-- Automatically track every dish from every new scan in public.dish_images.
create or replace function public.track_scanned_dishes()
returns trigger
language plpgsql
security definer
as $$
declare
  d jsonb;
  eng text;
  orig text;
  descr text;
  sl text;
  existing_slug text;
  terms text[];
begin
  if new.result is null or jsonb_typeof(new.result->'dishes') <> 'array' then
    return new;
  end if;

  for d in select * from jsonb_array_elements(new.result->'dishes') loop
    eng := trim(coalesce(d->>'english_name', ''));
    orig := trim(coalesce(d->>'original_name', ''));
    descr := trim(coalesce(d->>'description', ''));
    sl := public.dish_slug(case when eng <> '' then eng else orig end);
    if sl = '' then
      continue;
    end if;

    terms := array(
      select distinct v from unnest(array[
        lower(regexp_replace(eng, '\s*\([^)]*\)', '', 'g')),
        lower(regexp_replace(orig, '\s*\([^)]*\)', '', 'g')),
        sl
      ]) as v
      where v is not null and trim(v) <> ''
    );

    -- Check if already tracked by slug, original_name, or aliases
    select slug into existing_slug
    from public.dish_images
    where slug = sl
       or (orig <> '' and lower(original_name) = lower(orig))
       or (aliases && terms)
    limit 1;

    if existing_slug is not null then
      update public.dish_images
      set seen_count = seen_count + 1,
          last_seen_at = now(),
          updated_at = now(),
          aliases = array(select distinct unnest(aliases || terms))
      where slug = existing_slug;
    else
      insert into public.dish_images (
        slug, english_name, original_name, description,
        aliases, storage_path, public_url, status, seen_count, last_seen_at, updated_at
      )
      values (
        sl,
        case when eng <> '' then eng else orig end,
        orig,
        descr,
        terms,
        '',
        '',
        'pending',
        1,
        now(),
        now()
      )
      on conflict (slug) do update set
        seen_count = public.dish_images.seen_count + 1,
        last_seen_at = now(),
        updated_at = now(),
        aliases = array(select distinct unnest(public.dish_images.aliases || excluded.aliases));
    end if;
  end loop;

  return new;
end;
$$;

drop trigger if exists trg_scans_track_dishes on public.scans;
create trigger trg_scans_track_dishes
  after insert on public.scans
  for each row
  execute function public.track_scanned_dishes();
