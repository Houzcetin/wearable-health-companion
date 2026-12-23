-- Cooldown and privileges for on-demand heart rate. Rolls back its fixtures.
begin;
insert into auth.users (id) values
  ('00000000-0000-4000-8000-000000000031'), ('00000000-0000-4000-8000-000000000032');

set local role service_role;
do $$
begin
  assert public.try_start_heart_rate('00000000-0000-4000-8000-000000000031'), 'first call';
  assert not public.try_start_heart_rate('00000000-0000-4000-8000-000000000031'), 'cooldown';
  assert public.try_start_heart_rate('00000000-0000-4000-8000-000000000032'), 'per user';
  update public.heart_rate_limits set last_called_at = clock_timestamp() - interval '14 seconds'
   where user_id = '00000000-0000-4000-8000-000000000031';
  assert not public.try_start_heart_rate('00000000-0000-4000-8000-000000000031'), '14 seconds';
  update public.heart_rate_limits set last_called_at = clock_timestamp() - interval '15 seconds'
   where user_id = '00000000-0000-4000-8000-000000000031';
  assert public.try_start_heart_rate('00000000-0000-4000-8000-000000000031'), '15 seconds';
end $$;
reset role;

do $$
declare client_role text;
begin
  foreach client_role in array array['anon', 'authenticated'] loop
    assert not has_function_privilege(client_role, 'public.try_start_heart_rate(uuid)', 'execute');
    assert not has_table_privilege(client_role, 'public.heart_rate_limits', 'select');
    assert not has_table_privilege(client_role, 'public.heart_rate_limits', 'insert');
    assert not has_table_privilege(client_role, 'public.heart_rate_limits', 'update');
    assert not has_table_privilege(client_role, 'public.heart_rate_limits', 'delete');
    assert not has_table_privilege(client_role, 'public.heart_rate_limits', 'truncate');
  end loop;
  assert (select relrowsecurity from pg_class where oid = 'public.heart_rate_limits'::regclass);
  delete from auth.users where id = '00000000-0000-4000-8000-000000000031';
  assert not exists (select from public.heart_rate_limits
    where user_id = '00000000-0000-4000-8000-000000000031'), 'account deletion';
end $$;
rollback;
