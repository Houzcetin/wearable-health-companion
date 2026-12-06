-- Fitbit's cardio fitness score (VO2 max, ml/kg/min) from Google Health's daily-vo2-max.
-- Google computes the value; we store it like the other daily aggregates.
alter table public.daily_metrics
  add column vo2_max numeric(4,1) check (vo2_max > 0 and vo2_max <= 100),
  add column cardio_fitness_level text check (char_length(cardio_fitness_level) <= 40);

-- One list of the Google data types we sync, so a new type is added in one place.
create or replace function public.health_data_types()
returns text[] language sql immutable set search_path = '' as $$
  select array['sleep','steps','daily-resting-heart-rate','daily-heart-rate-variability',
               'active-zone-minutes','activity-level','total-calories',
               'daily-oxygen-saturation','exercise','daily-vo2-max']
$$;
revoke execute on function public.health_data_types() from public, anon, authenticated;

create or replace function public.enqueue_recent_sync(p_days int default 2)
returns int language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  insert into public.sync_queue (user_id, data_type, date)
  select c.user_id, t.data_type, d::date
    from public.health_connections c
    left join public.profiles p on p.user_id = c.user_id
    cross join unnest(public.health_data_types()) as t(data_type)
    cross join lateral generate_series(
      (now() at time zone coalesce((select name from pg_timezone_names where name = p.timezone), 'UTC'))::date
        - least(greatest(coalesce(p_days, 2), 0), 7),
      (now() at time zone coalesce((select name from pg_timezone_names where name = p.timezone), 'UTC'))::date,
      interval '1 day') as d
   where c.status = 'active'
  on conflict do nothing;
  get diagnostics n = row_count;
  return n;
end $$;

create or replace function public.enqueue_backfill(p_user_id uuid, p_days int default 35)
returns int language plpgsql security definer set search_path = '' as $$
declare
  tz    text;
  today date;
  n     int;
begin
  select coalesce((select name from pg_timezone_names where name = p.timezone), 'UTC') into tz
    from public.profiles p where p.user_id = p_user_id;
  today := (now() at time zone coalesce(tz, 'UTC'))::date;

  insert into public.sync_queue (user_id, data_type, date)
  select p_user_id, t.data_type, d::date
    from unnest(public.health_data_types()) as t(data_type),
         generate_series(today - least(greatest(p_days, 0), 90), today, interval '1 day') as d
  on conflict do nothing;
  get diagnostics n = row_count;
  return n;
end $$;

create or replace function public.request_sync(days_back int default 1)
returns int language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := auth.uid();
  tz  text;
  n   int;
begin
  if uid is null then raise exception 'not authenticated'; end if;
  if not exists (select 1 from public.health_connections
                  where user_id = uid and status = 'active') then
    raise exception 'google health not connected';
  end if;
  select coalesce((select name from pg_timezone_names where name = p.timezone), 'UTC') into tz
    from public.profiles p where p.user_id = uid;
  insert into public.sync_queue (user_id, data_type, date)
  select uid, t.data_type, d::date
    from unnest(public.health_data_types()) as t(data_type),
         generate_series((now() at time zone coalesce(tz,'UTC'))::date - least(greatest(days_back,0),7),
                         (now() at time zone coalesce(tz,'UTC'))::date, interval '1 day') as d
  on conflict do nothing;
  get diagnostics n = row_count;
  return n;
end $$;

create or replace function public.enqueue_webhook_job(
  p_health_user_id text, p_data_type text, p_dates date[]
) returns int language plpgsql security definer set search_path = '' as $$
declare
  uid uuid;
  n int;
begin
  if p_data_type is null or p_data_type <> all(public.health_data_types()) then return 0; end if;
  select user_id into uid from public.health_connections
   where health_user_id = p_health_user_id and status = 'active';
  if uid is null then return 0; end if;

  insert into public.sync_queue (user_id, data_type, date)
  select uid, p_data_type, dates.d
    from (select distinct d from unnest(p_dates) as d
           where d is not null order by d limit 14) as dates
  on conflict do nothing;
  get diagnostics n = row_count;
  return n;
end $$;
