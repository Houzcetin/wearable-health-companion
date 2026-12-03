-- Play, phase 1: daily rings, points, streaks and Ozzie.
-- The sync worker computes everything from daily_metrics (supabase/functions/_shared/game.ts)
-- and stores it here with apply_game_state. Users can only read their own rows.

-- The all-rings bonus is its own ledger source.
alter table public.point_events drop constraint point_events_source_check;
alter table public.point_events add constraint point_events_source_check
  check (source in ('sleep','activity','recovery','task','streak','challenge','bonus'));

-- The companion is Ozzie, named for our teammate Oğuz. Users can still rename him.
alter table public.characters alter column name set default 'Ozzie';
update public.characters set name = 'Ozzie' where name = 'Pip';

-- One row per user and date: how far each ring got and the goals it was measured against.
create table public.daily_rings (
  user_id            uuid not null references auth.users (id) on delete cascade,
  date               date not null,
  sleep_progress     numeric(4,3) check (sleep_progress between 0 and 1),
  move_progress      numeric(4,3) check (move_progress between 0 and 1),
  wind_down_progress numeric(4,3) check (wind_down_progress between 0 and 1),
  sleep_goal_min     int not null check (sleep_goal_min between 0 and 1440),
  step_goal          int not null check (step_goal between 0 and 100000),
  bedtime_target     text not null check (bedtime_target ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'),
  points             int not null default 0 check (points between 0 and 100),
  updated_at         timestamptz not null default now(),
  primary key (user_id, date)
);

alter table public.daily_rings enable row level security;
create policy own_select on public.daily_rings for select to authenticated
  using (user_id = (select auth.uid()));

revoke all on public.daily_rings from public, anon, authenticated;
grant select on public.daily_rings to authenticated;
grant all on public.daily_rings to service_role;

-- Level from total XP: level n starts at 25 * n * (n - 1) XP (the app uses the same curve).
create or replace function public.game_level(p_xp int)
returns int language sql immutable set search_path = '' as $$
  select greatest(1, floor((1 + sqrt(1 + 0.16 * greatest(p_xp, 0))) / 2)::int);
$$;

-- Replaces rings and points from p_from on, then updates streaks and Ozzie in one transaction.
-- Points before p_from stay as they are, so XP keeps counting past the rescored window.
create or replace function public.apply_game_state(
  p_user_id     uuid,
  p_from        date,
  p_rings       jsonb,
  p_events      jsonb,
  p_streaks     jsonb,
  p_mood        text,
  p_mood_reason text
)
returns void language plpgsql security definer set search_path = '' as $$
declare total int;
begin
  if p_user_id is null or p_from is null then raise exception 'invalid game state'; end if;

  delete from public.daily_rings where user_id = p_user_id and date >= p_from;
  insert into public.daily_rings (
    user_id, date, sleep_progress, move_progress, wind_down_progress,
    sleep_goal_min, step_goal, bedtime_target, points
  )
  select p_user_id, r.date, r.sleep_progress, r.move_progress, r.wind_down_progress,
         r.sleep_goal_min, r.step_goal, r.bedtime_target, r.points
    from jsonb_to_recordset(coalesce(p_rings, '[]')) as r(
      date date, sleep_progress numeric, move_progress numeric, wind_down_progress numeric,
      sleep_goal_min int, step_goal int, bedtime_target text, points int
    )
   where r.date >= p_from;

  delete from public.point_events where user_id = p_user_id and date >= p_from;
  insert into public.point_events (user_id, date, source, rule_id, rule_version, points)
  select p_user_id, e.date, e.source, e.rule_id, e.rule_version, e.points
    from jsonb_to_recordset(coalesce(p_events, '[]')) as e(
      date date, source text, rule_id text, rule_version int, points int
    )
   where e.date >= p_from and e.points > 0;

  insert into public.streaks (user_id, kind, current, best, last_date, freezes_left)
  select p_user_id, s.kind, s.current, s.best, s.last_date, s.freezes_left
    from jsonb_to_recordset(coalesce(p_streaks, '[]')) as s(
      kind text, current int, best int, last_date date, freezes_left int
    )
  on conflict (user_id, kind) do update set
    current = excluded.current,
    best = greatest(public.streaks.best, excluded.best),
    last_date = excluded.last_date,
    freezes_left = excluded.freezes_left;

  select coalesce(sum(points), 0)::int into total
    from public.point_events where user_id = p_user_id;
  update public.characters set
    xp = total,
    level = public.game_level(total),
    mood = p_mood,
    mood_reason = left(p_mood_reason, 40)
   where user_id = p_user_id;
end $$;

revoke execute on function public.apply_game_state(uuid, date, jsonb, jsonb, jsonb, text, text)
  from public, anon, authenticated;
grant execute on function public.apply_game_state(uuid, date, jsonb, jsonb, jsonb, text, text)
  to service_role;

-- Health-only deletion also removes daily_rings: its goals come from the user's usual
-- steps, sleep and bedtime, so it is a health summary. Points, streaks and the character
-- stay, as the team decided for derived game data (docs/HANDOFF.md, section 5).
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
  delete from public.health_connections where user_id = p_user_id;
  delete from vault.secrets where id = sid;
end $$;

revoke execute on function public.delete_user_health_data(uuid) from public, anon, authenticated;
grant execute on function public.delete_user_health_data(uuid) to service_role;
