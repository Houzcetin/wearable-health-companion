-- Habits on Play. Each user picks up to five from a fixed catalogue. Bracelet habits
-- (sleep, bedtime, wake time, steps, active zone minutes, workouts) are judged in the
-- app from daily_metrics, so only the one-tap habits store a row per day, in
-- habit_checks.
create table public.habits (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  key text not null check (key in (
    'sleep_7h', 'bed_by_2330', 'steady_wake', 'steps_7000', 'active_zone_20', 'workout',
    'daylight', 'screens_off', 'no_late_caffeine', 'stretch', 'breathe', 'water'
  )),
  -- How many days a week keep the chain going.
  days_per_week smallint not null default 7 check (days_per_week between 1 and 7),
  -- "After I <cue>, I'll <action>."
  cue text check (char_length(cue) between 1 and 60),
  action text check (char_length(action) between 1 and 60),
  -- The user's local date when they added it; the chain starts here.
  started_on date not null default current_date,
  created_at timestamptz not null default now(),
  unique (user_id, key)
);

create table public.habit_checks (
  habit_id uuid not null references public.habits (id) on delete cascade,
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  date date not null,
  created_at timestamptz not null default now(),
  primary key (habit_id, date)
);
create index habit_checks_user_date on public.habit_checks (user_id, date);

-- Five habits at most. The start date is today in some time zone, so it can't be
-- backdated to make a longer chain.
create function public.check_habit_insert()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  perform pg_advisory_xact_lock(hashtext('habits:' || new.user_id::text));
  if (select count(*) from public.habits where user_id = new.user_id) >= 5 then
    raise exception 'habit_limit' using errcode = 'check_violation';
  end if;
  if new.started_on not between current_date - 1 and current_date + 1 then
    raise exception 'habit_start' using errcode = 'check_violation';
  end if;
  return new;
end $$;
create trigger habits_insert before insert on public.habits
  for each row execute function public.check_habit_insert();

-- A tap counts for one of the user's own one-tap habits, on a day from its start,
-- up to three days back (a local "today" may be a day either side of UTC's).
create function public.check_habit_check_insert()
returns trigger language plpgsql security definer set search_path = '' as $$
declare h record;
begin
  select user_id, key, started_on into h from public.habits where id = new.habit_id;
  if h is null or h.user_id <> new.user_id then
    raise exception 'habit_not_found' using errcode = 'foreign_key_violation';
  end if;
  if h.key in ('sleep_7h', 'bed_by_2330', 'steady_wake', 'steps_7000', 'active_zone_20', 'workout') then
    raise exception 'habit_from_bracelet' using errcode = 'check_violation';
  end if;
  if new.date < greatest(h.started_on, current_date - 3) or new.date > current_date + 1 then
    raise exception 'habit_check_date' using errcode = 'check_violation';
  end if;
  return new;
end $$;
create trigger habit_checks_insert before insert on public.habit_checks
  for each row execute function public.check_habit_check_insert();

revoke execute on function public.check_habit_insert() from public, anon, authenticated;
revoke execute on function public.check_habit_check_insert() from public, anon, authenticated;

alter table public.habits enable row level security;
create policy own_select on public.habits for select to authenticated
  using (user_id = (select auth.uid()));
create policy own_insert on public.habits for insert to authenticated
  with check (user_id = (select auth.uid()));
create policy own_update on public.habits for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy own_delete on public.habits for delete to authenticated
  using (user_id = (select auth.uid()));

alter table public.habit_checks enable row level security;
create policy own_select on public.habit_checks for select to authenticated
  using (user_id = (select auth.uid()));
create policy own_insert on public.habit_checks for insert to authenticated
  with check (user_id = (select auth.uid()));
create policy own_delete on public.habit_checks for delete to authenticated
  using (user_id = (select auth.uid()));

revoke all on public.habits, public.habit_checks from public, anon, authenticated;
grant select, insert, delete on public.habits, public.habit_checks to authenticated;
-- Only the plan can change after adding: not which habit it is or when it started.
grant update (days_per_week, cue, action) on public.habits to authenticated;
grant all on public.habits, public.habit_checks to service_role;
