-- NursePoint Academy - EVENT CENTER, Stage E1 - migration 0023 (events foundation).
-- Adds ONLY new objects (tables events and event_audit_log, private helpers, public functions). No existing table, function, policy, trigger or data is
-- changed. Event certificates, awards, attendance, chat and feedback come in later stages (E2-E7) and are NOT part of this migration.
-- TEXT ONLY: nothing here relates to audio, video or recording. Requires 0001-0022. Rollback: supabase/rollback/0023_rollback.sql.
--
-- Security model (same as examinations): students have NO direct table access; they read through functions that return only what they may see.
-- Administrators write only through SECURITY DEFINER functions that check public.is_admin(); every important action is written to event_audit_log.

-- 1. Tables -----------------------------------------------------------------------------------------------------------------------------------
create table public.events (
  id                 uuid primary key default gen_random_uuid(),
  title              text not null,
  description        text not null default '',
  starts_at          timestamptz not null,
  expected_end_at    timestamptz,
  banner_theme       text not null default 'navy',
  status             text not null default 'scheduled',
  -- who may take part (all null = every active student)
  department_id      uuid references public.departments (id) on delete restrict,
  programme_id       uuid,
  level_id           uuid,
  -- primary host (nominated administrator)
  host_id            uuid references public.admins (id) on delete set null,
  -- settings used by later stages (stored now so the foundation is complete; nothing reads them yet except the screens)
  chat_enabled       boolean not null default false,
  participant_cap    int not null default 150,
  chat_retention_days int not null default 90,
  -- lifecycle
  started_at         timestamptz,
  ended_at           timestamptz,
  cancelled_at       timestamptz,
  cancel_reason      text,
  -- history (what students may see after the event)
  history_published  boolean not null default false,
  history_note       text,
  created_by         uuid references public.admins (id) on delete set null,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  constraint ev_title_len     check (char_length(btrim(title)) between 3 and 150),
  constraint ev_desc_len      check (char_length(description) <= 4000),
  constraint ev_note_len      check (history_note is null or char_length(history_note) <= 2000),
  constraint ev_status        check (status in ('scheduled', 'live', 'ended', 'cancelled')),
  constraint ev_theme         check (banner_theme in ('navy', 'gold', 'emerald', 'royal')),
  constraint ev_end_after     check (expected_end_at is null or expected_end_at > starts_at),
  constraint ev_cap           check (participant_cap between 1 and 200),
  constraint ev_retention     check (chat_retention_days between 1 and 365),
  constraint ev_restrict_prog check (programme_id is null or department_id is not null),
  constraint ev_restrict_lvl  check (level_id is null or programme_id is not null),
  constraint ev_live_started  check (status <> 'live' or (started_at is not null and ended_at is null)),
  constraint ev_ended_times   check (status <> 'ended' or (started_at is not null and ended_at is not null and ended_at >= started_at)),
  constraint ev_cancel_fields check (status <> 'cancelled' or (cancelled_at is not null and cancel_reason is not null)),
  constraint ev_history_ended check (not history_published or status = 'ended'),
  constraint ev_programme_fk  foreign key (programme_id, department_id) references public.programmes (id, department_id),
  constraint ev_level_fk      foreign key (level_id, programme_id) references public.academic_levels (id, programme_id)
);
create index events_status_start_idx on public.events (status, starts_at);
create index events_history_idx      on public.events (history_published, ended_at desc);

create table public.event_audit_log (
  id         bigint generated always as identity primary key,
  admin_id   uuid references auth.users (id) on delete set null,
  action     text not null,
  event_id   uuid references public.events (id) on delete set null,
  detail     jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
create index event_audit_event_idx on public.event_audit_log (event_id, created_at desc);

alter table public.events          enable row level security;
alter table public.event_audit_log enable row level security;
revoke all on public.events, public.event_audit_log from public, anon, authenticated;
grant select on public.events, public.event_audit_log to authenticated;   -- RLS below: administrators only
create policy events_admin_select      on public.events          for select to authenticated using (public.is_admin());
create policy event_audit_admin_select on public.event_audit_log for select to authenticated using (public.is_admin());
-- (no INSERT / UPDATE / DELETE grant and no such policy: every change goes through the functions below)

-- 2. Private helpers ----------------------------------------------------------------------------------------------------------------------
create function private.event_audit(p_action text, p_event uuid, p_detail jsonb) returns void
language sql set search_path = '' as $$
  insert into public.event_audit_log (admin_id, action, event_id, detail) values ((select auth.uid()), p_action, p_event, coalesce(p_detail, '{}'::jsonb));
$$;

-- may this student take part? (active student, and matches every restriction that is set)
create function private.event_eligible(e public.events, p_uid uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((
    select p.account_status = 'active'
       and (e.department_id is null or e.department_id = p.department_id)
       and (e.programme_id  is null or e.programme_id  = p.programme_id)
       and (e.level_id      is null or e.level_id      = p.level_id)
    from public.profiles p where p.id = p_uid), false);
$$;

create function private.event_json(e public.events, p_admin boolean) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'id', e.id, 'title', e.title, 'description', e.description, 'starts_at', e.starts_at, 'expected_end_at', e.expected_end_at,
    'banner_theme', e.banner_theme, 'status', e.status, 'started_at', e.started_at, 'ended_at', e.ended_at,
    'host_name', (select a.full_name from public.admins a where a.id = e.host_id),
    'department_id', e.department_id, 'programme_id', e.programme_id, 'level_id', e.level_id,
    'department_name', (select d.name from public.departments d where d.id = e.department_id),
    'programme_name', (select g.name from public.programmes g where g.id = e.programme_id),
    'level_name', (select l.name from public.academic_levels l where l.id = e.level_id),
    'participant_cap', e.participant_cap, 'chat_enabled', e.chat_enabled)
  || case when p_admin then jsonb_build_object(
      'host_id', e.host_id, 'created_by', e.created_by, 'created_by_name', (select a.full_name from public.admins a where a.id = e.created_by),
      'chat_retention_days', e.chat_retention_days, 'cancelled_at', e.cancelled_at, 'cancel_reason', e.cancel_reason,
      'history_published', e.history_published, 'history_note', e.history_note, 'updated_at', e.updated_at,
      'eligible_count', (select count(*) from public.profiles p where p.account_status = 'active'
                          and (e.department_id is null or e.department_id = p.department_id)
                          and (e.programme_id is null or e.programme_id = p.programme_id)
                          and (e.level_id is null or e.level_id = p.level_id)))
     else case when e.status = 'cancelled' then jsonb_build_object('cancelled_at', e.cancelled_at)
               when e.status = 'ended' then jsonb_build_object('history_note', e.history_note) else '{}'::jsonb end end;
$$;
revoke all on function private.event_audit(text, uuid, jsonb), private.event_eligible(public.events, uuid), private.event_json(public.events, boolean) from public, anon, authenticated;

-- 3. Administrator functions ------------------------------------------------------------------------------------------------------------
-- create or update. Scheduled: everything can change. Live: only description, expected end, host and chat setting. Ended or cancelled: nothing.
create function public.admin_save_event(p jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_id uuid := nullif(p ->> 'id', '')::uuid;
  e public.events;
  v_title text; v_desc text; v_start timestamptz; v_end timestamptz; v_theme text; v_dep uuid; v_prog uuid; v_lvl uuid; v_host uuid; v_chat boolean; v_cap int; v_ret int;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if p is null or jsonb_typeof(p) <> 'object' then raise exception 'invalid_input' using errcode = '22023'; end if;
  if v_id is not null then
    select * into e from public.events where id = v_id for update;
    if not found then raise exception 'event_not_found' using errcode = 'P0002'; end if;
    if e.status in ('ended', 'cancelled') then raise exception 'event_not_editable' using errcode = '55000'; end if;
  end if;
  -- values: the stored value unless the request supplies the key (an explicit null clears a restriction)
  v_title := case when p ? 'title' then btrim(p ->> 'title') else e.title end;
  v_desc  := case when p ? 'description' then coalesce(p ->> 'description', '') else coalesce(e.description, '') end;
  v_start := case when p ? 'starts_at' then (p ->> 'starts_at')::timestamptz else e.starts_at end;
  v_end   := case when p ? 'expected_end_at' then nullif(p ->> 'expected_end_at', '')::timestamptz else e.expected_end_at end;
  v_theme := case when p ? 'banner_theme' then p ->> 'banner_theme' else coalesce(e.banner_theme, 'navy') end;
  v_dep   := case when p ? 'department_id' then nullif(p ->> 'department_id', '')::uuid else e.department_id end;
  v_prog  := case when p ? 'programme_id' then nullif(p ->> 'programme_id', '')::uuid else e.programme_id end;
  v_lvl   := case when p ? 'level_id' then nullif(p ->> 'level_id', '')::uuid else e.level_id end;
  v_host  := case when p ? 'host_id' then nullif(p ->> 'host_id', '')::uuid else coalesce(e.host_id, (select auth.uid())) end;
  v_chat  := case when p ? 'chat_enabled' then (p ->> 'chat_enabled')::boolean else coalesce(e.chat_enabled, false) end;
  v_cap   := case when p ? 'participant_cap' then (p ->> 'participant_cap')::int else coalesce(e.participant_cap, 150) end;
  v_ret   := case when p ? 'chat_retention_days' then (p ->> 'chat_retention_days')::int else coalesce(e.chat_retention_days, 90) end;
  if v_start is null then raise exception 'ev_start_required' using errcode = '22023'; end if;
  if v_host is not null and not exists (select 1 from public.admins a where a.id = v_host and a.is_active) then raise exception 'invalid_host' using errcode = '22023'; end if;
  if v_prog is not null and not exists (select 1 from public.programmes g where g.id = v_prog and g.department_id is not distinct from v_dep) then raise exception 'invalid_restriction' using errcode = '22023'; end if;
  if v_lvl is not null and not exists (select 1 from public.academic_levels l where l.id = v_lvl and l.programme_id is not distinct from v_prog) then raise exception 'invalid_restriction' using errcode = '22023'; end if;
  if e.id is not null and e.status = 'live' then
    -- a live event keeps its title, time and restrictions; only these may change
    v_title := e.title; v_start := e.starts_at; v_theme := e.banner_theme; v_dep := e.department_id; v_prog := e.programme_id; v_lvl := e.level_id;
  end if;
  if e.id is null then
    insert into public.events (title, description, starts_at, expected_end_at, banner_theme, department_id, programme_id, level_id, host_id, chat_enabled, participant_cap, chat_retention_days, created_by)
    values (v_title, v_desc, v_start, v_end, v_theme, v_dep, v_prog, v_lvl, v_host, v_chat, v_cap, v_ret, (select auth.uid())) returning id into v_id;
    perform private.event_audit('event_created', v_id, jsonb_build_object('title', v_title, 'starts_at', v_start));
  else
    update public.events set title = v_title, description = v_desc, starts_at = v_start, expected_end_at = v_end, banner_theme = v_theme,
           department_id = v_dep, programme_id = v_prog, level_id = v_lvl, host_id = v_host, chat_enabled = v_chat,
           participant_cap = v_cap, chat_retention_days = v_ret, updated_at = now()
     where id = e.id;
    perform private.event_audit('event_updated', e.id, jsonb_build_object('title', v_title, 'status', e.status,
      'changed', (select coalesce(jsonb_agg(k), '[]'::jsonb) from jsonb_object_keys(p) k where k <> 'id')));
    v_id := e.id;
  end if;
  return v_id;
end $$;

-- nominate the primary host (the event creator or any active administrator may do this; the nominee must be an active administrator)
create function public.admin_set_event_host(p_event uuid, p_host uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare e public.events;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into e from public.events where id = p_event for update;
  if not found then raise exception 'event_not_found' using errcode = 'P0002'; end if;
  if e.status in ('ended', 'cancelled') then raise exception 'event_not_editable' using errcode = '55000'; end if;
  if p_host is null or not exists (select 1 from public.admins a where a.id = p_host and a.is_active) then raise exception 'invalid_host' using errcode = '22023'; end if;
  update public.events set host_id = p_host, updated_at = now() where id = p_event;
  perform private.event_audit('event_host_set', p_event, jsonb_build_object('previous_host', e.host_id, 'host', p_host));
end $$;

create function public.admin_start_event(p_event uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare e public.events;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into e from public.events where id = p_event for update;
  if not found then raise exception 'event_not_found' using errcode = 'P0002'; end if;
  if e.status <> 'scheduled' then raise exception 'event_bad_state' using errcode = '55000'; end if;
  update public.events set status = 'live', started_at = now(), updated_at = now() where id = p_event;
  perform private.event_audit('event_started', p_event, jsonb_build_object('scheduled_for', e.starts_at));
end $$;

create function public.admin_end_event(p_event uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare e public.events;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into e from public.events where id = p_event for update;
  if not found then raise exception 'event_not_found' using errcode = 'P0002'; end if;
  if e.status <> 'live' then raise exception 'event_bad_state' using errcode = '55000'; end if;
  update public.events set status = 'ended', ended_at = now(), chat_enabled = false, updated_at = now() where id = p_event;
  perform private.event_audit('event_ended', p_event, '{}'::jsonb);
end $$;

create function public.admin_cancel_event(p_event uuid, p_reason text) returns void
language plpgsql security definer set search_path = '' as $$
declare e public.events; v_reason text := btrim(coalesce(p_reason, ''));
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if char_length(v_reason) < 5 or char_length(v_reason) > 500 then raise exception 'reason_required' using errcode = '22023'; end if;
  select * into e from public.events where id = p_event for update;
  if not found then raise exception 'event_not_found' using errcode = 'P0002'; end if;
  if e.status <> 'scheduled' then raise exception 'event_bad_state' using errcode = '55000'; end if;   -- a live event must be ended, not cancelled
  update public.events set status = 'cancelled', cancelled_at = now(), cancel_reason = v_reason, chat_enabled = false, updated_at = now() where id = p_event;
  perform private.event_audit('event_cancelled', p_event, jsonb_build_object('reason', v_reason));
end $$;

-- what students may see after the event (history foundation): publish or hide, with an approved summary note
create function public.admin_set_event_history(p_event uuid, p_published boolean, p_note text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare e public.events; v_note text := nullif(btrim(coalesce(p_note, '')), '');
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if v_note is not null and char_length(v_note) > 2000 then raise exception 'ev_note_len' using errcode = '22023'; end if;
  select * into e from public.events where id = p_event for update;
  if not found then raise exception 'event_not_found' using errcode = 'P0002'; end if;
  if e.status <> 'ended' then raise exception 'event_not_ended' using errcode = '55000'; end if;
  update public.events set history_published = coalesce(p_published, false), history_note = v_note, updated_at = now() where id = p_event;
  perform private.event_audit(case when coalesce(p_published, false) then 'history_published' else 'history_hidden' end, p_event, '{}'::jsonb);
end $$;

create function public.admin_events(p_status text default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if p_status is not null and p_status not in ('scheduled', 'live', 'ended', 'cancelled') then raise exception 'invalid_input' using errcode = '22023'; end if;
  return coalesce((select jsonb_agg(private.event_json(e, true) order by case e.status when 'live' then 0 when 'scheduled' then 1 else 2 end,
                   case when e.status in ('live', 'scheduled') then e.starts_at end asc, e.starts_at desc)
                   from public.events e where p_status is null or e.status = p_status), '[]'::jsonb);
end $$;

create function public.admin_event_overview() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  return jsonb_build_object(
    'scheduled', (select count(*) from public.events where status = 'scheduled'),
    'live', (select count(*) from public.events where status = 'live'),
    'ended', (select count(*) from public.events where status = 'ended'),
    'cancelled', (select count(*) from public.events where status = 'cancelled'),
    'active_students', (select count(*) from public.profiles where account_status = 'active'));
end $$;

create function public.admin_event_hosts() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'full_name', a.full_name) order by a.full_name) from public.admins a where a.is_active), '[]'::jsonb);
end $$;

create function public.admin_event_audit(p_event uuid default null, p_limit int default 100) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(x order by x.created_at desc) from (
    select l.id, l.action, l.event_id, l.detail, l.created_at, (select a.full_name from public.admins a where a.id = l.admin_id) as admin_name,
           (select e.title from public.events e where e.id = l.event_id) as event_title
      from public.event_audit_log l where p_event is null or l.event_id = p_event order by l.created_at desc, l.id desc limit least(greatest(coalesce(p_limit, 100), 1), 500)) x), '[]'::jsonb);
end $$;

-- 4. Student functions (see only events they may take part in; nothing private) ---------------------------------------------------------
create function public.my_events() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid());
begin
  if not public.is_active_student() then raise exception 'not_authorized' using errcode = '42501'; end if;
  return jsonb_build_object(
    'live', coalesce((select jsonb_agg(private.event_json(e, false) order by e.started_at desc) from public.events e where e.status = 'live' and private.event_eligible(e, v_uid)), '[]'::jsonb),
    'upcoming', coalesce((select jsonb_agg(private.event_json(e, false) order by e.starts_at) from public.events e where e.status = 'scheduled' and private.event_eligible(e, v_uid)), '[]'::jsonb),
    'cancelled', coalesce((select jsonb_agg(private.event_json(e, false) order by e.cancelled_at desc) from public.events e
                            where e.status = 'cancelled' and e.cancelled_at > now() - interval '30 days' and private.event_eligible(e, v_uid)), '[]'::jsonb),
    'server_time', now());
end $$;

create function public.my_event(p_event uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); e public.events;
begin
  if not public.is_active_student() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into e from public.events where id = p_event;
  -- an event the student may not see looks exactly like one that does not exist; an ended event is visible only once history is published
  if not found or not private.event_eligible(e, v_uid) or (e.status = 'ended' and not e.history_published) then raise exception 'event_not_found' using errcode = 'P0002'; end if;
  return private.event_json(e, false) || jsonb_build_object('server_time', now());
end $$;

create function public.event_history() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid());
begin
  if not public.is_active_student() then raise exception 'not_authorized' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(private.event_json(e, false) order by e.ended_at desc) from public.events e
                    where e.status = 'ended' and e.history_published and private.event_eligible(e, v_uid)), '[]'::jsonb);
end $$;

-- 5. Grants -----------------------------------------------------------------------------------------------------------------------------------
revoke all on function public.admin_save_event(jsonb), public.admin_set_event_host(uuid, uuid), public.admin_start_event(uuid), public.admin_end_event(uuid),
  public.admin_cancel_event(uuid, text), public.admin_set_event_history(uuid, boolean, text), public.admin_events(text), public.admin_event_overview(),
  public.admin_event_hosts(), public.admin_event_audit(uuid, int), public.my_events(), public.my_event(uuid), public.event_history() from public, anon, authenticated;
grant execute on function public.admin_save_event(jsonb), public.admin_set_event_host(uuid, uuid), public.admin_start_event(uuid), public.admin_end_event(uuid),
  public.admin_cancel_event(uuid, text), public.admin_set_event_history(uuid, boolean, text), public.admin_events(text), public.admin_event_overview(),
  public.admin_event_hosts(), public.admin_event_audit(uuid, int), public.my_events(), public.my_event(uuid), public.event_history() to authenticated;
