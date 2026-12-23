-- Today's heart rate is read from Google Health on demand and never stored. This
-- table holds only the time of each user's last read, for a short cooldown.
create table public.heart_rate_limits (
  user_id uuid primary key references auth.users on delete cascade,
  last_called_at timestamptz not null
);
alter table public.heart_rate_limits enable row level security;
revoke all on public.heart_rate_limits from public, anon, authenticated;
grant all on public.heart_rate_limits to service_role;

-- A single upsert serializes simultaneous calls, as in try_start_user_sync.
create function public.try_start_heart_rate(p_user_id uuid)
returns boolean language plpgsql security definer set search_path = '' as $$
declare called_at timestamptz := clock_timestamp();
begin
  insert into public.heart_rate_limits (user_id, last_called_at)
  values (p_user_id, called_at)
  on conflict (user_id) do update
     set last_called_at = excluded.last_called_at
   where heart_rate_limits.last_called_at <= excluded.last_called_at - interval '15 seconds';
  return found;
end $$;

revoke execute on function public.try_start_heart_rate(uuid) from public, anon, authenticated;
grant execute on function public.try_start_heart_rate(uuid) to service_role;
