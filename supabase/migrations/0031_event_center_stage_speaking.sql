-- NursePoint Academy - EVENT CENTER REDESIGN - migration 0031 (NOT applied to production; local branch only). ADDITIVE ONLY: new tables and functions.
-- Requires 0001-0030. Rollback: supabase/rollback/0031_rollback.sql. No existing table, function, policy or grant is changed. CBT, bookstore, payments untouched.
--
-- 1. event_notifications        in-app notifications (the project had no in-app notification table; this one is event-scoped, e-mail is NOT used)
-- 2. Shared live presentation   event_stage_items (queue) + event_stage (database-authoritative "what is on screen now") + event_reactions
-- 3. Timed speaking sessions    event_speaking_slots + event_speaker_messages; the timer and the write permission are decided by the database clock
-- Every table: RLS on, no direct grants. All reads and writes go through SECURITY DEFINER functions with a fixed search_path.

-- 1. notifications -------------------------------------------------------------------------------------------------------------------------------
create table public.event_notifications (
  id           bigint generated always as identity primary key,
  recipient_id uuid not null references auth.users (id) on delete cascade,
  event_id     uuid references public.events (id) on delete cascade,
  kind         text not null,
  title        text not null,
  body         text not null,
  action_label text,
  action_url   text,
  created_at   timestamptz not null default now(),
  read_at      timestamptz,
  constraint evn_kind check (kind in ('certificate', 'award', 'speaking_invite', 'speaking_cancelled', 'speaking_finished', 'speaking_expired', 'event'))
);
create index event_notifications_recipient_idx on public.event_notifications (recipient_id, created_at desc);
alter table public.event_notifications enable row level security;
revoke all on public.event_notifications from public, anon, authenticated;

create function private.event_notify(p_recipient uuid, p_event uuid, p_kind text, p_title text, p_body text, p_label text default null, p_url text default null) returns void
language sql security definer set search_path = '' as $$
  insert into public.event_notifications (recipient_id, event_id, kind, title, body, action_label, action_url) values (p_recipient, p_event, p_kind, left(p_title, 150), left(p_body, 600), p_label, p_url);
$$;
create function private.event_notify_admins(p_event uuid, p_kind text, p_title text, p_body text) returns void
language sql security definer set search_path = '' as $$
  insert into public.event_notifications (recipient_id, event_id, kind, title, body)
  select a.id, p_event, p_kind, left(p_title, 150), left(p_body, 600) from public.admins a where a.is_active;
$$;
revoke all on function private.event_notify(uuid, uuid, text, text, text, text, text), private.event_notify_admins(uuid, text, text, text) from public, anon, authenticated;

create function public.my_event_notifications(p_limit int default 40) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid());
begin
  if not (public.is_active_student() or public.is_admin()) then raise exception 'not_authorized' using errcode = '42501'; end if;
  return jsonb_build_object('unread', (select count(*) from public.event_notifications where recipient_id = v_uid and read_at is null),
    'items', coalesce((select jsonb_agg(jsonb_build_object('id', n.id, 'event_id', n.event_id, 'kind', n.kind, 'title', n.title, 'body', n.body, 'action_label', n.action_label, 'action_url', n.action_url,
              'created_at', n.created_at, 'read', n.read_at is not null) order by n.created_at desc)
        from (select * from public.event_notifications where recipient_id = v_uid order by created_at desc limit least(greatest(coalesce(p_limit, 40), 1), 100)) n), '[]'::jsonb));
end $$;
create function public.event_notifications_mark_read(p_ids bigint[] default null) returns void
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid());
begin
  if not (public.is_active_student() or public.is_admin()) then raise exception 'not_authorized' using errcode = '42501'; end if;
  update public.event_notifications set read_at = now() where recipient_id = v_uid and read_at is null and (p_ids is null or id = any (p_ids));
end $$;

-- 2. presentation stage ------------------------------------------------------------------------------------------------------------------------
create table public.event_stage_items (
  id             uuid primary key default gen_random_uuid(),
  event_id       uuid not null references public.events (id) on delete cascade,
  position       int not null,
  kind           text not null,
  title          text not null,
  body           text,
  certificate_id uuid references public.event_certificates (id) on delete restrict,
  award_id       uuid references public.event_awards (id) on delete restrict,
  status         text not null default 'queued',
  presented_at   timestamptz,
  created_by     uuid references auth.users (id) on delete set null,
  created_at     timestamptz not null default now(),
  constraint esi_kind   check (kind in ('announcement', 'slide', 'award', 'certificate')),
  constraint esi_status check (status in ('queued', 'presented', 'skipped')),
  constraint esi_title  check (char_length(btrim(title)) between 1 and 150),
  constraint esi_body   check (body is null or char_length(body) <= 1000),
  constraint esi_ref    check ((kind = 'certificate') = (certificate_id is not null) and (kind = 'award') = (award_id is not null))
);
create index event_stage_items_idx on public.event_stage_items (event_id, position);
create unique index event_stage_items_cert_once on public.event_stage_items (event_id, certificate_id) where certificate_id is not null;
create unique index event_stage_items_award_once on public.event_stage_items (event_id, award_id) where award_id is not null;

create table public.event_stage (
  event_id        uuid primary key references public.events (id) on delete cascade,
  state           text not null default 'idle',
  current_item_id uuid references public.event_stage_items (id) on delete set null,
  version         bigint not null default 0,
  updated_at      timestamptz not null default now(),
  updated_by      uuid references auth.users (id) on delete set null,
  constraint est_state check (state in ('idle', 'live', 'paused', 'ended'))
);

create table public.event_reactions (
  id         bigint generated always as identity primary key,
  event_id   uuid not null references public.events (id) on delete cascade,
  item_id    uuid not null references public.event_stage_items (id) on delete cascade,
  student_id uuid not null references public.profiles (id) on delete cascade,
  kind       text not null,
  created_at timestamptz not null default now(),
  constraint evr_kind check (kind in ('like', 'love', 'applause'))
);
create index event_reactions_item_idx on public.event_reactions (item_id, kind);
create index event_reactions_student_idx on public.event_reactions (student_id, created_at desc);

-- 3. speaking ---------------------------------------------------------------------------------------------------------------------------------
create table public.event_speaking_slots (
  id                uuid primary key default gen_random_uuid(),
  event_id          uuid not null references public.events (id) on delete cascade,
  student_id        uuid not null references public.profiles (id) on delete cascade,
  position          int not null,
  duration_seconds  int not null,
  status            text not null default 'planned',
  invited_at        timestamptz,
  started_at        timestamptz,
  ends_at           timestamptz,
  remaining_seconds int,
  extended_seconds  int not null default 0,
  finished_at       timestamptz,
  created_by        uuid references auth.users (id) on delete set null,
  created_at        timestamptz not null default now(),
  constraint ess_dur    check (duration_seconds between 30 and 1800),
  constraint ess_ext    check (extended_seconds between 0 and 1800),
  constraint ess_status check (status in ('planned', 'invited', 'speaking', 'paused', 'completed', 'expired', 'skipped', 'cancelled'))
);
create index event_speaking_idx on public.event_speaking_slots (event_id, position);
create unique index event_speaking_one_active on public.event_speaking_slots (event_id) where status in ('speaking', 'paused');
create unique index event_speaking_student_open on public.event_speaking_slots (event_id, student_id) where status in ('planned', 'invited', 'speaking', 'paused');

create table public.event_speaker_messages (
  id         bigint generated always as identity primary key,
  event_id   uuid not null references public.events (id) on delete cascade,
  slot_id    uuid not null references public.event_speaking_slots (id) on delete cascade,
  student_id uuid not null references public.profiles (id) on delete cascade,
  body       text not null,
  created_at timestamptz not null default now(),
  constraint esm_body check (char_length(btrim(body)) between 1 and 500)
);
create index event_speaker_messages_idx on public.event_speaker_messages (event_id, id);

alter table public.event_stage_items enable row level security;
alter table public.event_stage enable row level security;
alter table public.event_reactions enable row level security;
alter table public.event_speaking_slots enable row level security;
alter table public.event_speaker_messages enable row level security;
revoke all on public.event_stage_items, public.event_stage, public.event_reactions, public.event_speaking_slots, public.event_speaker_messages from public, anon, authenticated;

-- helpers ---------------------------------------------------------------------------------------------------------------------------------------
create function private.stage_bump(p_event uuid, p_state text, p_item uuid) returns bigint
language plpgsql security definer set search_path = '' as $$
declare v bigint;
begin
  insert into public.event_stage (event_id, state, current_item_id, version, updated_by) values (p_event, p_state, p_item, 1, (select auth.uid()))
  on conflict (event_id) do update set state = excluded.state, current_item_id = excluded.current_item_id, version = public.event_stage.version + 1, updated_at = now(), updated_by = excluded.updated_by
  returning version into v;
  perform private.event_broadcast(p_event, 'stage', jsonb_build_object('version', v));
  return v;
end $$;

create function private.stage_item_json(i public.event_stage_items, p_uid uuid, p_admin boolean) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', i.id, 'position', i.position, 'kind', i.kind, 'title', i.title, 'body', i.body, 'status', i.status, 'presented_at', i.presented_at)
    || case when p_admin then jsonb_build_object('certificate_id', i.certificate_id, 'award_id', i.award_id) else '{}'::jsonb end
    || case when i.certificate_id is not null then jsonb_build_object('certificate', (
         select jsonb_build_object('certificate_no', c.certificate_no, 'student_name', c.student_name, 'event_title', c.event_title, 'event_date', c.event_date, 'achievement', c.achievement,
                  'position', c.position, 'approved_at', c.approved_at, 'status', c.status, 'verification_token', case when c.status = 'approved' then c.verification_token end,
                  'is_mine', c.student_id = p_uid, 'id', case when c.student_id = p_uid or p_admin then c.id end)
           from public.event_certificates c where c.id = i.certificate_id and (c.status = 'approved' or p_admin))) else '{}'::jsonb end
    || case when i.award_id is not null then jsonb_build_object('award', (
         select private.event_award_json(a, p_admin, p_uid) from public.event_awards a where a.id = i.award_id and (a.status = 'published' or p_admin))) else '{}'::jsonb end;
$$;

-- time-limited speakers: the database clock decides. Called by every function that reads or writes speaking state.
create function private.speaking_expire(p_event uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare s record; v_name text; v_title text;
begin
  for s in update public.event_speaking_slots set status = 'expired', finished_at = now(), remaining_seconds = 0
           where event_id = p_event and status = 'speaking' and ends_at <= now() returning id, student_id, position loop
    select full_name into v_name from public.profiles where id = s.student_id; select title into v_title from public.events where id = p_event;
    perform private.event_notify_admins(p_event, 'speaking_expired', 'Speaking time expired', coalesce(v_name, 'A student') || '''s speaking time has ended (' || coalesce(v_title, 'event') || ').');
    perform private.event_notify(s.student_id, p_event, 'speaking_expired', 'Your speaking time has ended', 'Writing is now closed. Thank you.');
    perform private.event_audit('speaking_expired', p_event, jsonb_build_object('slot_id', s.id, 'student_id', s.student_id));
    perform private.event_broadcast(p_event, 'speaker', jsonb_build_object('slot', s.id, 'status', 'expired'));
  end loop;
end $$;

create function private.slot_json(s public.event_speaking_slots, p_admin boolean) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', s.id, 'event_id', s.event_id, 'student_name', (select p.full_name from public.profiles p where p.id = s.student_id), 'position', s.position,
      'duration_seconds', s.duration_seconds + s.extended_seconds, 'status', s.status, 'invited_at', s.invited_at, 'started_at', s.started_at,
      'remaining_seconds', case s.status when 'speaking' then greatest(0, ceil(extract(epoch from (s.ends_at - now())))::int) when 'paused' then s.remaining_seconds else null end)
    || case when p_admin then jsonb_build_object('student_id', s.student_id, 'student_email', (select p.email from public.profiles p where p.id = s.student_id)) else '{}'::jsonb end;
$$;
revoke all on function private.stage_bump(uuid, text, uuid), private.stage_item_json(public.event_stage_items, uuid, boolean), private.speaking_expire(uuid), private.slot_json(public.event_speaking_slots, boolean) from public, anon, authenticated;

-- the state everybody sees (administrator and participants get the SAME stage; the administrator additionally sees ids)
create function private.stage_state(p_event uuid, p_uid uuid, p_admin boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare st public.event_stage; it public.event_stage_items; e public.events; v_cur public.event_speaking_slots; v_my public.event_speaking_slots; v_item jsonb := null; v_react jsonb;
begin
  perform private.speaking_expire(p_event);
  select * into e from public.events where id = p_event;
  select * into st from public.event_stage where event_id = p_event;
  if found and st.current_item_id is not null and st.state in ('live', 'paused') then
    select * into it from public.event_stage_items where id = st.current_item_id; v_item := private.stage_item_json(it, p_uid, p_admin);
    v_react := jsonb_build_object('like', (select count(*) from public.event_reactions where item_id = it.id and kind = 'like'), 'love', (select count(*) from public.event_reactions where item_id = it.id and kind = 'love'),
                'applause', (select count(*) from public.event_reactions where item_id = it.id and kind = 'applause'));
  end if;
  select * into v_cur from public.event_speaking_slots where event_id = p_event and status in ('speaking', 'paused');
  select * into v_my from public.event_speaking_slots where event_id = p_event and student_id = p_uid and status in ('invited', 'speaking', 'paused') order by position limit 1;
  return jsonb_build_object('event_status', e.status, 'chat_enabled', e.chat_enabled, 'server_time', now(),
    'stage', jsonb_build_object('state', coalesce(st.state, 'idle'), 'version', coalesce(st.version, 0), 'updated_at', st.updated_at),
    'item', v_item, 'reactions', coalesce(v_react, jsonb_build_object('like', 0, 'love', 0, 'applause', 0)),
    'speaking', jsonb_build_object(
      'current', case when v_cur.id is not null then private.slot_json(v_cur, p_admin) || jsonb_build_object('is_me', v_cur.student_id = p_uid) end,
      'next', (select private.slot_json(s, p_admin) from public.event_speaking_slots s where s.event_id = p_event and s.status = 'invited' order by s.position limit 1),
      'messages', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'author_name', m.author, 'body', m.body, 'created_at', m.created_at) order by m.id)
                   from (select x.id, x.body, x.created_at, (select p.full_name from public.profiles p where p.id = x.student_id) author from public.event_speaker_messages x
                          where x.event_id = p_event order by x.id desc limit 60) m), '[]'::jsonb)),
    'my_slot', case when v_my.id is not null then private.slot_json(v_my, false) end);
end $$;
revoke all on function private.stage_state(uuid, uuid, boolean) from public, anon, authenticated;

-- may this student see the stage of this event? (same rules as the Event Room)
create function private.stage_access(p_event uuid) returns public.events
language plpgsql security definer set search_path = '' as $$
declare e public.events; v_uid uuid := (select auth.uid());
begin
  e := private.event_for_student(p_event);
  if exists (select 1 from public.event_registrations r where r.event_id = p_event and r.student_id = v_uid and r.status = 'removed') then raise exception 'event_not_found' using errcode = 'P0002'; end if;
  if e.status = 'ended' and not e.history_published then raise exception 'event_not_found' using errcode = 'P0002'; end if;
  if e.status = 'live' and not exists (select 1 from public.event_registrations r where r.event_id = p_event and r.student_id = v_uid)
     and not exists (select 1 from public.event_attendance a where a.event_id = p_event and a.student_id = v_uid) then raise exception 'not_registered' using errcode = '42501'; end if;
  return e;
end $$;
revoke all on function private.stage_access(uuid) from public, anon, authenticated;

create function public.event_stage_state(p_event uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform private.stage_access(p_event);
  return private.stage_state(p_event, (select auth.uid()), false);
end $$;

create function public.admin_stage_state(p_event uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if not exists (select 1 from public.events where id = p_event) then raise exception 'event_not_found' using errcode = 'P0002'; end if;
  return private.stage_state(p_event, (select auth.uid()), true);
end $$;

-- administrator: queue --------------------------------------------------------------------------------------------------------------------------
create function public.admin_stage_queue(p_event uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(private.stage_item_json(i, (select auth.uid()), true) order by i.position) from public.event_stage_items i where i.event_id = p_event), '[]'::jsonb);
end $$;

create function public.admin_stage_add_item(p_event uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare e public.events; v_kind text := p ->> 'kind'; v_title text := btrim(coalesce(p ->> 'title', '')); v_body text := nullif(btrim(coalesce(p ->> 'body', '')), '');
        v_cert uuid := nullif(p ->> 'certificate_id', '')::uuid; v_award uuid := nullif(p ->> 'award_id', '')::uuid; v_id uuid; c public.event_certificates; a public.event_awards;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into e from public.events where id = p_event for update;
  if not found then raise exception 'event_not_found' using errcode = 'P0002'; end if;
  if e.status not in ('scheduled', 'live') then raise exception 'event_bad_state' using errcode = '55000'; end if;
  if v_kind not in ('announcement', 'slide', 'award', 'certificate') then raise exception 'invalid_input' using errcode = '22023'; end if;
  if v_kind = 'certificate' then
    select * into c from public.event_certificates where id = v_cert and event_id = p_event and status in ('draft', 'approved');
    if not found then raise exception 'certificate_not_found' using errcode = 'P0002'; end if;
    if v_title = '' then v_title := left(c.achievement || ' - ' || c.student_name, 150); end if; v_award := null;
  elsif v_kind = 'award' then
    select * into a from public.event_awards where id = v_award and event_id = p_event and status in ('draft', 'published');
    if not found then raise exception 'award_not_found' using errcode = 'P0002'; end if;
    if v_title = '' then v_title := left(a.title, 150); end if; v_cert := null;
  else v_cert := null; v_award := null; end if;
  if char_length(v_title) not between 1 and 150 or char_length(coalesce(v_body, '')) > 1000 then raise exception 'invalid_input' using errcode = '22023'; end if;
  if (select count(*) from public.event_stage_items where event_id = p_event) >= 200 then raise exception 'queue_full' using errcode = '53400'; end if;
  insert into public.event_stage_items (event_id, position, kind, title, body, certificate_id, award_id, created_by)
  values (p_event, coalesce((select max(position) from public.event_stage_items where event_id = p_event), 0) + 1, v_kind, v_title, v_body, v_cert, v_award, (select auth.uid())) returning id into v_id;
  perform private.event_audit('stage_item_added', p_event, jsonb_build_object('item_id', v_id, 'kind', v_kind));
  return v_id;
end $$;

create function public.admin_stage_delete_item(p_item uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare i public.event_stage_items;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into i from public.event_stage_items where id = p_item for update;
  if not found then raise exception 'item_not_found' using errcode = 'P0002'; end if;
  if exists (select 1 from public.event_stage where current_item_id = p_item and state in ('live', 'paused')) then raise exception 'item_on_stage' using errcode = '55000'; end if;
  delete from public.event_stage_items where id = p_item;
  perform private.event_audit('stage_item_removed', i.event_id, jsonb_build_object('item_id', p_item));
end $$;

create function public.admin_stage_move_item(p_item uuid, p_dir int) returns void
language plpgsql security definer set search_path = '' as $$
declare i public.event_stage_items; o public.event_stage_items;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into i from public.event_stage_items where id = p_item for update;
  if not found then raise exception 'item_not_found' using errcode = 'P0002'; end if;
  if p_dir < 0 then select * into o from public.event_stage_items where event_id = i.event_id and position < i.position order by position desc limit 1 for update;
  else select * into o from public.event_stage_items where event_id = i.event_id and position > i.position order by position limit 1 for update; end if;
  if not found then return; end if;
  update public.event_stage_items set position = -1 where id = i.id; update public.event_stage_items set position = i.position where id = o.id; update public.event_stage_items set position = o.position where id = i.id;
end $$;

create function public.admin_stage_preview(p_item uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare i public.event_stage_items;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into i from public.event_stage_items where id = p_item;
  if not found then raise exception 'item_not_found' using errcode = 'P0002'; end if;
  return private.stage_item_json(i, (select auth.uid()), true);
end $$;

-- certificates can be prepared BEFORE the event (the E5 function only allows live/ended events): this makes the draft with the same private maker and queues it
create function public.admin_stage_prepare_certificate(p_event uuid, p_student uuid, p_achievement text, p_exam uuid default null, p_title text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare e public.events; v_cert uuid; v_item uuid; v_ach text := regexp_replace(btrim(coalesce(p_achievement, '')), '\s+', ' ', 'g');
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into e from public.events where id = p_event for update;
  if not found then raise exception 'event_not_found' using errcode = 'P0002'; end if;
  if e.status not in ('scheduled', 'live') then raise exception 'event_bad_state' using errcode = '55000'; end if;
  if char_length(v_ach) not between 3 and 160 then raise exception 'invalid_input' using errcode = '22023'; end if;
  if not exists (select 1 from public.profiles where id = p_student and account_status = 'active') then raise exception 'student_not_found' using errcode = 'P0002'; end if;
  if not private.event_eligible(e, p_student) then raise exception 'student_not_eligible' using errcode = '22023'; end if;
  if p_exam is not null and not exists (select 1 from public.exams where id = p_exam) then raise exception 'exam_required' using errcode = '22023'; end if;
  v_cert := private.event_make_certificate(p_event, p_student, p_exam, v_ach, null, null);
  select id into v_item from public.event_stage_items where event_id = p_event and certificate_id = v_cert;
  if v_item is null then v_item := public.admin_stage_add_item(p_event, jsonb_build_object('kind', 'certificate', 'certificate_id', v_cert, 'title', p_title)); end if;
  perform private.event_audit('certificate_prepared_for_stage', p_event, jsonb_build_object('certificate_id', v_cert, 'student_id', p_student));
  return jsonb_build_object('certificate_id', v_cert, 'item_id', v_item);
end $$;

-- publishing: the one place an item reaches everybody's screen. A certificate or award item is officially published here (approved / published once, idempotent)
create function private.stage_present(p_item uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare i public.event_stage_items; e public.events; c public.event_certificates; a public.event_awards; v_exam text;
begin
  select * into i from public.event_stage_items where id = p_item for update;
  if not found then raise exception 'item_not_found' using errcode = 'P0002'; end if;
  select * into e from public.events where id = i.event_id for update;
  if e.status <> 'live' then raise exception 'event_not_live' using errcode = '55000'; end if;
  if i.kind = 'certificate' then
    select * into c from public.event_certificates where id = i.certificate_id for update;
    if c.status = 'revoked' then raise exception 'certificate_not_editable' using errcode = '55000'; end if;
    if c.status = 'draft' then
      perform public.admin_event_approve_certificates(i.event_id, array[c.id]);
      select coalesce(c.exam_title, c.achievement) into v_exam;
      perform private.event_notify(c.student_id, i.event_id, 'certificate', 'CONGRATULATIONS!',
        'You have been officially recognized for your outstanding performance in ' || v_exam || '. Your Event Certificate has been awarded and is now available in My Certificates.', 'VIEW MY CERTIFICATE', 'my-event-certificates.html');
    end if;
  elsif i.kind = 'award' then
    select * into a from public.event_awards where id = i.award_id for update;
    if a.status = 'revoked' then raise exception 'award_bad_state' using errcode = '55000'; end if;
    if a.status = 'draft' then
      perform public.admin_event_publish_awards(i.event_id, array[a.id]);
      perform private.event_notify(a.student_id, i.event_id, 'award', 'CONGRATULATIONS!', 'You have received an award: ' || a.title || '.', 'VIEW MY AWARDS', 'my-event-certificates.html');
    end if;
  end if;
  update public.event_stage_items set status = 'presented', presented_at = now() where id = i.id;
  perform private.stage_bump(i.event_id, 'live', i.id);
  perform private.event_audit('stage_item_published', i.event_id, jsonb_build_object('item_id', i.id, 'kind', i.kind));
  return jsonb_build_object('item_id', i.id);
end $$;
revoke all on function private.stage_present(uuid) from public, anon, authenticated;

create function public.admin_stage_publish(p_item uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  return private.stage_present(p_item);
end $$;

create function public.admin_stage_next(p_event uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare cur int; n public.event_stage_items;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select coalesce(i.position, 0) into cur from public.event_stage s left join public.event_stage_items i on i.id = s.current_item_id where s.event_id = p_event; cur := coalesce(cur, 0);
  select * into n from public.event_stage_items where event_id = p_event and position > cur and status <> 'skipped' order by position limit 1;
  if not found then raise exception 'queue_finished' using errcode = '55000'; end if;
  return private.stage_present(n.id);
end $$;

create function public.admin_stage_previous(p_event uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare cur int; n public.event_stage_items;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select i.position into cur from public.event_stage s join public.event_stage_items i on i.id = s.current_item_id where s.event_id = p_event;
  if cur is null then raise exception 'queue_finished' using errcode = '55000'; end if;
  select * into n from public.event_stage_items where event_id = p_event and position < cur and status <> 'skipped' order by position desc limit 1;
  if not found then raise exception 'queue_finished' using errcode = '55000'; end if;
  return private.stage_present(n.id);
end $$;

create function public.admin_stage_set_state(p_event uuid, p_action text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare st public.event_stage; v bigint;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into st from public.event_stage where event_id = p_event for update;
  if not found then raise exception 'event_bad_state' using errcode = '55000'; end if;
  if p_action = 'pause' and st.state = 'live' then v := private.stage_bump(p_event, 'paused', st.current_item_id);
  elsif p_action = 'resume' and st.state = 'paused' then v := private.stage_bump(p_event, 'live', st.current_item_id);
  elsif p_action = 'end' and st.state in ('live', 'paused') then v := private.stage_bump(p_event, 'ended', null);
  else raise exception 'event_bad_state' using errcode = '55000'; end if;
  perform private.event_audit('stage_' || p_action, p_event, '{}'::jsonb);
  return jsonb_build_object('version', v);
end $$;

-- reactions: participants only, only for the item that is on stage now, rate limited by the database
create function public.event_react(p_event uuid, p_kind text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); st public.event_stage; e public.events;
begin
  e := private.stage_access(p_event);
  if e.status <> 'live' then raise exception 'event_not_live' using errcode = '55000'; end if;
  if p_kind not in ('like', 'love', 'applause') then raise exception 'invalid_input' using errcode = '22023'; end if;
  select * into st from public.event_stage where event_id = p_event;
  if not found or st.state <> 'live' or st.current_item_id is null then raise exception 'nothing_on_stage' using errcode = '55000'; end if;
  perform pg_advisory_xact_lock(hashtextextended(v_uid::text || p_event::text, 7));
  if (select count(*) from public.event_reactions where student_id = v_uid and created_at > now() - interval '10 seconds') >= 8
     or (select count(*) from public.event_reactions where student_id = v_uid and item_id = st.current_item_id) >= 60 then raise exception 'rate_limited' using errcode = '54000'; end if;
  insert into public.event_reactions (event_id, item_id, student_id, kind) values (p_event, st.current_item_id, v_uid, p_kind);
  perform private.event_broadcast(p_event, 'reaction', jsonb_build_object('kind', p_kind));
  return jsonb_build_object('like', (select count(*) from public.event_reactions where item_id = st.current_item_id and kind = 'like'), 'love', (select count(*) from public.event_reactions where item_id = st.current_item_id and kind = 'love'),
    'applause', (select count(*) from public.event_reactions where item_id = st.current_item_id and kind = 'applause'));
end $$;

-- speaking: administrator -----------------------------------------------------------------------------------------------------------------------
create function public.admin_speaking_slots(p_event uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  perform private.speaking_expire(p_event);
  return coalesce((select jsonb_agg(private.slot_json(s, true) order by s.position) from public.event_speaking_slots s where s.event_id = p_event), '[]'::jsonb);
end $$;

-- p: [{"student_id": "...", "duration_seconds": 300}, ...] in speaking order. Replaces the PLANNED slots only; invited / speaking / finished slots are never touched.
create function public.admin_speaking_plan(p_event uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare e public.events; x jsonb; v_stu uuid; v_dur int; v_pos int; n int := 0;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into e from public.events where id = p_event for update;
  if not found then raise exception 'event_not_found' using errcode = 'P0002'; end if;
  if e.status not in ('scheduled', 'live') then raise exception 'event_bad_state' using errcode = '55000'; end if;
  if p is null or jsonb_typeof(p) <> 'array' or jsonb_array_length(p) > 50 then raise exception 'invalid_input' using errcode = '22023'; end if;
  delete from public.event_speaking_slots where event_id = p_event and status = 'planned';
  v_pos := coalesce((select max(position) from public.event_speaking_slots where event_id = p_event), 0);
  for x in select * from jsonb_array_elements(p) loop
    v_stu := (x ->> 'student_id')::uuid; v_dur := (x ->> 'duration_seconds')::int;
    if v_dur is null or v_dur not between 30 and 1800 then raise exception 'invalid_input' using errcode = '22023'; end if;
    if not private.event_eligible(e, v_stu) then raise exception 'student_not_eligible' using errcode = '22023'; end if;
    if exists (select 1 from public.event_speaking_slots where event_id = p_event and student_id = v_stu and status in ('invited', 'speaking', 'paused')) then raise exception 'duplicate_speaker' using errcode = '23505'; end if;
    v_pos := v_pos + 1; n := n + 1;
    insert into public.event_speaking_slots (event_id, student_id, position, duration_seconds, created_by) values (p_event, v_stu, v_pos, v_dur, (select auth.uid()));
  end loop;
  perform private.event_audit('speaking_planned', p_event, jsonb_build_object('speakers', n));
  return jsonb_build_object('planned', n);
end $$;

create function private.speaking_invite(p_slot uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare s public.event_speaking_slots; e public.events; v_order int;
begin
  select * into s from public.event_speaking_slots where id = p_slot for update;
  if not found then raise exception 'slot_not_found' using errcode = 'P0002'; end if;
  if s.status <> 'planned' then raise exception 'slot_bad_state' using errcode = '55000'; end if;
  select * into e from public.events where id = s.event_id;
  if e.status not in ('scheduled', 'live') then raise exception 'event_bad_state' using errcode = '55000'; end if;
  select count(*) into v_order from public.event_speaking_slots where event_id = s.event_id and position <= s.position and status not in ('cancelled', 'skipped');
  update public.event_speaking_slots set status = 'invited', invited_at = now() where id = s.id;
  perform private.event_notify(s.student_id, s.event_id, 'speaking_invite', 'You are invited to speak',
    'Speaking order: ' || v_order || '. Time allowed: ' || ((s.duration_seconds + 59) / 60) || ' min. Press START SPEAKING when you are ready: your timer begins only then. Write clearly and respectfully; only you can write while your time runs.',
    'START SPEAKING', 'event-details.html?id=' || s.event_id::text);
  perform private.event_audit('speaking_invited', s.event_id, jsonb_build_object('slot_id', s.id, 'student_id', s.student_id));
end $$;
revoke all on function private.speaking_invite(uuid) from public, anon, authenticated;

create function public.admin_speaking_invite(p_slot uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if; perform private.speaking_invite(p_slot); end $$;

create function public.admin_speaking_invite_next(p_event uuid) returns uuid
language plpgsql security definer set search_path = '' as $$
declare s uuid;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  perform private.speaking_expire(p_event);
  select id into s from public.event_speaking_slots where event_id = p_event and status = 'planned' order by position limit 1;
  if s is null then raise exception 'no_more_speakers' using errcode = '55000'; end if;
  perform private.speaking_invite(s); return s;
end $$;

create function public.admin_speaking_control(p_slot uuid, p_action text, p_seconds int default null) returns void
language plpgsql security definer set search_path = '' as $$
declare s public.event_speaking_slots; v_name text;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into s from public.event_speaking_slots where id = p_slot for update;
  if not found then raise exception 'slot_not_found' using errcode = 'P0002'; end if;
  perform private.speaking_expire(s.event_id); select * into s from public.event_speaking_slots where id = p_slot;
  if p_action = 'extend' then
    if s.status not in ('speaking', 'paused') or p_seconds is null or p_seconds not between 30 and 600 or s.extended_seconds + p_seconds > 1800 then raise exception 'slot_bad_state' using errcode = '55000'; end if;
    if s.status = 'speaking' then update public.event_speaking_slots set ends_at = ends_at + make_interval(secs => p_seconds), extended_seconds = extended_seconds + p_seconds where id = s.id;
    else update public.event_speaking_slots set remaining_seconds = remaining_seconds + p_seconds, extended_seconds = extended_seconds + p_seconds where id = s.id; end if;
  elsif p_action = 'pause' then
    if s.status <> 'speaking' then raise exception 'slot_bad_state' using errcode = '55000'; end if;
    update public.event_speaking_slots set status = 'paused', remaining_seconds = greatest(1, ceil(extract(epoch from (ends_at - now())))::int), ends_at = null where id = s.id;
  elsif p_action = 'resume' then
    if s.status <> 'paused' then raise exception 'slot_bad_state' using errcode = '55000'; end if;
    update public.event_speaking_slots set status = 'speaking', ends_at = now() + make_interval(secs => remaining_seconds), remaining_seconds = null where id = s.id;
  elsif p_action = 'skip' then
    if s.status not in ('planned', 'invited', 'speaking', 'paused') then raise exception 'slot_bad_state' using errcode = '55000'; end if;
    update public.event_speaking_slots set status = 'skipped', finished_at = now(), ends_at = null where id = s.id;
  elsif p_action = 'cancel' then
    if s.status not in ('planned', 'invited') then raise exception 'slot_bad_state' using errcode = '55000'; end if;
    update public.event_speaking_slots set status = 'cancelled', finished_at = now() where id = s.id;
    if s.status = 'invited' then perform private.event_notify(s.student_id, s.event_id, 'speaking_cancelled', 'Speaking invitation cancelled', 'Your speaking invitation for this event has been cancelled.'); end if;
  elsif p_action = 'end' then
    if s.status not in ('speaking', 'paused') then raise exception 'slot_bad_state' using errcode = '55000'; end if;
    update public.event_speaking_slots set status = 'completed', finished_at = now(), ends_at = null where id = s.id;
  else raise exception 'invalid_input' using errcode = '22023'; end if;
  perform private.event_audit('speaking_' || p_action, s.event_id, jsonb_build_object('slot_id', s.id, 'student_id', s.student_id, 'seconds', p_seconds));
  perform private.event_broadcast(s.event_id, 'speaker', jsonb_build_object('slot', s.id, 'action', p_action));
end $$;

-- speaking: the invited student --------------------------------------------------------------------------------------------------------------
create function public.my_speaking_invitations() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); r record;
begin
  if not public.is_active_student() then raise exception 'not_authorized' using errcode = '42501'; end if;
  for r in select distinct event_id from public.event_speaking_slots where student_id = v_uid and status in ('invited', 'speaking', 'paused') loop perform private.speaking_expire(r.event_id); end loop;
  return coalesce((select jsonb_agg(private.slot_json(s, false) || jsonb_build_object('event_title', (select e.title from public.events e where e.id = s.event_id), 'event_status', (select e.status from public.events e where e.id = s.event_id)) order by s.invited_at desc)
                     from public.event_speaking_slots s where s.student_id = v_uid and s.status in ('invited', 'speaking', 'paused', 'completed', 'expired')), '[]'::jsonb);
end $$;

create function public.speaking_start(p_slot uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); s public.event_speaking_slots; e public.events;
begin
  if not public.is_active_student() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into s from public.event_speaking_slots where id = p_slot and student_id = v_uid for update;
  if not found then raise exception 'slot_not_found' using errcode = 'P0002'; end if;
  perform private.speaking_expire(s.event_id);
  select * into s from public.event_speaking_slots where id = p_slot;
  select * into e from public.events where id = s.event_id;
  if e.status <> 'live' then raise exception 'event_not_live' using errcode = '55000'; end if;
  if s.status <> 'invited' then raise exception 'slot_bad_state' using errcode = '55000'; end if;
  if exists (select 1 from public.event_speaking_slots where event_id = s.event_id and status in ('speaking', 'paused')) then raise exception 'speaker_busy' using errcode = '55000'; end if;
  update public.event_speaking_slots set status = 'speaking', started_at = now(), ends_at = now() + make_interval(secs => duration_seconds) where id = s.id;
  perform private.event_audit('speaking_started', s.event_id, jsonb_build_object('slot_id', s.id, 'student_id', v_uid));
  perform private.event_broadcast(s.event_id, 'speaker', jsonb_build_object('slot', s.id, 'action', 'start'));
  return private.slot_json((select x from public.event_speaking_slots x where x.id = s.id), false);
end $$;

create function public.speaking_finish(p_slot uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); s public.event_speaking_slots; v_name text;
begin
  if not public.is_active_student() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into s from public.event_speaking_slots where id = p_slot and student_id = v_uid for update;
  if not found then raise exception 'slot_not_found' using errcode = 'P0002'; end if;
  perform private.speaking_expire(s.event_id); select * into s from public.event_speaking_slots where id = p_slot;
  if s.status not in ('speaking', 'paused') then raise exception 'slot_bad_state' using errcode = '55000'; end if;
  update public.event_speaking_slots set status = 'completed', finished_at = now(), ends_at = null where id = s.id;
  select full_name into v_name from public.profiles where id = v_uid;
  perform private.event_notify_admins(s.event_id, 'speaking_finished', 'Speaker finished', coalesce(v_name, 'A student') || ' has finished speaking. You can invite the next speaker.');
  perform private.event_audit('speaking_finished', s.event_id, jsonb_build_object('slot_id', s.id, 'student_id', v_uid));
  perform private.event_broadcast(s.event_id, 'speaker', jsonb_build_object('slot', s.id, 'action', 'finish'));
end $$;

-- the ONLY way to write during a speaking session: the database checks the slot, the owner and the clock on every message
create function public.speaking_submit(p_slot uuid, p_body text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); s public.event_speaking_slots; v_body text := btrim(coalesce(p_body, '')); v_id bigint;
begin
  if not public.is_active_student() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into s from public.event_speaking_slots where id = p_slot for update;
  if not found or s.student_id <> v_uid then raise exception 'not_your_turn' using errcode = '42501'; end if;
  perform private.speaking_expire(s.event_id); select * into s from public.event_speaking_slots where id = p_slot;
  if s.status = 'expired' then return jsonb_build_object('ok', false, 'error', 'speaking_time_expired');   -- returned (not raised) so that the expiry just recorded is committed
  end if;
  if s.status <> 'speaking' or s.ends_at <= now() then raise exception 'not_your_turn' using errcode = '42501'; end if;
  if (select status from public.events where id = s.event_id) <> 'live' then raise exception 'event_not_live' using errcode = '55000'; end if;
  if char_length(v_body) not between 1 and 500 then raise exception 'invalid_message' using errcode = '22023'; end if;
  if exists (select 1 from public.event_speaker_messages where slot_id = s.id and created_at > now() - interval '1 second') then raise exception 'rate_limited' using errcode = '54000'; end if;
  insert into public.event_speaker_messages (event_id, slot_id, student_id, body) values (s.event_id, s.id, v_uid, v_body) returning id into v_id;
  perform private.event_broadcast(s.event_id, 'speaker', jsonb_build_object('slot', s.id, 'action', 'message', 'id', v_id));
  return jsonb_build_object('ok', true, 'id', v_id, 'remaining_seconds', greatest(0, ceil(extract(epoch from (s.ends_at - now())))::int));
end $$;

-- student portal lists -----------------------------------------------------------------------------------------------------------------------
create function public.my_event_registrations() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid());
begin
  if not public.is_active_student() then raise exception 'not_authorized' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(private.event_json(e, false) || jsonb_build_object('registered_at', r.registered_at) order by e.starts_at)
                     from public.event_registrations r join public.events e on e.id = r.event_id
                    where r.student_id = v_uid and r.status <> 'removed' and e.status in ('scheduled', 'live') and private.event_eligible(e, v_uid)), '[]'::jsonb);
end $$;

create function public.my_event_attendance() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid());
begin
  if not public.is_active_student() then raise exception 'not_authorized' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('event_id', e.id, 'title', e.title, 'event_date', coalesce(e.started_at, e.starts_at), 'status', e.status,
            'minutes', round(x.mins)::int, 'first_check_in', x.first_in, 'history_published', e.history_published) order by x.first_in desc)
     from (select a.event_id, min(a.check_in_at) first_in, sum(extract(epoch from (coalesce(a.check_out_at, a.last_seen_at) - a.check_in_at)) / 60) mins
             from public.event_attendance a where a.student_id = v_uid group by a.event_id) x join public.events e on e.id = x.event_id
    where e.status in ('live', 'ended') and (e.status = 'live' or e.history_published)), '[]'::jsonb);
end $$;

-- administrator: a command-centre summary ----------------------------------------------------------------------------------------------------
create function public.admin_event_command_summary() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  return jsonb_build_object('total', (select count(*) from public.events), 'upcoming', (select count(*) from public.events where status = 'scheduled'),
    'live', (select count(*) from public.events where status = 'live'), 'completed', (select count(*) from public.events where status = 'ended'),
    'participants', (select count(distinct student_id) from public.event_attendance),
    'awards', (select count(*) from public.event_awards where status = 'published') + (select count(*) from public.event_certificates where status = 'approved'),
    'live_event', (select jsonb_build_object('id', e.id, 'title', e.title, 'started_at', e.started_at, 'online', (select count(*) from public.event_attendance a where a.event_id = e.id and a.check_out_at is null)) from public.events e where e.status = 'live' order by e.started_at desc limit 1));
end $$;

revoke all on function public.my_event_notifications(int), public.event_notifications_mark_read(bigint[]), public.event_stage_state(uuid), public.admin_stage_state(uuid), public.admin_stage_queue(uuid),
  public.admin_stage_add_item(uuid, jsonb), public.admin_stage_prepare_certificate(uuid, uuid, text, uuid, text), public.admin_stage_delete_item(uuid), public.admin_stage_move_item(uuid, int), public.admin_stage_preview(uuid), public.admin_stage_publish(uuid),
  public.admin_stage_next(uuid), public.admin_stage_previous(uuid), public.admin_stage_set_state(uuid, text), public.event_react(uuid, text), public.admin_speaking_slots(uuid),
  public.admin_speaking_plan(uuid, jsonb), public.admin_speaking_invite(uuid), public.admin_speaking_invite_next(uuid), public.admin_speaking_control(uuid, text, int),
  public.my_speaking_invitations(), public.speaking_start(uuid), public.speaking_finish(uuid), public.speaking_submit(uuid, text), public.my_event_registrations(), public.my_event_attendance(),
  public.admin_event_command_summary() from public, anon, authenticated;
grant execute on function public.my_event_notifications(int), public.event_notifications_mark_read(bigint[]), public.event_stage_state(uuid), public.admin_stage_state(uuid), public.admin_stage_queue(uuid),
  public.admin_stage_add_item(uuid, jsonb), public.admin_stage_prepare_certificate(uuid, uuid, text, uuid, text), public.admin_stage_delete_item(uuid), public.admin_stage_move_item(uuid, int), public.admin_stage_preview(uuid), public.admin_stage_publish(uuid),
  public.admin_stage_next(uuid), public.admin_stage_previous(uuid), public.admin_stage_set_state(uuid, text), public.event_react(uuid, text), public.admin_speaking_slots(uuid),
  public.admin_speaking_plan(uuid, jsonb), public.admin_speaking_invite(uuid), public.admin_speaking_invite_next(uuid), public.admin_speaking_control(uuid, text, int),
  public.my_speaking_invitations(), public.speaking_start(uuid), public.speaking_finish(uuid), public.speaking_submit(uuid, text), public.my_event_registrations(), public.my_event_attendance(),
  public.admin_event_command_summary() to authenticated;
