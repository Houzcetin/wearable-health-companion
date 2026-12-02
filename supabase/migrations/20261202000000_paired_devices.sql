-- Paired trackers from Google Health users.pairedDevices: battery and last sync.
-- Written only by the sync worker (service role); users can read their own rows.
create table public.paired_devices (
  user_id uuid not null references auth.users (id) on delete cascade,
  device_name text not null check (char_length(device_name) between 1 and 200),
  device_type text not null check (char_length(device_type) <= 40),
  device_version text check (char_length(device_version) <= 60),
  battery_level int check (battery_level between 0 and 100),
  battery_status text check (battery_status in ('High', 'Medium', 'Low', 'Empty')),
  last_sync_time timestamptz,
  updated_at timestamptz not null default now(),
  primary key (user_id, device_name)
);

alter table public.paired_devices enable row level security;
create policy own_select on public.paired_devices for select to authenticated
  using (user_id = (select auth.uid()));

revoke all on public.paired_devices from public, anon, authenticated;
grant select on public.paired_devices to authenticated;
grant all on public.paired_devices to service_role;

-- Health-only deletion also removes paired-device rows.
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
  delete from public.health_connections where user_id = p_user_id;
  delete from vault.secrets where id = sid;
end $$;

revoke execute on function public.delete_user_health_data(uuid) from public, anon, authenticated;
grant execute on function public.delete_user_health_data(uuid) to service_role;
