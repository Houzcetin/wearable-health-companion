-- Play, phase 2: friends, invites, the weekly league and high-fives.
-- Friends see game fields only (points, rings, streak, level, Ozzie's mood), and only
-- when both people have turned on friend sharing. Health numbers never leave their owner.

-- ---------------------------------------------------------------------------
-- Display names: friends see them, so they no longer come from the e-mail address.
-- New users start with their Google name, or none ("Friend" on boards) until they
-- choose one on the invite screen. Names that are just the e-mail prefix are cleared.
-- ---------------------------------------------------------------------------
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (user_id, display_name)
  values (new.id, left(nullif(btrim(coalesce(new.raw_user_meta_data->>'name',
                                             new.raw_user_meta_data->>'full_name')), ''), 40));
  insert into public.characters (user_id) values (new.id);
  insert into public.streaks (user_id, kind)
  values (new.id,'sleep_window'), (new.id,'step_goal'), (new.id,'any_goal');
  return new;
end $$;
revoke execute on function public.handle_new_user() from public, anon, authenticated;

update public.profiles p set display_name = null
  from auth.users u
 where u.id = p.user_id and p.display_name = left(split_part(u.email, '@', 1), 40);

-- ---------------------------------------------------------------------------
-- Invites
-- ---------------------------------------------------------------------------
-- Codes people can read out or type: 8 characters from an alphabet without look-alikes
-- (no 0/O or 1/I/L), about 40 bits. Each code works once and for 7 days, and wrong
-- guesses are limited per user (see accept_friend_invite), so guessing one is not
-- practical. Older 32-character hex codes still work until they expire.
create table public.invite_attempts (
  user_id uuid not null references auth.users (id) on delete cascade,
  at      timestamptz not null default now()
);
create index on public.invite_attempts (user_id, at desc);
alter table public.invite_attempts enable row level security;
revoke all on public.invite_attempts from public, anon, authenticated;
grant all on public.invite_attempts to service_role;

create or replace function public.new_invite_code()
returns text language plpgsql volatile set search_path = '' as $$
declare
  alphabet constant text := '23456789ABCDEFGHJKMNPQRSTUVWXYZ';  -- 31 characters
  bytes bytea;
  b int;
  code text := '';
begin
  while length(code) < 8 loop
    bytes := extensions.gen_random_bytes(16);
    for i in 0..15 loop
      b := get_byte(bytes, i);
      -- Rejection sampling keeps every character equally likely (248 = 8 * 31).
      if b < 248 and length(code) < 8 then
        code := code || substr(alphabet, 1 + b % 31, 1);
      end if;
    end loop;
  end loop;
  return code;
end $$;

-- Returns the user's open invite, or a new one. Reusing it keeps the code on screen stable.
drop function public.create_friend_invite();
create function public.create_friend_invite()
returns table (code text, expires_at timestamptz)
language plpgsql security definer set search_path = '' as $$
#variable_conflict use_column
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'not authenticated' using errcode = '42501'; end if;
  return query
    select i.code, i.expires_at from public.friend_invites i
     where i.inviter_id = uid and i.used_by is null
       and i.expires_at > now() + interval '1 day'
       and i.code ~ '^[2-9A-HJKMNP-Z]{8}$'
     order by i.created_at desc
     limit 1;
  if found then return; end if;
  loop
    begin
      return query
        insert into public.friend_invites (code, inviter_id)
        values (public.new_invite_code(), uid)
        returning friend_invites.code, friend_invites.expires_at;
      return;
    exception when unique_violation then
      -- A clash with an existing code: draw again.
    end;
  end loop;
end $$;

-- Accepts a code typed in any case, with or without the dash or spaces.
-- Returns {"status": ..., "friend_name": ...} instead of raising, so a failed attempt is
-- recorded. Statuses: ok, already_friends, invalid, self, too_many_attempts, full.
drop function public.accept_friend_invite(text);
create function public.accept_friend_invite(invite_code text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := auth.uid();
  normalized text := upper(regexp_replace(coalesce(invite_code, ''), '[^A-Za-z0-9]', '', 'g'));
  inv public.friend_invites;
  name text;
begin
  if uid is null then raise exception 'not authenticated' using errcode = '42501'; end if;
  if (select count(*) from public.invite_attempts
       where user_id = uid and at > now() - interval '1 hour') >= 10 then
    return jsonb_build_object('status', 'too_many_attempts');
  end if;

  select * into inv from public.friend_invites
   where code in (normalized, lower(normalized))
     and used_by is null and expires_at > now()
   for update;
  if not found then
    insert into public.invite_attempts (user_id) values (uid);
    return jsonb_build_object('status', 'invalid');
  end if;
  if inv.inviter_id = uid then return jsonb_build_object('status', 'self'); end if;

  select p.display_name into name from public.profiles p where p.user_id = inv.inviter_id;
  if public.are_friends(uid, inv.inviter_id) then
    return jsonb_build_object('status', 'already_friends', 'friend_name', name);
  end if;
  if (select count(*) from public.friendships f where uid in (f.user_a, f.user_b)) >= 100
     or (select count(*) from public.friendships f
          where inv.inviter_id in (f.user_a, f.user_b)) >= 100 then
    return jsonb_build_object('status', 'full');
  end if;

  insert into public.friendships (user_a, user_b)
  values (least(inv.inviter_id, uid), greatest(inv.inviter_id, uid))
  on conflict do nothing;
  update public.friend_invites set used_by = uid where code = inv.code;
  return jsonb_build_object('status', 'ok', 'friend_name', name);
end $$;

-- ---------------------------------------------------------------------------
-- High-fives: one per friend per day (the sender's local date).
-- ---------------------------------------------------------------------------
create table public.high_fives (
  from_user  uuid not null references auth.users (id) on delete cascade,
  to_user    uuid not null references auth.users (id) on delete cascade,
  date       date not null,
  created_at timestamptz not null default now(),
  primary key (from_user, to_user, date),
  check (from_user <> to_user)
);
create index on public.high_fives (to_user, created_at desc);

alter table public.high_fives enable row level security;
create policy pair_select on public.high_fives for select to authenticated
  using ((select auth.uid()) in (from_user, to_user));
revoke all on public.high_fives from public, anon, authenticated;
grant select on public.high_fives to authenticated;
grant all on public.high_fives to service_role;

-- The user's local date, falling back to UTC for a zone the server does not know.
create or replace function public.local_today(p_timezone text)
returns date language sql stable set search_path = '' as $$
  select (now() at time zone coalesce(
    (select z.name from pg_catalog.pg_timezone_names z where z.name = p_timezone), 'UTC'))::date;
$$;

-- Returns true for a new high-five, false if one was already sent today.
create or replace function public.send_high_five(friend_id uuid)
returns boolean language plpgsql security definer set search_path = '' as $$
declare uid uuid := auth.uid(); today date;
begin
  if uid is null then raise exception 'not authenticated' using errcode = '42501'; end if;
  select public.local_today(p.timezone) into today
    from public.profiles p where p.user_id = uid and p.sharing_consent_at is not null;
  if today is null then raise exception 'sharing consent required' using errcode = '42501'; end if;
  if friend_id is null or friend_id = uid or not public.are_friends(uid, friend_id)
     or not exists (select 1 from public.profiles p
                     where p.user_id = friend_id and p.sharing_consent_at is not null) then
    raise exception 'not on your board' using errcode = '42501';
  end if;
  insert into public.high_fives (from_user, to_user, date) values (uid, friend_id, today)
  on conflict do nothing;
  return found;
end $$;

-- ---------------------------------------------------------------------------
-- The board: one row for the caller and one for each friend.
-- A friend's game fields are shown only when both people share ("visible"); otherwise
-- the row carries only the id, so the app can count friends who are not sharing yet.
-- Week = Monday to Sunday in each person's own time zone.
-- ---------------------------------------------------------------------------
drop function public.get_friend_board();
create function public.get_friend_board()
returns table (
  user_id uuid, is_me boolean, visible boolean, sharing boolean,
  display_name text, character_name text, level int, mood text,
  points_today int, points_week int, streak int,
  sleep_ring numeric, move_ring numeric, wind_down_ring numeric,
  high_fived_by_me boolean, high_fived_me boolean, high_fives_received int
) language sql stable security definer set search_path = '' as $$
  with me as (
    select p.user_id as uid, p.sharing_consent_at is not null as sharing,
           public.local_today(p.timezone) as today
      from public.profiles p
     where p.user_id = auth.uid()
  ),
  people as (
    select me.uid from me
    union
    select case when f.user_a = me.uid then f.user_b else f.user_a end
      from me join public.friendships f on me.uid in (f.user_a, f.user_b)
  ),
  shown as (
    select x.uid, x.uid = me.uid as is_me, p.sharing_consent_at is not null as sharing,
           x.uid = me.uid or (me.sharing and p.sharing_consent_at is not null) as visible,
           public.local_today(p.timezone) as today
      from people x cross join me
      join public.profiles p on p.user_id = x.uid
  )
  select s.uid, s.is_me, s.visible, s.sharing and (s.is_me or me.sharing),
         case when s.visible then p.display_name end,
         case when s.visible then c.name end,
         case when s.visible then c.level end,
         case when s.visible then c.mood end,
         case when s.visible then coalesce((select sum(pe.points) from public.point_events pe
                where pe.user_id = s.uid and pe.date = s.today), 0)::int end,
         case when s.visible then coalesce((select sum(pe.points) from public.point_events pe
                where pe.user_id = s.uid
                  and pe.date >= date_trunc('week', s.today)::date and pe.date <= s.today), 0)::int end,
         case when s.visible then coalesce((select st.current from public.streaks st
                where st.user_id = s.uid and st.kind = 'any_goal'), 0) end,
         r.sleep_progress, r.move_progress, r.wind_down_progress,
         s.visible and not s.is_me and exists (select 1 from public.high_fives h
                where h.from_user = me.uid and h.to_user = s.uid and h.date = me.today),
         s.visible and not s.is_me and exists (select 1 from public.high_fives h
                where h.from_user = s.uid and h.to_user = me.uid
                  and h.created_at > now() - interval '24 hours'),
         case when s.is_me then (select count(*) from public.high_fives h
                where h.to_user = me.uid and h.created_at > now() - interval '24 hours')::int end
    from shown s
    cross join me
    join public.profiles p on p.user_id = s.uid
    left join public.characters c on c.user_id = s.uid
    left join public.daily_rings r on s.visible and r.user_id = s.uid and r.date = s.today
   order by s.is_me desc, s.uid;
$$;

-- ---------------------------------------------------------------------------
-- Privileges: new and recreated RPCs are for signed-in users; helpers are internal.
-- ---------------------------------------------------------------------------
revoke execute on function
  public.new_invite_code(),
  public.local_today(text),
  public.create_friend_invite(),
  public.accept_friend_invite(text),
  public.send_high_five(uuid),
  public.get_friend_board()
from public, anon, authenticated;
grant execute on function
  public.create_friend_invite(),
  public.accept_friend_invite(text),
  public.send_high_five(uuid),
  public.get_friend_board()
to authenticated;
