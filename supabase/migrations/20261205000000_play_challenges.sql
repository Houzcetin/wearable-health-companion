-- Play, phase 3: challenges between friends.
-- Two games. A duel: two people, the most points over the challenge days wins (1 point
-- is shown as 1 metre on the track). A team relay: 2 to 5 people close rings together
-- towards 2 rings per person per day. Lengths: 2 days, the coming weekend, or a week.
-- Friends see only points and closed rings, as on the board, and only while both share.
-- Everything goes through the RPCs below; scores are read from daily_rings, and the final
-- result is saved a day after the end so it survives a later deletion of health data.

-- ---------------------------------------------------------------------------
-- Tables. The original columns were never used by a client; any rows from the old
-- free-form shape cannot be shown and are removed.
-- ---------------------------------------------------------------------------
drop function if exists public.join_challenge(bigint);
drop policy if exists own_insert on public.challenges;
drop policy if exists own_leave on public.challenge_members;
alter table public.challenges drop constraint if exists challenges_metric_allowed;
delete from public.challenges;

alter table public.challenges
  add column length       text not null,
  add column cancelled_at timestamptz,
  add column finished_at  timestamptz,
  add constraint challenges_metric_allowed check (
    (type = 'competitive' and metric = 'points') or (type = 'coop' and metric = 'rings')),
  add constraint challenges_length_allowed check (length in ('2days', 'weekend', 'week')),
  add constraint challenges_days check (ends_at - starts_at between 1 and 6);

alter table public.challenge_members
  add column status         text not null default 'invited'
    check (status in ('invited', 'accepted', 'declined', 'left')),
  add column responded_at   timestamptz,
  add column left_on        date,
  add column outcome        text check (outcome in ('won', 'draw', 'lost', 'done', 'missed')),
  add column seen_result_at timestamptz;
create index on public.challenge_members (user_id, status);

-- Only the RPCs read or write challenges.
revoke all on public.challenges, public.challenge_members, public.team_streaks
  from public, anon, authenticated;
grant all on public.challenges, public.challenge_members, public.team_streaks to service_role;

-- ---------------------------------------------------------------------------
-- Internal helpers
-- ---------------------------------------------------------------------------
create or replace function public.user_today(p_user uuid)
returns date language sql stable security definer set search_path = '' as $$
  select public.local_today((select p.timezone from public.profiles p where p.user_id = p_user));
$$;

-- Points and closed rings per joined member, from the first day to the last
-- (or the day they left). A member who has not synced yet scores 0.
create or replace function public.challenge_scores(p_challenge bigint)
returns table (user_id uuid, points int, rings int)
language sql stable security definer set search_path = '' as $$
  select m.user_id,
         coalesce(sum(r.points), 0)::int,
         coalesce(sum((coalesce(r.sleep_progress, 0) >= 1)::int
                    + (coalesce(r.move_progress, 0) >= 1)::int
                    + (coalesce(r.wind_down_progress, 0) >= 1)::int), 0)::int
    from public.challenge_members m
    join public.challenges c on c.id = m.challenge_id
    left join public.daily_rings r
      on r.user_id = m.user_id
     and r.date between c.starts_at and least(c.ends_at, coalesce(m.left_on, c.ends_at))
   where m.challenge_id = p_challenge and m.status in ('accepted', 'left')
   group by m.user_id;
$$;

-- Cancels challenges nobody joined in time and saves the result of those that ended
-- more than a day ago (every time zone is past the last day, and late syncs are in).
-- Runs for one user's challenges before each read or change.
create or replace function public.settle_challenges(p_user uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  c public.challenges;
  joined int;
  v_target int;
  total int;
  best int;
  leaders int;
begin
  for c in
    select ch.* from public.challenges ch
     where ch.cancelled_at is null and ch.finished_at is null
       and exists (select 1 from public.challenge_members m
                    where m.challenge_id = ch.id and m.user_id = p_user)
     for update
  loop
    select count(*) into joined from public.challenge_members m
     where m.challenge_id = c.id and m.user_id <> c.creator_id and m.status in ('accepted', 'left');

    -- Nobody else joined, and no invite can still be accepted: cancelled.
    if joined = 0 and not exists (
      select 1 from public.challenge_members m
       where m.challenge_id = c.id and m.status = 'invited'
         and public.user_today(m.user_id) <= c.starts_at
    ) then
      update public.challenges set cancelled_at = now() where id = c.id;
      continue;
    end if;

    if current_date <= c.ends_at + 1 then continue; end if;

    update public.challenge_members m set progress = case when c.type = 'coop' then s.rings else s.points end
      from public.challenge_scores(c.id) s
     where m.challenge_id = c.id and m.user_id = s.user_id;

    if c.type = 'coop' then
      select count(*), coalesce(sum(m.progress), 0) into joined, total
        from public.challenge_members m
       where m.challenge_id = c.id and m.status in ('accepted', 'left');
      v_target := 2 * joined * (c.ends_at - c.starts_at + 1);
      update public.challenge_members
         set outcome = case when total >= v_target then 'done' else 'missed' end
       where challenge_id = c.id and status in ('accepted', 'left');
      update public.challenges set target = v_target, finished_at = now() where id = c.id;
    else
      -- A duel: whoever left loses; otherwise the higher total wins and equal totals draw.
      select max(m.progress) filter (where m.status = 'accepted'),
             count(*) filter (where m.status = 'accepted' and m.progress = (
               select max(x.progress) from public.challenge_members x
                where x.challenge_id = c.id and x.status = 'accepted'))
        into best, leaders
        from public.challenge_members m where m.challenge_id = c.id;
      update public.challenge_members m set outcome = case
          when m.status = 'left' then 'lost'
          when m.progress < best then 'lost'
          when leaders > 1 then 'draw'
          else 'won' end
       where m.challenge_id = c.id and m.status in ('accepted', 'left');
      update public.challenges set finished_at = now() where id = c.id;
    end if;
  end loop;
end $$;

-- Challenges the user has joined that are still running or yet to start.
create or replace function public.active_challenge_count(p_user uuid)
returns int language sql stable security definer set search_path = '' as $$
  select count(*)::int
    from public.challenge_members m
    join public.challenges c on c.id = m.challenge_id
   where m.user_id = p_user and m.status = 'accepted'
     and c.cancelled_at is null and c.finished_at is null
     and c.ends_at >= public.user_today(p_user);
$$;

-- ---------------------------------------------------------------------------
-- RPCs
-- ---------------------------------------------------------------------------
-- Starts a challenge and invites friends. p_kind: duel (one friend) or team (1 to 4).
-- p_length: 2days (today and tomorrow), weekend (the coming Saturday and Sunday, or
-- this one from Saturday), week (today and the next 6 days).
-- Returns {"status": "ok", "id": n}, or a status the app explains:
-- too_many (3 challenges already), friend_unavailable (not a friend, or not sharing).
create or replace function public.create_challenge(p_kind text, p_length text, p_friends uuid[])
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := auth.uid();
  today date;
  friends uuid[];
  starts date;
  days int;
  new_id bigint;
begin
  if uid is null then raise exception 'not authenticated' using errcode = '42501'; end if;
  if p_kind not in ('duel', 'team') or p_length not in ('2days', 'weekend', 'week') then
    raise exception 'invalid challenge' using errcode = '22023';
  end if;
  select array_agg(distinct f) into friends from unnest(coalesce(p_friends, '{}')) f where f is not null;
  if friends is null or uid = any(friends)
     or (p_kind = 'duel' and cardinality(friends) <> 1)
     or (p_kind = 'team' and cardinality(friends) not between 1 and 4) then
    raise exception 'invalid challenge' using errcode = '22023';
  end if;
  if not exists (select 1 from public.profiles p
                  where p.user_id = uid and p.sharing_consent_at is not null) then
    raise exception 'sharing consent required' using errcode = '42501';
  end if;

  perform pg_advisory_xact_lock(hashtextextended('challenges:' || uid::text, 0));
  perform public.settle_challenges(uid);
  if public.active_challenge_count(uid) >= 3 then
    return jsonb_build_object('status', 'too_many');
  end if;
  if exists (
    select 1 from unnest(friends) f
     where not public.are_friends(uid, f)
        or not exists (select 1 from public.profiles p
                        where p.user_id = f and p.sharing_consent_at is not null)
  ) then
    return jsonb_build_object('status', 'friend_unavailable');
  end if;

  today := public.user_today(uid);
  if p_length = 'weekend' then
    starts := today + (6 - extract(isodow from today)::int + 7) % 7;
    days := 2;
  else
    starts := today;
    days := case p_length when '2days' then 2 else 7 end;
  end if;

  insert into public.challenges (creator_id, title, type, metric, target, starts_at, ends_at, length)
  values (
    uid,
    case p_length when '2days' then '2-day' when 'weekend' then 'Weekend' else '1-week' end
      || case p_kind when 'duel' then ' duel' else ' relay' end,
    case p_kind when 'duel' then 'competitive' else 'coop' end,
    case p_kind when 'duel' then 'points' else 'rings' end,
    null, starts, starts + days - 1, p_length
  )
  returning id into new_id;

  insert into public.challenge_members (challenge_id, user_id, status, responded_at)
  values (new_id, uid, 'accepted', now());
  insert into public.challenge_members (challenge_id, user_id)
  select new_id, f from unnest(friends) f;
  return jsonb_build_object('status', 'ok', 'id', new_id);
end $$;

-- Accepts or declines an invite. Invites can be accepted until the end of the first day
-- (the invitee's own date). Returns {"status": ...}: ok, expired, too_many, not_invited.
create or replace function public.respond_to_challenge(p_challenge bigint, p_accept boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := auth.uid();
  c public.challenges;
begin
  if uid is null then raise exception 'not authenticated' using errcode = '42501'; end if;
  perform pg_advisory_xact_lock(hashtextextended('challenges:' || uid::text, 0));
  -- An invite stays 'invited' when it expires; the challenge's dates and cancellation
  -- tell whether it can still be answered.
  select ch.* into c from public.challenges ch
    join public.challenge_members m on m.challenge_id = ch.id
   where ch.id = p_challenge and m.user_id = uid and m.status = 'invited'
   for update of ch;
  if not found then return jsonb_build_object('status', 'not_invited'); end if;
  if c.cancelled_at is not null or c.finished_at is not null
     or public.user_today(uid) > c.starts_at then
    return jsonb_build_object('status', 'expired');
  end if;
  perform public.settle_challenges(uid);

  if p_accept then
    if not exists (select 1 from public.profiles p
                    where p.user_id = uid and p.sharing_consent_at is not null) then
      raise exception 'sharing consent required' using errcode = '42501';
    end if;
    if public.active_challenge_count(uid) >= 3 then
      return jsonb_build_object('status', 'too_many');
    end if;
  end if;
  update public.challenge_members
     set status = case when p_accept then 'accepted' else 'declined' end, responded_at = now()
   where challenge_id = p_challenge and user_id = uid;
  return jsonb_build_object('status', 'ok');
end $$;

-- Leaves a challenge. Before it starts, the creator's leaving cancels it and an
-- invitee's counts as declining. Once it runs: in a duel the other person wins; in a
-- relay the rings closed so far still count.
create or replace function public.leave_challenge(p_challenge bigint)
returns void language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := auth.uid();
  c public.challenges;
  today date;
begin
  if uid is null then raise exception 'not authenticated' using errcode = '42501'; end if;
  select ch.* into c from public.challenges ch
    join public.challenge_members m on m.challenge_id = ch.id
   where ch.id = p_challenge and m.user_id = uid and m.status = 'accepted'
     and ch.cancelled_at is null and ch.finished_at is null
   for update of ch;
  if not found then return; end if;
  today := public.user_today(uid);
  if today > c.ends_at then return; end if;

  if today < c.starts_at then
    if c.creator_id = uid then
      update public.challenges set cancelled_at = now() where id = c.id;
    else
      update public.challenge_members set status = 'declined', responded_at = now()
       where challenge_id = c.id and user_id = uid;
    end if;
  else
    update public.challenge_members set status = 'left', left_on = today, responded_at = now()
     where challenge_id = c.id and user_id = uid;
  end if;
end $$;

-- Marks a finished challenge's result as seen, so the finish screen shows once.
create or replace function public.mark_challenge_seen(p_challenge bigint)
returns void language sql security definer set search_path = '' as $$
  update public.challenge_members set seen_result_at = coalesce(seen_result_at, now())
   where challenge_id = p_challenge and user_id = auth.uid();
$$;

-- The user's challenges as JSON, newest first: open invites, upcoming and live ones,
-- finished ones for 7 days (or until their result is seen), and ones cancelled in the
-- last 2 days that the user started. A member's points and rings are shown only to
-- themselves, or when both they and the viewer share.
-- state: invite, upcoming, live, ended (waiting for the saved result), finished, cancelled.
create or replace function public.get_challenges()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := auth.uid();
  today date;
  me_sharing boolean;
  result jsonb;
begin
  if uid is null then raise exception 'not authenticated' using errcode = '42501'; end if;
  perform public.settle_challenges(uid);
  select public.local_today(p.timezone), p.sharing_consent_at is not null
    into today, me_sharing
    from public.profiles p where p.user_id = uid;

  with mine as (
    select c.*, m.status as my_status, m.outcome as my_outcome, m.seen_result_at
      from public.challenges c
      join public.challenge_members m on m.challenge_id = c.id and m.user_id = uid
     where (m.status = 'invited' and c.cancelled_at is null and today <= c.starts_at)
        or (m.status in ('accepted', 'left') and c.cancelled_at is null
            and (c.finished_at is null or c.finished_at > now() - interval '7 days'
                 or m.seen_result_at is null))
        or (m.status = 'accepted' and c.creator_id = uid
            and c.cancelled_at > now() - interval '2 days')
  ),
  scores as (
    select x.id as challenge_id, s.* from mine x cross join lateral public.challenge_scores(x.id) s
  )
  select coalesce(jsonb_agg(jsonb_build_object(
      'id', x.id,
      'kind', case x.type when 'competitive' then 'duel' else 'team' end,
      'length', x.length,
      'title', x.title,
      'starts_at', x.starts_at,
      'ends_at', x.ends_at,
      'today', today,
      'creator_id', x.creator_id,
      'my_status', x.my_status,
      'state', case
          when x.cancelled_at is not null then 'cancelled'
          when x.my_status = 'invited' then 'invite'
          when x.finished_at is not null then 'finished'
          when today < x.starts_at then 'upcoming'
          when today > x.ends_at then 'ended'
          else 'live' end,
      'target', case when x.type = 'coop' then coalesce(x.target::int, 2 * (x.ends_at - x.starts_at + 1) * (
          select count(*) from public.challenge_members m
           where m.challenge_id = x.id and m.status in ('accepted', 'left'))) end,
      'result_seen', x.seen_result_at is not null,
      'members', (
        select jsonb_agg(jsonb_build_object(
            'user_id', m.user_id,
            'is_me', m.user_id = uid,
            'name', case when m.user_id = uid then null else p.display_name end,
            'status', m.status,
            'visible', v.visible,
            'points', case when not v.visible then null
                           when x.finished_at is not null and x.type = 'competitive' then m.progress::int
                           else coalesce(s.points, 0) end,
            'rings', case when not v.visible then null
                          when x.finished_at is not null and x.type = 'coop' then m.progress::int
                          else coalesce(s.rings, 0) end,
            'outcome', m.outcome,
            'today_rings', case when v.visible and m.status = 'accepted' then (
                select jsonb_build_object(
                  'sleep', coalesce(r.sleep_progress, 0) >= 1,
                  'move', coalesce(r.move_progress, 0) >= 1,
                  'wind_down', coalesce(r.wind_down_progress, 0) >= 1)
                  from public.daily_rings r
                 where r.user_id = m.user_id and r.date = public.local_today(p.timezone)
                   and r.date between x.starts_at and x.ends_at) end,
            'days', case when v.visible and x.finished_at is null then (
                select coalesce(jsonb_agg(jsonb_build_object('date', r.date, 'points', r.points)
                                order by r.date), '[]')
                  from public.daily_rings r
                 where r.user_id = m.user_id
                   and r.date between x.starts_at
                                  and least(x.ends_at, coalesce(m.left_on, x.ends_at))) end
          ) order by m.user_id <> uid, m.joined_at, m.user_id)
          from public.challenge_members m
          join public.profiles p on p.user_id = m.user_id
          cross join lateral (select m.user_id = uid
                                  or (me_sharing and p.sharing_consent_at is not null) as visible) v
          left join scores s on s.challenge_id = x.id and s.user_id = m.user_id
         where m.challenge_id = x.id and m.status <> 'declined'
           and not (m.status = 'invited' and (x.cancelled_at is not null
                    or x.finished_at is not null or today > x.starts_at))
      )
    ) order by x.starts_at desc, x.id desc), '[]'::jsonb)
    into result
    from mine x;
  return result;
end $$;

-- ---------------------------------------------------------------------------
-- Privileges
-- ---------------------------------------------------------------------------
revoke execute on function
  public.user_today(uuid),
  public.challenge_scores(bigint),
  public.settle_challenges(uuid),
  public.active_challenge_count(uuid),
  public.create_challenge(text, text, uuid[]),
  public.respond_to_challenge(bigint, boolean),
  public.leave_challenge(bigint),
  public.mark_challenge_seen(bigint),
  public.get_challenges()
from public, anon, authenticated;
grant execute on function
  public.create_challenge(text, text, uuid[]),
  public.respond_to_challenge(bigint, boolean),
  public.leave_challenge(bigint),
  public.mark_challenge_seen(bigint),
  public.get_challenges()
to authenticated;
