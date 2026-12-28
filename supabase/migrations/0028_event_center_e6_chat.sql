-- NursePoint Academy - EVENT CENTER, Stage E6 - migration 0028 (live TEXT chat, announcements, moderation, transcripts, retention).
-- TEXT ONLY. Adds new objects only. Requires 0001-0027. Rollback: supabase/rollback/0028_rollback.sql.
--
-- Security model
--   * A message can only be created by the database function event_send_message(), which checks: eligible active student, not removed, event LIVE, chat enabled,
--     student currently CHECKED IN, not muted, 1-500 characters, and at most one message every 2 seconds. Clients have no INSERT right on any table.
--   * After the checks the function broadcasts the message on the private Realtime channel "event:<id>" (realtime.send, best effort). If Realtime is unavailable the
--     page falls back to polling event_chat_history() every 5-10 seconds, and uses the same function after joining or reconnecting.
--   * Moderators soft-delete messages and mute students. Deleted messages never appear in student views or published transcripts.
--   * Transcripts are admin-only until an administrator approves publication of an ENDED event's transcript. Messages are purged after events.chat_retention_days (90 by default).

create table public.event_messages (
  id            bigint generated always as identity primary key,
  event_id      uuid not null references public.events (id) on delete cascade,
  author_id     uuid not null references auth.users (id) on delete cascade,
  author_role   text not null,
  author_name   text not null,                -- name shown to participants (display-name rules, never e-mail)
  kind          text not null default 'message',
  body          text not null,
  created_at    timestamptz not null default now(),
  deleted_at    timestamptz,
  deleted_by    uuid references auth.users (id) on delete set null,
  delete_reason text,
  constraint evm_role check (author_role in ('student', 'host', 'admin')),
  constraint evm_kind check (kind in ('message', 'announcement')),
  constraint evm_body check (char_length(btrim(body)) between 1 and 500)
);
create index event_messages_event_idx   on public.event_messages (event_id, id);
create index event_messages_author_idx  on public.event_messages (event_id, author_id, created_at desc);
create index event_messages_created_idx on public.event_messages (created_at);

create table public.event_chat_mutes (
  event_id   uuid not null references public.events (id) on delete cascade,
  student_id uuid not null references public.profiles (id) on delete cascade,
  muted_by   uuid references auth.users (id) on delete set null,
  muted_at   timestamptz not null default now(),
  until_at   timestamptz,                    -- null = until the event ends
  reason     text,
  primary key (event_id, student_id),
  constraint evmu_reason check (reason is null or char_length(reason) <= 300)
);

create table public.event_transcripts (
  event_id     uuid primary key references public.events (id) on delete cascade,
  published    boolean not null default false,
  approved_by  uuid references auth.users (id) on delete set null,
  approved_at  timestamptz
);

alter table public.event_messages    enable row level security;
alter table public.event_chat_mutes  enable row level security;
alter table public.event_transcripts enable row level security;
revoke all on public.event_messages, public.event_chat_mutes, public.event_transcripts from public, anon, authenticated;
grant select on public.event_messages, public.event_chat_mutes, public.event_transcripts to authenticated;   -- RLS: administrators only
create policy event_messages_admin_select    on public.event_messages    for select to authenticated using (public.is_admin());
create policy event_chat_mutes_admin_select  on public.event_chat_mutes  for select to authenticated using (public.is_admin());
create policy event_transcripts_admin_select on public.event_transcripts for select to authenticated using (public.is_admin());

-- helpers ------------------------------------------------------------------------------------------------------------------------------------
create function private.event_person_name(p_uid uuid) returns text
language sql stable security definer set search_path = '' as $$
  select case when coalesce(h.hidden, false) then 'Student ' || upper(substr(md5(p.id::text), 1, 6))
              else coalesce(h.display_name, split_part(btrim(p.full_name), ' ', 1) || coalesce(' ' || nullif(left(regexp_replace(btrim(p.full_name), '^.*\s', ''), 1), '') || '.', '')) end
    from public.profiles p left join public.hall_of_fame_profiles h on h.student_id = p.id where p.id = p_uid;
$$;

create function private.event_message_json(m public.event_messages, p_admin boolean) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', m.id, 'event_id', m.event_id, 'author_name', m.author_name, 'author_role', m.author_role, 'kind', m.kind, 'body', case when m.deleted_at is null or p_admin then m.body end, 'created_at', m.created_at)
    || case when p_admin then jsonb_build_object('author_id', m.author_id, 'deleted', m.deleted_at is not null, 'deleted_at', m.deleted_at, 'delete_reason', m.delete_reason) else '{}'::jsonb end;
$$;

-- best-effort broadcast on the private channel; never fails the caller (the polling fallback covers a missed broadcast)
create function private.event_broadcast(p_event uuid, p_name text, p_payload jsonb) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if to_regprocedure('realtime.send(jsonb,text,text,boolean)') is not null then
    begin
      execute 'select realtime.send($1, $2, $3, true)' using p_payload, p_name, 'event:' || p_event::text;
    exception when others then null;
    end;
  end if;
end $$;
revoke all on function private.event_person_name(uuid), private.event_message_json(public.event_messages, boolean), private.event_broadcast(uuid, text, jsonb) from public, anon, authenticated;

-- may this student read the chat of the event? (registered, not removed; live event, or ended event whose transcript was published)
create function private.event_chat_reader(p_event uuid, p_live_only boolean default false) returns public.events
language plpgsql security definer set search_path = '' as $$
declare e public.events := private.event_for_student(p_event); v_uid uuid := (select auth.uid());
begin
  if not exists (select 1 from public.event_registrations r where r.event_id = p_event and r.student_id = v_uid and r.status = 'registered') then raise exception 'not_registered' using errcode = '42501'; end if;
  if e.status <> 'live' and (p_live_only or e.status <> 'ended') then raise exception 'event_not_live' using errcode = '55000'; end if;
  return e;
end $$;
revoke all on function private.event_chat_reader(uuid, boolean) from public, anon, authenticated;

-- student functions ----------------------------------------------------------------------------------------------------------------------------
create function public.event_send_message(p_event uuid, p_body text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare e public.events; v_uid uuid := (select auth.uid()); v_body text := btrim(coalesce(p_body, '')); m public.event_messages; mu public.event_chat_mutes;
begin
  e := private.event_for_student(p_event);
  if e.status <> 'live' then raise exception 'event_not_live' using errcode = '55000'; end if;
  if not e.chat_enabled then raise exception 'chat_disabled' using errcode = '55000'; end if;
  if char_length(v_body) = 0 or char_length(v_body) > 500 or v_body ~ '[\x00-\x08\x0B\x0C\x0E-\x1F]' then raise exception 'invalid_message' using errcode = '22023'; end if;
  if not exists (select 1 from public.event_registrations r where r.event_id = p_event and r.student_id = v_uid and r.status = 'registered') then raise exception 'not_registered' using errcode = '42501'; end if;
  if not exists (select 1 from public.event_attendance a where a.event_id = p_event and a.student_id = v_uid and a.check_out_at is null and a.last_seen_at >= now() - interval '3 minutes') then raise exception 'not_checked_in' using errcode = '42501'; end if;
  select * into mu from public.event_chat_mutes where event_id = p_event and student_id = v_uid;
  if found and (mu.until_at is null or mu.until_at > now()) then raise exception 'muted' using errcode = '42501'; end if;
  if exists (select 1 from public.event_messages x where x.event_id = p_event and x.author_id = v_uid and x.created_at > clock_timestamp() - interval '2 seconds') then raise exception 'rate_limited' using errcode = '54000'; end if;
  insert into public.event_messages (event_id, author_id, author_role, author_name, body, created_at) values (p_event, v_uid, 'student', private.event_person_name(v_uid), v_body, clock_timestamp()) returning * into m;
  perform private.event_broadcast(p_event, 'message', private.event_message_json(m, false));
  return private.event_message_json(m, false) || jsonb_build_object('mine', true);
end $$;

-- history: after join / reconnect / polling. p_after = last message id the page already has (0 = the latest messages)
create function public.event_chat_history(p_event uuid, p_after bigint default 0, p_limit int default 100) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare e public.events; v_uid uuid := (select auth.uid()); v_lim int := least(greatest(coalesce(p_limit, 100), 1), 200); v_after bigint := greatest(coalesce(p_after, 0), 0); v_msgs jsonb; mu public.event_chat_mutes;
begin
  e := private.event_chat_reader(p_event, true);
  if v_after = 0 then
    select coalesce(jsonb_agg(private.event_message_json(x, false) || jsonb_build_object('mine', x.author_id = v_uid) order by x.id), '[]'::jsonb) into v_msgs from (select * from public.event_messages where event_id = p_event and deleted_at is null order by id desc limit v_lim) x;
  else
    select coalesce(jsonb_agg(private.event_message_json(x, false) || jsonb_build_object('mine', x.author_id = v_uid) order by x.id), '[]'::jsonb) into v_msgs from (select * from public.event_messages where event_id = p_event and id > v_after and deleted_at is null order by id limit v_lim) x;
  end if;
  select * into mu from public.event_chat_mutes where event_id = p_event and student_id = v_uid;
  return jsonb_build_object('messages', v_msgs, 'chat_enabled', e.chat_enabled, 'muted', found and (mu.until_at is null or mu.until_at > now()),
    'deleted_ids', coalesce((select jsonb_agg(id) from public.event_messages where event_id = p_event and deleted_at > now() - interval '15 minutes'), '[]'::jsonb), 'server_time', now());
end $$;

-- host announcements, newest first (shown even when chat is switched off)
create function public.event_announcements(p_event uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare e public.events;
begin
  e := private.event_chat_reader(p_event);
  return coalesce((select jsonb_agg(private.event_message_json(x, false) order by x.id desc) from (select * from public.event_messages where event_id = p_event and kind = 'announcement' and deleted_at is null order by id desc limit 20) x), '[]'::jsonb);
end $$;

-- an approved transcript of an ended event: deleted messages are never included
create function public.event_transcript(p_event uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare e public.events; v_uid uuid := (select auth.uid());
begin
  e := private.event_for_student(p_event);
  if e.status <> 'ended' or not e.history_published or not exists (select 1 from public.event_transcripts t where t.event_id = p_event and t.published)
     or exists (select 1 from public.event_registrations r where r.event_id = p_event and r.student_id = v_uid and r.status = 'removed') then raise exception 'event_not_found' using errcode = 'P0002'; end if;
  return jsonb_build_object('messages', coalesce((select jsonb_agg(private.event_message_json(x, false) order by x.id) from (select * from public.event_messages where event_id = p_event and deleted_at is null order by id limit 2000) x), '[]'::jsonb));
end $$;

-- administrator functions ------------------------------------------------------------------------------------------------------------------------
create function public.admin_event_set_chat(p_event uuid, p_enabled boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare e public.events;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into e from public.events where id = p_event for update;
  if not found then raise exception 'event_not_found' using errcode = 'P0002'; end if;
  if e.status not in ('scheduled', 'live') then raise exception 'event_bad_state' using errcode = '55000'; end if;
  update public.events set chat_enabled = coalesce(p_enabled, false), updated_at = now() where id = p_event;
  perform private.event_audit(case when coalesce(p_enabled, false) then 'chat_enabled' else 'chat_disabled' end, p_event, '{}'::jsonb);
  perform private.event_broadcast(p_event, 'chat_state', jsonb_build_object('chat_enabled', coalesce(p_enabled, false)));
end $$;

-- moderator / host messages. Announcements: the event host only (or any administrator when there is no active host).
create function public.admin_event_post_message(p_event uuid, p_body text, p_kind text default 'message') returns jsonb
language plpgsql security definer set search_path = '' as $$
declare e public.events; v_uid uuid := (select auth.uid()); v_body text := btrim(coalesce(p_body, '')); m public.event_messages; v_host boolean;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if p_kind not in ('message', 'announcement') or char_length(v_body) not between 1 and 500 then raise exception 'invalid_message' using errcode = '22023'; end if;
  select * into e from public.events where id = p_event;
  if not found then raise exception 'event_not_found' using errcode = 'P0002'; end if;
  if e.status <> 'live' then raise exception 'event_not_live' using errcode = '55000'; end if;
  v_host := private.event_can_publish(e);
  if p_kind = 'announcement' and not v_host then raise exception 'not_event_host' using errcode = '42501'; end if;
  if p_kind = 'message' and not e.chat_enabled then raise exception 'chat_disabled' using errcode = '55000'; end if;
  insert into public.event_messages (event_id, author_id, author_role, author_name, kind, body, created_at)
  values (p_event, v_uid, case when e.host_id = v_uid then 'host' else 'admin' end, (select a.full_name from public.admins a where a.id = v_uid), p_kind, v_body, clock_timestamp()) returning * into m;
  perform private.event_broadcast(p_event, case when p_kind = 'announcement' then 'announcement' else 'message' end, private.event_message_json(m, false));
  return private.event_message_json(m, true);
end $$;

create function public.admin_event_chat(p_event uuid, p_after bigint default 0, p_limit int default 200) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if not exists (select 1 from public.events where id = p_event) then raise exception 'event_not_found' using errcode = 'P0002'; end if;
  return jsonb_build_object(
    'messages', coalesce((select jsonb_agg(private.event_message_json(x, true) order by x.id) from (select * from public.event_messages where event_id = p_event and id > greatest(coalesce(p_after, 0), 0) order by id limit least(greatest(coalesce(p_limit, 200), 1), 1000)) x), '[]'::jsonb),
    'mutes', coalesce((select jsonb_agg(jsonb_build_object('student_id', m.student_id, 'name', (select p.full_name from public.profiles p where p.id = m.student_id), 'until_at', m.until_at, 'reason', m.reason)) from public.event_chat_mutes m where m.event_id = p_event and (m.until_at is null or m.until_at > now())), '[]'::jsonb),
    'transcript_published', coalesce((select published from public.event_transcripts where event_id = p_event), false),
    'count', (select count(*) from public.event_messages where event_id = p_event), 'deleted', (select count(*) from public.event_messages where event_id = p_event and deleted_at is not null));
end $$;

create function public.admin_event_delete_message(p_message bigint, p_reason text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare m public.event_messages; v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if v_reason is not null and char_length(v_reason) > 300 then raise exception 'invalid_input' using errcode = '22023'; end if;
  select * into m from public.event_messages where id = p_message for update;
  if not found then raise exception 'message_not_found' using errcode = 'P0002'; end if;
  if m.deleted_at is not null then return; end if;
  update public.event_messages set deleted_at = now(), deleted_by = (select auth.uid()), delete_reason = v_reason where id = p_message;
  perform private.event_audit('message_deleted', m.event_id, jsonb_build_object('message_id', p_message, 'author_id', m.author_id, 'reason', v_reason));
  perform private.event_broadcast(m.event_id, 'message_deleted', jsonb_build_object('id', p_message));
end $$;

create function public.admin_event_mute_student(p_event uuid, p_student uuid, p_minutes int default null, p_reason text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if (p_minutes is not null and p_minutes not between 1 and 1440) or (v_reason is not null and char_length(v_reason) > 300) then raise exception 'invalid_input' using errcode = '22023'; end if;
  if not exists (select 1 from public.events where id = p_event and status in ('scheduled', 'live')) then raise exception 'event_bad_state' using errcode = '55000'; end if;
  if not exists (select 1 from public.profiles where id = p_student) then raise exception 'student_not_found' using errcode = 'P0002'; end if;
  insert into public.event_chat_mutes (event_id, student_id, muted_by, muted_at, until_at, reason) values (p_event, p_student, (select auth.uid()), now(), case when p_minutes is not null then now() + make_interval(mins => p_minutes) end, v_reason)
  on conflict (event_id, student_id) do update set muted_by = excluded.muted_by, muted_at = now(), until_at = excluded.until_at, reason = excluded.reason;
  perform private.event_audit('student_muted', p_event, jsonb_build_object('student_id', p_student, 'minutes', p_minutes, 'reason', v_reason));
end $$;

create function public.admin_event_unmute_student(p_event uuid, p_student uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  delete from public.event_chat_mutes where event_id = p_event and student_id = p_student;
  perform private.event_audit('student_unmuted', p_event, jsonb_build_object('student_id', p_student));
end $$;

create function public.admin_event_set_transcript(p_event uuid, p_published boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare e public.events;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into e from public.events where id = p_event for update;
  if not found then raise exception 'event_not_found' using errcode = 'P0002'; end if;
  if e.status <> 'ended' then raise exception 'event_not_ended' using errcode = '55000'; end if;
  insert into public.event_transcripts (event_id, published, approved_by, approved_at) values (p_event, coalesce(p_published, false), (select auth.uid()), case when coalesce(p_published, false) then now() end)
  on conflict (event_id) do update set published = excluded.published, approved_by = excluded.approved_by, approved_at = excluded.approved_at;
  perform private.event_audit(case when coalesce(p_published, false) then 'transcript_published' else 'transcript_hidden' end, p_event, '{}'::jsonb);
end $$;

-- retention: delete messages older than the event's chat_retention_days (default 90). Administrators may run it; a daily job calls the private function.
create function private.event_purge_chat() returns int
language plpgsql security definer set search_path = '' as $$
declare v_n int;
begin
  delete from public.event_messages m using public.events e where e.id = m.event_id and m.created_at < now() - make_interval(days => e.chat_retention_days);
  get diagnostics v_n = row_count;
  return v_n;
end $$;
create function public.admin_event_purge_chat() returns int
language plpgsql security definer set search_path = '' as $$
declare v_n int;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  v_n := private.event_purge_chat();
  perform private.event_audit('chat_purged', null, jsonb_build_object('deleted', v_n));
  return v_n;
end $$;
revoke all on function private.event_purge_chat() from public, anon, authenticated;

revoke all on function public.event_send_message(uuid, text), public.event_chat_history(uuid, bigint, int), public.event_announcements(uuid), public.event_transcript(uuid),
  public.admin_event_set_chat(uuid, boolean), public.admin_event_post_message(uuid, text, text), public.admin_event_chat(uuid, bigint, int), public.admin_event_delete_message(bigint, text),
  public.admin_event_mute_student(uuid, uuid, int, text), public.admin_event_unmute_student(uuid, uuid), public.admin_event_set_transcript(uuid, boolean), public.admin_event_purge_chat() from public, anon, authenticated;
grant execute on function public.event_send_message(uuid, text), public.event_chat_history(uuid, bigint, int), public.event_announcements(uuid), public.event_transcript(uuid),
  public.admin_event_set_chat(uuid, boolean), public.admin_event_post_message(uuid, text, text), public.admin_event_chat(uuid, bigint, int), public.admin_event_delete_message(bigint, text),
  public.admin_event_mute_student(uuid, uuid, int, text), public.admin_event_unmute_student(uuid, uuid), public.admin_event_set_transcript(uuid, boolean), public.admin_event_purge_chat() to authenticated;

-- daily retention job (only where pg_cron exists; NOT created in tests). Documented in the Stage E6 report: it adds one cron job when this migration is applied.
do $$
begin
  if to_regnamespace('cron') is not null and to_regprocedure('cron.schedule(text,text,text)') is not null then
    perform cron.schedule('event-chat-retention', '17 3 * * *', 'select private.event_purge_chat()');
  end if;
end $$;
