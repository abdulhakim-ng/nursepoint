-- NursePoint Academy - EVENT CENTER, Stage E2 - migration 0024 (participants, registration, check-in/out, attendance, live counts).
-- Adds ONLY new objects. No existing table, function, policy or data is changed. TEXT ONLY (no audio/video). Requires 0001-0023.
-- Rollback: supabase/rollback/0024_rollback.sql.
--
-- Model
--   * A student REGISTERS for an event (event_registrations). An administrator may add or remove (block) participants.
--   * A student CHECKS IN when the event is live (event_attendance, one OPEN row per student per event). The server enforces the participant cap
--     (events.participant_cap, default 150, max 200) at check-in: when the room is full the student receives the error "event_full".
--   * The page sends a heartbeat about every 45 s. A session with no heartbeat for 3 minutes is closed automatically (reason "stale"), which frees the seat.
--   * Attendance RECORDS (database) are separate from the online COUNT shown in the room (Supabase Realtime Presence, with a database fallback count).
--   * Realtime private channels (topic "event:<uuid>") are authorised by a policy on realtime.messages: only administrators and students with an OPEN
--     attendance row for a LIVE event may join; clients can only write Presence, never Broadcast.

-- 1. Tables -----------------------------------------------------------------------------------------------------------------------------------
create table public.event_registrations (
  event_id       uuid not null references public.events (id) on delete cascade,
  student_id     uuid not null references public.profiles (id) on delete cascade,
  status         text not null default 'registered',
  registered_at  timestamptz not null default now(),
  removed_at     timestamptz,
  removed_by     uuid references auth.users (id) on delete set null,
  removed_reason text,
  added_by       uuid references auth.users (id) on delete set null,   -- set when an administrator added the student
  primary key (event_id, student_id),
  constraint evreg_status check (status in ('registered', 'removed')),
  constraint evreg_removed_fields check (status <> 'removed' or (removed_at is not null)),
  constraint evreg_reason_len check (removed_reason is null or char_length(removed_reason) <= 500)
);
create index event_registrations_student_idx on public.event_registrations (student_id);

create table public.event_attendance (
  id               uuid primary key default gen_random_uuid(),
  event_id         uuid not null references public.events (id) on delete cascade,
  student_id       uuid not null references public.profiles (id) on delete cascade,
  check_in_at      timestamptz not null default now(),
  check_out_at     timestamptz,
  last_seen_at     timestamptz not null default now(),
  check_out_reason text,
  constraint evatt_reason check (check_out_reason is null or check_out_reason in ('left', 'stale', 'ended', 'removed', 'admin')),
  constraint evatt_closed  check ((check_out_at is null) = (check_out_reason is null)),
  constraint evatt_order   check (check_out_at is null or check_out_at >= check_in_at)
);
create unique index event_attendance_one_open on public.event_attendance (event_id, student_id) where check_out_at is null;
create index event_attendance_event_idx   on public.event_attendance (event_id, check_in_at);
create index event_attendance_student_idx on public.event_attendance (student_id);
create index event_attendance_open_seen   on public.event_attendance (event_id, last_seen_at) where check_out_at is null;

alter table public.event_registrations enable row level security;
alter table public.event_attendance    enable row level security;
revoke all on public.event_registrations, public.event_attendance from public, anon, authenticated;
grant select on public.event_registrations, public.event_attendance to authenticated;   -- RLS: administrators only; students use the functions below
create policy event_registrations_admin_select on public.event_registrations for select to authenticated using (public.is_admin());
create policy event_attendance_admin_select    on public.event_attendance    for select to authenticated using (public.is_admin());

-- 2. Private helpers --------------------------------------------------------------------------------------------------------------------------
-- close sessions that stopped sending heartbeats (3 minutes). The check-out time is the last time the student was seen.
create function private.event_close_stale(p_event uuid) returns void
language sql security definer set search_path = '' as $$
  update public.event_attendance set check_out_at = greatest(check_in_at, last_seen_at), check_out_reason = 'stale'
   where event_id = p_event and check_out_at is null and last_seen_at < now() - interval '3 minutes';
$$;

create function private.event_online_count(p_event uuid) returns int
language sql stable security definer set search_path = '' as $$
  select count(*)::int from public.event_attendance where event_id = p_event and check_out_at is null and last_seen_at >= now() - interval '3 minutes';
$$;

-- what the student sees about their own participation
create function private.event_participation(e public.events, p_uid uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare r public.event_registrations; a public.event_attendance; v_online int := private.event_online_count(e.id);
begin
  select * into r from public.event_registrations where event_id = e.id and student_id = p_uid;
  select * into a from public.event_attendance where event_id = e.id and student_id = p_uid and check_out_at is null and last_seen_at >= now() - interval '3 minutes';
  return jsonb_build_object(
    'registered', coalesce(r.status = 'registered', false), 'blocked', coalesce(r.status = 'removed', false),
    'checked_in', a.id is not null, 'check_in_at', a.check_in_at,
    'online_count', v_online, 'participant_cap', e.participant_cap, 'full', v_online >= e.participant_cap,
    'can_register', e.status in ('scheduled', 'live') and r.status is null,
    'can_join', e.status = 'live' and coalesce(r.status, 'registered') <> 'removed',
    'server_time', now());
end $$;

-- who may join the realtime channel of an event? (used by the realtime.messages policy below)
create function public.event_rt_allowed(p_topic text) returns boolean
language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); v_event uuid;
begin
  if v_uid is null or p_topic is null or p_topic !~ '^event:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then return false; end if;
  v_event := substr(p_topic, 7)::uuid;
  if public.is_admin() then return exists (select 1 from public.events where id = v_event); end if;
  return exists (select 1 from public.event_attendance a join public.events e on e.id = a.event_id
                  where a.event_id = v_event and a.student_id = v_uid and a.check_out_at is null and e.status = 'live'
                    and not exists (select 1 from public.event_registrations r where r.event_id = v_event and r.student_id = v_uid and r.status = 'removed'));
end $$;

-- 3. Trigger: ending or cancelling an event closes every open session and records the attendance summary -------------------------------------
create function private.event_close_attendance() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_att int; v_reg int; v_peak int; v_minutes numeric;
begin
  if new.status in ('ended', 'cancelled') and old.status is distinct from new.status then
    update public.event_attendance set check_out_at = greatest(check_in_at, least(now(), last_seen_at + interval '3 minutes')), check_out_reason = 'ended'
     where event_id = new.id and check_out_at is null;
    if new.status = 'ended' then
      select count(distinct student_id) into v_att from public.event_attendance where event_id = new.id;
      select count(*) into v_reg from public.event_registrations where event_id = new.id and status = 'registered';
      select coalesce(max(c), 0) into v_peak from (select sum(d) over (order by t, d) c from (
        select check_in_at t, 1 d from public.event_attendance where event_id = new.id
        union all select check_out_at, -1 from public.event_attendance where event_id = new.id and check_out_at is not null) x) y;
      select coalesce(round(avg(m), 1), 0) into v_minutes from (select sum(extract(epoch from (check_out_at - check_in_at)) / 60) m
        from public.event_attendance where event_id = new.id group by student_id) z;
      perform private.event_audit('attendance_summary', new.id, jsonb_build_object('attended', v_att, 'registered', v_reg, 'peak_online', v_peak, 'average_minutes', v_minutes));
    end if;
  end if;
  return null;
end $$;
create trigger events_close_attendance after update of status on public.events for each row execute function private.event_close_attendance();

revoke all on function private.event_close_stale(uuid), private.event_online_count(uuid), private.event_participation(public.events, uuid), private.event_close_attendance() from public, anon, authenticated;

-- 4. Student functions ------------------------------------------------------------------------------------------------------------------------
create function private.event_for_student(p_event uuid, p_lock boolean default false) returns public.events
language plpgsql security definer set search_path = '' as $$
declare e public.events; v_uid uuid := (select auth.uid());
begin
  if not public.is_active_student() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if p_lock then select * into e from public.events where id = p_event for update; else select * into e from public.events where id = p_event; end if;
  -- an event the student may not see looks exactly like one that does not exist
  if not found or not private.event_eligible(e, v_uid) then raise exception 'event_not_found' using errcode = 'P0002'; end if;
  return e;
end $$;
revoke all on function private.event_for_student(uuid, boolean) from public, anon, authenticated;

create function public.my_event_participation(p_event uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare e public.events;
begin
  e := private.event_for_student(p_event);
  perform private.event_close_stale(p_event);
  return private.event_participation(e, (select auth.uid()));
end $$;

create function public.event_register(p_event uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare e public.events; v_uid uuid := (select auth.uid()); r public.event_registrations;
begin
  e := private.event_for_student(p_event, true);
  if e.status not in ('scheduled', 'live') then raise exception 'event_closed' using errcode = '55000'; end if;
  select * into r from public.event_registrations where event_id = p_event and student_id = v_uid;
  if found and r.status = 'removed' then raise exception 'registration_blocked' using errcode = '42501'; end if;
  if not found then insert into public.event_registrations (event_id, student_id) values (p_event, v_uid); end if;
  return private.event_participation(e, v_uid);
end $$;

create function public.event_unregister(p_event uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare e public.events; v_uid uuid := (select auth.uid()); r public.event_registrations;
begin
  e := private.event_for_student(p_event, true);
  if e.status not in ('scheduled', 'live') then raise exception 'event_closed' using errcode = '55000'; end if;
  select * into r from public.event_registrations where event_id = p_event and student_id = v_uid;
  if not found then return private.event_participation(e, v_uid); end if;
  if r.status = 'removed' then raise exception 'registration_blocked' using errcode = '42501'; end if;
  update public.event_attendance set check_out_at = now(), check_out_reason = 'left' where event_id = p_event and student_id = v_uid and check_out_at is null;
  delete from public.event_registrations where event_id = p_event and student_id = v_uid;
  return private.event_participation(e, v_uid);
end $$;

-- join the live room. Registers the student automatically if needed (unless an administrator removed them). The server enforces the cap.
create function public.event_check_in(p_event uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare e public.events; v_uid uuid := (select auth.uid()); r public.event_registrations; v_open int; v_has boolean;
begin
  e := private.event_for_student(p_event, true);             -- locks the event row: check-ins for one event are serialised, so the cap cannot be exceeded
  if e.status <> 'live' then raise exception 'event_not_live' using errcode = '55000'; end if;
  select * into r from public.event_registrations where event_id = p_event and student_id = v_uid;
  if found and r.status = 'removed' then raise exception 'registration_blocked' using errcode = '42501'; end if;
  perform private.event_close_stale(p_event);
  select exists (select 1 from public.event_attendance where event_id = p_event and student_id = v_uid and check_out_at is null) into v_has;
  if v_has then
    update public.event_attendance set last_seen_at = now() where event_id = p_event and student_id = v_uid and check_out_at is null;
  else
    select count(*) into v_open from public.event_attendance where event_id = p_event and check_out_at is null;
    if v_open >= e.participant_cap then raise exception 'event_full' using errcode = '53300'; end if;
    insert into public.event_registrations (event_id, student_id) values (p_event, v_uid) on conflict do nothing;
    insert into public.event_attendance (event_id, student_id) values (p_event, v_uid);
  end if;
  return private.event_participation(e, v_uid);
end $$;

create function public.event_heartbeat(p_event uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare e public.events; v_uid uuid := (select auth.uid()); v_n int;
begin
  e := private.event_for_student(p_event);
  if e.status <> 'live' then return jsonb_build_object('live', false, 'status', e.status); end if;
  update public.event_attendance set last_seen_at = now() where event_id = p_event and student_id = v_uid and check_out_at is null;
  get diagnostics v_n = row_count;
  if v_n = 0 then raise exception 'not_checked_in' using errcode = 'P0002'; end if;
  perform private.event_close_stale(p_event);
  return jsonb_build_object('live', true, 'status', e.status, 'online_count', private.event_online_count(p_event), 'participant_cap', e.participant_cap, 'chat_enabled', e.chat_enabled);
end $$;

create function public.event_check_out(p_event uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare e public.events; v_uid uuid := (select auth.uid());
begin
  e := private.event_for_student(p_event);
  update public.event_attendance set check_out_at = now(), check_out_reason = 'left' where event_id = p_event and student_id = v_uid and check_out_at is null;
  return private.event_participation(e, v_uid);
end $$;

-- 5. Administrator functions ------------------------------------------------------------------------------------------------------------------
create function public.admin_event_stats(p_event uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare e public.events; v_peak int; v_min numeric;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into e from public.events where id = p_event;
  if not found then raise exception 'event_not_found' using errcode = 'P0002'; end if;
  perform private.event_close_stale(p_event);
  select coalesce(max(c), 0) into v_peak from (select sum(d) over (order by t, d) c from (
    select check_in_at t, 1 d from public.event_attendance where event_id = p_event
    union all select coalesce(check_out_at, now()), -1 from public.event_attendance where event_id = p_event) x) y;
  select coalesce(round(avg(m), 1), 0) into v_min from (select sum(extract(epoch from (coalesce(check_out_at, last_seen_at) - check_in_at)) / 60) m
    from public.event_attendance where event_id = p_event group by student_id) z;
  return jsonb_build_object(
    'eligible', (select count(*) from public.profiles p where private.event_eligible(e, p.id)),
    'registered', (select count(*) from public.event_registrations where event_id = p_event and status = 'registered'),
    'removed', (select count(*) from public.event_registrations where event_id = p_event and status = 'removed'),
    'attended', (select count(distinct student_id) from public.event_attendance where event_id = p_event),
    'online', private.event_online_count(p_event), 'participant_cap', e.participant_cap, 'peak_online', v_peak, 'average_minutes', v_min,
    'status', e.status, 'chat_enabled', e.chat_enabled, 'server_time', now());
end $$;

-- participants with their attendance. filter: online | attended | not_attended | removed | registered
create function public.admin_event_participants(p_event uuid, p_search text default null, p_filter text default null, p_limit int default 300) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_s text := nullif(btrim(coalesce(p_search, '')), '');
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if not exists (select 1 from public.events where id = p_event) then raise exception 'event_not_found' using errcode = 'P0002'; end if;
  if p_filter is not null and p_filter not in ('online', 'attended', 'not_attended', 'removed', 'registered') then raise exception 'invalid_input' using errcode = '22023'; end if;
  perform private.event_close_stale(p_event);
  return coalesce((select jsonb_agg(to_jsonb(x) order by x.online desc, x.full_name) from (
    select p.id as student_id, p.full_name, p.email, r.status, r.registered_at, r.removed_at, r.removed_reason, (r.added_by is not null) as added_by_admin,
           exists (select 1 from public.event_attendance a where a.event_id = p_event and a.student_id = p.id and a.check_out_at is null) as online,
           (select count(*) from public.event_attendance a where a.event_id = p_event and a.student_id = p.id) as sessions,
           (select min(a.check_in_at) from public.event_attendance a where a.event_id = p_event and a.student_id = p.id) as first_check_in,
           (select max(coalesce(a.check_out_at, a.last_seen_at)) from public.event_attendance a where a.event_id = p_event and a.student_id = p.id) as last_seen,
           coalesce((select round(sum(extract(epoch from (coalesce(a.check_out_at, a.last_seen_at) - a.check_in_at)) / 60)::numeric, 1)
                       from public.event_attendance a where a.event_id = p_event and a.student_id = p.id), 0) as minutes
      from public.event_registrations r join public.profiles p on p.id = r.student_id
     where r.event_id = p_event
       and (v_s is null or p.full_name ilike '%' || v_s || '%' or p.email ilike '%' || v_s || '%')
       and (p_filter is null
            or (p_filter = 'registered' and r.status = 'registered')
            or (p_filter = 'removed' and r.status = 'removed')
            or (p_filter = 'online' and exists (select 1 from public.event_attendance a where a.event_id = p_event and a.student_id = p.id and a.check_out_at is null))
            or (p_filter = 'attended' and exists (select 1 from public.event_attendance a where a.event_id = p_event and a.student_id = p.id))
            or (p_filter = 'not_attended' and r.status = 'registered' and not exists (select 1 from public.event_attendance a where a.event_id = p_event and a.student_id = p.id)))
     order by p.full_name limit least(greatest(coalesce(p_limit, 300), 1), 1000)) x), '[]'::jsonb);
end $$;

-- add (or restore) a student to an event by e-mail. The student must be an active student who meets the event's restrictions.
create function public.admin_event_add_participant(p_event uuid, p_email text) returns void
language plpgsql security definer set search_path = '' as $$
declare e public.events; v_student uuid;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into e from public.events where id = p_event for update;
  if not found then raise exception 'event_not_found' using errcode = 'P0002'; end if;
  if e.status not in ('scheduled', 'live') then raise exception 'event_closed' using errcode = '55000'; end if;
  select id into v_student from public.profiles where lower(email) = lower(btrim(coalesce(p_email, '')));
  if not found then raise exception 'student_not_found' using errcode = 'P0002'; end if;
  if not private.event_eligible(e, v_student) then raise exception 'student_not_eligible' using errcode = '22023'; end if;
  insert into public.event_registrations (event_id, student_id, added_by) values (p_event, v_student, (select auth.uid()))
  on conflict (event_id, student_id) do update set status = 'registered', removed_at = null, removed_by = null, removed_reason = null, added_by = (select auth.uid());
  perform private.event_audit('participant_added', p_event, jsonb_build_object('student_id', v_student));
end $$;

create function public.admin_event_remove_participant(p_event uuid, p_student uuid, p_reason text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare e public.events; v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if v_reason is not null and char_length(v_reason) > 500 then raise exception 'invalid_input' using errcode = '22023'; end if;
  select * into e from public.events where id = p_event for update;
  if not found then raise exception 'event_not_found' using errcode = 'P0002'; end if;
  if e.status not in ('scheduled', 'live') then raise exception 'event_closed' using errcode = '55000'; end if;
  insert into public.event_registrations (event_id, student_id, status, removed_at, removed_by, removed_reason)
  select p_event, p.id, 'removed', now(), (select auth.uid()), v_reason from public.profiles p where p.id = p_student
  on conflict (event_id, student_id) do update set status = 'removed', removed_at = now(), removed_by = (select auth.uid()), removed_reason = v_reason;
  if not found then raise exception 'student_not_found' using errcode = 'P0002'; end if;
  update public.event_attendance set check_out_at = now(), check_out_reason = 'removed' where event_id = p_event and student_id = p_student and check_out_at is null;
  perform private.event_audit('participant_removed', p_event, jsonb_build_object('student_id', p_student, 'reason', v_reason));
end $$;

create function public.admin_event_check_out_participant(p_event uuid, p_student uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v_n int;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  update public.event_attendance set check_out_at = now(), check_out_reason = 'admin' where event_id = p_event and student_id = p_student and check_out_at is null;
  get diagnostics v_n = row_count;
  if v_n = 0 then raise exception 'not_checked_in' using errcode = 'P0002'; end if;
  perform private.event_audit('participant_checked_out', p_event, jsonb_build_object('student_id', p_student));
end $$;

-- 6. Grants -----------------------------------------------------------------------------------------------------------------------------------
revoke all on function public.event_rt_allowed(text), public.my_event_participation(uuid), public.event_register(uuid), public.event_unregister(uuid),
  public.event_check_in(uuid), public.event_heartbeat(uuid), public.event_check_out(uuid), public.admin_event_stats(uuid),
  public.admin_event_participants(uuid, text, text, int), public.admin_event_add_participant(uuid, text), public.admin_event_remove_participant(uuid, uuid, text),
  public.admin_event_check_out_participant(uuid, uuid) from public, anon, authenticated;
grant execute on function public.event_rt_allowed(text), public.my_event_participation(uuid), public.event_register(uuid), public.event_unregister(uuid),
  public.event_check_in(uuid), public.event_heartbeat(uuid), public.event_check_out(uuid), public.admin_event_stats(uuid),
  public.admin_event_participants(uuid, text, text, int), public.admin_event_add_participant(uuid, text), public.admin_event_remove_participant(uuid, uuid, text),
  public.admin_event_check_out_participant(uuid, uuid) to authenticated;

-- 7. Realtime channel authorisation (Supabase Realtime "private channels"). Guarded: skipped where the realtime schema does not exist. ----------
do $$
begin
  if to_regclass('realtime.messages') is not null and to_regprocedure('realtime.topic()') is not null then
    execute $p$create policy event_rt_receive on realtime.messages for select to authenticated
      using (extension in ('presence', 'broadcast') and public.event_rt_allowed((select realtime.topic())))$p$;
    -- clients may only publish Presence; Broadcast (chat) is sent by the database after the checks in E6, never by a client
    execute $p$create policy event_rt_presence_send on realtime.messages for insert to authenticated
      with check (extension = 'presence' and public.event_rt_allowed((select realtime.topic())))$p$;
  end if;
end $$;
