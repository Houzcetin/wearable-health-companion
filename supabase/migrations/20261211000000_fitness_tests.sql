-- Fitness tests people do themselves (12-minute run, 2.4 km run, 1.6 km walk) and enter
-- in the app. The app works out VO2 max (ml/kg/min) from the result and stores it with
-- the inputs it used, so the number can be checked and recomputed later.
create table public.fitness_tests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  kind text not null check (kind in ('run_12min', 'run_2400m', 'walk_1600m')),
  tested_on date not null,
  -- 12-minute run: metres covered.
  distance_m int check (distance_m between 500 and 6000),
  -- 2.4 km run and 1.6 km walk: seconds taken.
  duration_s int check (duration_s between 240 and 3600),
  -- 1.6 km walk: heart rate at the finish, body weight and age on the day.
  heart_rate int check (heart_rate between 40 and 240),
  weight_kg numeric(4,1) check (weight_kg between 25 and 300),
  age smallint check (age between 10 and 110),
  -- Sets the level bands; the walk formula uses it too.
  sex text not null check (sex in ('female', 'male')),
  vo2_max numeric(4,1) not null check (vo2_max between 10 and 90),
  created_at timestamptz not null default now(),
  check (
    case kind
      when 'run_12min' then distance_m is not null and duration_s is null
                            and heart_rate is null and weight_kg is null
      when 'run_2400m' then duration_s is not null and distance_m is null
                            and heart_rate is null and weight_kg is null
      else duration_s is not null and heart_rate is not null and weight_kg is not null
           and age is not null and distance_m is null
    end
  )
);

create index fitness_tests_user_date on public.fitness_tests (user_id, tested_on desc);

alter table public.fitness_tests enable row level security;
create policy own_select on public.fitness_tests for select to authenticated
  using (user_id = (select auth.uid()));
create policy own_insert on public.fitness_tests for insert to authenticated
  with check (user_id = (select auth.uid()));
create policy own_delete on public.fitness_tests for delete to authenticated
  using (user_id = (select auth.uid()));

revoke all on public.fitness_tests from public, anon, authenticated;
grant select, insert, delete on public.fitness_tests to authenticated;
grant all on public.fitness_tests to service_role;

-- Health-only deletion also removes fitness tests: they are health measurements.
create or replace function public.delete_user_health_data(p_user_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare sid uuid;
begin
  -- Lock the connection while removing its Vault secret and local health data.
  select refresh_token_secret_id into sid
    from public.health_connections where user_id = p_user_id for update;
  delete from public.daily_metrics where user_id = p_user_id;
  delete from public.sync_queue where user_id = p_user_id;
  delete from public.weekly_insights where user_id = p_user_id;
  delete from public.coach_messages where user_id = p_user_id;
  delete from public.summary_feedback where user_id = p_user_id;
  delete from public.workouts where user_id = p_user_id;
  delete from public.paired_devices where user_id = p_user_id;
  delete from public.daily_rings where user_id = p_user_id;
  delete from public.fitness_tests where user_id = p_user_id;
  delete from public.health_connections where user_id = p_user_id;
  delete from vault.secrets where id = sid;
end $$;

revoke execute on function public.delete_user_health_data(uuid) from public, anon, authenticated;
grant execute on function public.delete_user_health_data(uuid) to service_role;
