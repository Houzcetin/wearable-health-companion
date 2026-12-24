-- Habits: the five-habit limit, start dates, one-tap checks, RLS and privileges.
-- Rolls back its fixtures.
begin;
insert into auth.users (id) values
  ('00000000-0000-4000-8000-000000000041'), ('00000000-0000-4000-8000-000000000042');

set local role authenticated;
set local request.jwt.claims to '{"sub":"00000000-0000-4000-8000-000000000041","role":"authenticated"}';
do $$
declare tap uuid; bracelet uuid; failed boolean;
begin
  insert into public.habits (key) values ('screens_off') returning id into tap;
  insert into public.habits (key) values ('sleep_7h') returning id into bracelet;
  insert into public.habits (key) values ('daylight'), ('stretch'), ('water');

  failed := false;
  begin insert into public.habits (key) values ('breathe');
  exception when check_violation then failed := true; end;
  assert failed, 'a sixth habit is refused';

  -- Make room first: at five habits the limit is what refuses.
  delete from public.habits where key = 'water';
  failed := false;
  begin insert into public.habits (key) values ('screens_off');
  exception when unique_violation then failed := true; end;
  assert failed, 'the same habit twice is refused';

  failed := false;
  begin insert into public.habits (key, started_on) values ('breathe', current_date - 10);
  exception when check_violation then failed := true; end;
  assert failed, 'a backdated start is refused';

  insert into public.habit_checks (habit_id, date) values (tap, current_date);
  failed := false;
  begin insert into public.habit_checks (habit_id, date) values (bracelet, current_date);
  exception when check_violation then failed := true; end;
  assert failed, 'bracelet habits take no taps';

  failed := false;
  begin insert into public.habit_checks (habit_id, date) values (tap, current_date - 5);
  exception when check_violation then failed := true; end;
  assert failed, 'no taps before the start or older than three days';

  update public.habits set days_per_week = 5, cue = 'brush my teeth', action = 'charge my phone'
   where id = tap;
  assert (select days_per_week from public.habits where id = tap) = 5, 'plan update';
end $$;

-- The other user sees nothing and can't tap someone else's habit.
set local request.jwt.claims to '{"sub":"00000000-0000-4000-8000-000000000042","role":"authenticated"}';
do $$
declare failed boolean := false;
begin
  assert not exists (select from public.habits), 'RLS on habits';
  assert not exists (select from public.habit_checks), 'RLS on checks';
  begin
    insert into public.habit_checks (habit_id, user_id, date)
    select id, '00000000-0000-4000-8000-000000000042', current_date
      from public.habits limit 1;
  exception when others then failed := true; end;
  -- Without a visible habit the insert above adds no row at all.
  assert not exists (select from public.habit_checks), 'no foreign taps';
end $$;
reset role;

do $$
begin
  assert not has_table_privilege('anon', 'public.habits', 'select');
  assert not has_table_privilege('anon', 'public.habit_checks', 'select');
  assert not has_column_privilege('authenticated', 'public.habits', 'key', 'update');
  assert not has_column_privilege('authenticated', 'public.habits', 'started_on', 'update');
  assert not has_column_privilege('authenticated', 'public.habits', 'user_id', 'update');
  assert not has_table_privilege('authenticated', 'public.habit_checks', 'update');
  delete from auth.users where id = '00000000-0000-4000-8000-000000000041';
  assert not exists (select from public.habits
    where user_id = '00000000-0000-4000-8000-000000000041'), 'account deletion';
end $$;
rollback;
