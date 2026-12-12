-- Canonical dish illustration sharing across variants of the same dish
-- (e.g. "Kim's Kimchi Stew", "Korean-style Kimchi Jjigae 500g", "Marinated Pork Ribs 1kg" / "700g").
-- Only illustrations in public.dish_images are shared; dish names, allergens, prices, and orders remain untouched.

create or replace function public.canonical_dish_slug(raw text)
returns text
language plpgsql
immutable
as $$
declare
  cleaned text;
  tok text;
  mapped text;
  out_tokens text[] := '{}';
  joined text;
  qualifiers text[] := array[
    'house','housemade','homemade','handmade','chef','chefs','signature',
    'special','specialty','original','traditional','authentic','classic',
    'famous','premium','select','selected','aged','fresh','extra','addon',
    'refill','bonus','set','combo','serving','servings','portion','portions',
    'plate','bowl','cup','glass','bottle','draft','can','piece','pieces',
    'pcs','pc','single','double','triple','half','full','large','medium',
    'small','regular','mini','jumbo','king','xl','xxl','style','recipe',
    'by','the','of','with','in','a','an','and','or','for','our','my',
    'korean','hanwoo','domestic','us','usa','prime','grade','percent',
    'abv','proof','vol','seasoned','marinated','la'
  ];
begin
  if raw is null or trim(raw) = '' then
    return '';
  end if;

  cleaned := lower(coalesce(raw, ''));
  cleaned := regexp_replace(cleaned, '\s*\([^)]*\)', ' ', 'g');
  cleaned := regexp_replace(cleaned, '\m[a-z]+(''s|’s)\M', ' ', 'g');
  cleaned := regexp_replace(cleaned, '\m\d+(?:\.\d+)?\s*(?:kg|g|mg|ml|l|oz|lb|lbs|cm|pcs|pc|ea|%)\M', ' ', 'gi');
  cleaned := regexp_replace(cleaned, '\m\d+\s*[-~]\s*\d+\M', ' ', 'g');
  cleaned := regexp_replace(cleaned, '\m\d+\M', ' ', 'g');

  for tok in
    select t from regexp_split_to_table(cleaned, '[^a-z0-9]+') as t
    where t <> ''
  loop
    mapped := case tok
      when 'jjigae' then 'stew'
      when 'chigae' then 'stew'
      when 'jigae' then 'stew'
      when 'ramyeon' then 'ramen'
      when 'ramyun' then 'ramen'
      when 'topokki' then 'tteokbokki'
      when 'dukbokki' then 'tteokbokki'
      when 'samgyupsal' then 'samgyeopsal'
      when 'kalbi' then 'galbi'
      when 'naengmyun' then 'naengmyeon'
      when 'donkatsu' then 'tonkatsu'
      when 'gyoza' then 'dumpling'
      when 'mandu' then 'dumpling'
      when 'dumplings' then 'dumpling'
      when 'noodle' then 'noodles'
      when 'rib' then 'ribs'
      when 'wing' then 'wings'
      else tok
    end;

    if mapped = any(qualifiers) then
      continue;
    end if;

    if array_length(out_tokens, 1) is null or out_tokens[array_length(out_tokens, 1)] <> mapped then
      out_tokens := array_append(out_tokens, mapped);
    end if;
  end loop;

  joined := array_to_string(out_tokens, '-');
  if joined = '' then
    return public.dish_slug(raw);
  end if;

  if joined ~ '^(?:kimchi)-(?:stew|soup)$' then return 'kimchi-stew'; end if;
  if joined ~ '^(?:doenjang|soybean-paste|fermented-soybean)-(?:stew|soup)$' then return 'doenjang-stew'; end if;
  if joined ~ '^(?:sundubu|soondubu|soft-tofu)-(?:stew|soup)$' then return 'sundubu-stew'; end if;
  if joined ~ '^(?:budae|army-base|army)-(?:stew|soup)$' then return 'budae-stew'; end if;
  if joined ~ '^(?:grilled-)?pork-belly$' then return 'samgyeopsal'; end if;
  if joined ~ '^(?:dwaeji|pork)-(?:galbi|ribs)$' then return 'pork-galbi'; end if;
  if joined ~ '^(?:so|beef)-(?:short-)?(?:galbi|ribs)$' then return 'beef-galbi'; end if;
  if joined ~ '^cold-(?:buckwheat-)?noodles$' then return 'naengmyeon'; end if;
  if joined ~ '^spicy-cold-(?:buckwheat-)?noodles$' then return 'bibim-naengmyeon'; end if;
  if joined ~ '^(?:steamed|white|plain)-rice$' then return 'steamed-rice'; end if;
  if joined ~ '^(?:scorched|crispy)-rice$' then return 'nurungji'; end if;

  return joined;
end;
$$;

create or replace function public.track_scanned_dishes()
returns trigger
language plpgsql
security definer
as $$
declare
  d jsonb;
  eng text;
  orig text;
  clean_orig text;
  descr text;
  raw_sl text;
  sl text;
  existing_slug text;
  terms text[];
begin
  if new.result is null or jsonb_typeof(new.result->'dishes') <> 'array' then
    return new;
  end if;

  for d in select * from jsonb_array_elements(new.result->'dishes')
  loop
    eng := trim(coalesce(d->>'english_name', ''));
    orig := trim(coalesce(d->>'original_name', ''));
    descr := trim(coalesce(d->>'description', ''));
    raw_sl := public.dish_slug(case when eng <> '' then eng else orig end);
    sl := public.canonical_dish_slug(case when eng <> '' then eng else orig end);
    if sl = '' then
      sl := raw_sl;
    end if;
    if sl = '' then
      continue;
    end if;

    clean_orig := trim(regexp_replace(
      regexp_replace(
        regexp_replace(lower(orig), '\s*\([^)]*\)', ' ', 'g'),
        '\d+(?:\.\d+)?\s*(?:kg|g|ml|l|인분|잔|병|도|%)', ' ', 'gi'
      ),
      '\s+', ' ', 'g'
    ));

    terms := array(
      select distinct v from unnest(array[
        lower(regexp_replace(eng, '\s*\([^)]*\)', '', 'g')),
        lower(regexp_replace(orig, '\s*\([^)]*\)', '', 'g')),
        clean_orig,
        raw_sl,
        sl
      ]) as v
      where v is not null and trim(v) <> ''
    );

    -- Reuse any existing dish_images entry matching canonical slug, raw slug, original_name, or aliases
    select slug into existing_slug
    from public.dish_images
    where slug in (sl, raw_sl)
       or (orig <> '' and lower(original_name) = lower(orig))
       or (clean_orig <> '' and lower(original_name) = clean_orig)
       or (aliases && terms)
    order by (status = 'ready') desc, last_seen_at desc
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
