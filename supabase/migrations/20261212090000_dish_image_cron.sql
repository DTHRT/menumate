-- 100% server-side background worker via Supabase pg_cron + pg_net:
-- Every minute, if any rows in public.dish_images are still 'pending'
-- (e.g. from large 20+ dish menus that exceeded EdgeRuntime.waitUntil),
-- Postgres automatically invokes the `recommend` Edge Function to drain them.

create extension if not exists pg_cron with schema extensions;
create extension if not exists pg_net with schema extensions;

create or replace function public.drain_pending_dish_images()
returns void
language plpgsql
security definer
as $$
begin
  if not exists (
    select 1 from public.dish_images where status = 'pending' limit 1
  ) then
    return;
  end if;

  perform net.http_post(
    url := 'https://hzkvrnatlmacwyzegecv.supabase.co/functions/v1/recommend',
    headers := '{"Content-Type":"application/json"}'::jsonb,
    body := '{"action":"backfill_images","limit":6}'::jsonb
  );
end;
$$;

do $$
begin
  perform cron.unschedule('drain-pending-dish-images');
exception when others then
  null;
end $$;

select cron.schedule(
  'drain-pending-dish-images',
  '* * * * *',
  $$select public.drain_pending_dish_images();$$
);
