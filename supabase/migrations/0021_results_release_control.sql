-- NursePoint Academy - Results Release Control + e-mail notifications - migration 0021.
-- Builds on 0016-0018. Results are released by TIME (private.exam_released: now() >= release_at and no hold), so there is no scheduled "release task":
-- changing release_at is enough to make an old schedule harmless. This migration adds (A) audited rescheduling, (B) audited emergency release,
-- (C) emergency announcements, and an e-mail QUEUE + LOG (idempotent, retryable). E-mails are sent ONLY by an Edge Function using the service role;
-- the browser never sees provider keys. Requires 0016-0020. Rollback: supabase/rollback/0021_rollback.sql.

-- ---------------------------------------------------------------------------------------------------------
-- 1. Exam columns (display + history helpers only; release logic is unchanged)
-- ---------------------------------------------------------------------------------------------------------
alter table public.exams
  add column release_changes       int         not null default 0,
  add column release_changed_at    timestamptz,
  add column emergency_released_at timestamptz;

-- ---------------------------------------------------------------------------------------------------------
-- 2. Tables
-- ---------------------------------------------------------------------------------------------------------
create table public.results_release_events (
  id             bigint generated always as identity primary key,
  exam_id        uuid not null references public.exams (id) on delete cascade,
  action         text not null,
  admin_id       uuid references auth.users (id) on delete set null,
  old_release_at timestamptz,
  new_release_at timestamptz,
  reason         text,
  recipients     int not null default 0,
  idem_key       uuid,
  created_at     timestamptz not null default now(),
  constraint rre_action check (action in ('rescheduled', 'emergency_release'))
);
create index results_release_events_exam_idx on public.results_release_events (exam_id, created_at desc);
create unique index results_release_events_key on public.results_release_events (idem_key) where idem_key is not null;
create unique index results_release_events_one_emergency on public.results_release_events (exam_id) where action = 'emergency_release';   -- a second emergency release is impossible

create table public.exam_announcements (
  id              uuid primary key default gen_random_uuid(),
  exam_id         uuid not null references public.exams (id) on delete cascade,
  title           text not null,
  message         text not null,
  admin_id        uuid references auth.users (id) on delete set null,
  recipient_count int  not null default 0,
  idem_key        uuid,
  created_at      timestamptz not null default now(),
  constraint ann_title check (char_length(btrim(title)) between 3 and 120),
  constraint ann_msg   check (char_length(btrim(message)) between 10 and 2000)
);
create index exam_announcements_exam_idx on public.exam_announcements (exam_id, created_at desc);
create unique index exam_announcements_key on public.exam_announcements (idem_key) where idem_key is not null;

-- one row per (notification kind, reference, student): the unique key IS the duplicate protection
create table public.email_notifications (
  id                  uuid primary key default gen_random_uuid(),
  kind                text not null,
  ref_id              text not null,
  exam_id             uuid references public.exams (id) on delete cascade,
  student_id          uuid not null references auth.users (id) on delete cascade,
  email               text not null,
  payload             jsonb not null default '{}'::jsonb,
  status              text not null default 'pending',
  attempts            int  not null default 0,
  next_attempt_at     timestamptz not null default now(),
  provider            text,
  provider_message_id text,
  error               text,
  created_at          timestamptz not null default now(),
  sent_at             timestamptz,
  delivered_at        timestamptz,
  updated_at          timestamptz not null default now(),
  constraint en_kind   check (kind in ('schedule_changed', 'results_released', 'announcement')),
  constraint en_status check (status in ('pending', 'sending', 'sent', 'delivered', 'failed', 'bounced')),
  constraint en_unique unique (kind, ref_id, student_id)
);
create index email_notifications_queue_idx on public.email_notifications (status, next_attempt_at) where status in ('pending', 'sending');
create index email_notifications_exam_idx  on public.email_notifications (exam_id, kind);
create index email_notifications_msg_idx   on public.email_notifications (provider_message_id) where provider_message_id is not null;

alter table public.results_release_events enable row level security;
alter table public.exam_announcements     enable row level security;
alter table public.email_notifications    enable row level security;
create policy rre_admin_select on public.results_release_events for select to authenticated using ((select public.is_admin()));
create policy ann_admin_select on public.exam_announcements     for select to authenticated using ((select public.is_admin()));
create policy en_admin_select  on public.email_notifications    for select to authenticated using ((select public.is_admin()));
revoke all on public.results_release_events, public.exam_announcements, public.email_notifications from public, anon, authenticated;
grant select on public.results_release_events, public.exam_announcements, public.email_notifications to authenticated;   -- RLS: admins only (students never)

-- ---------------------------------------------------------------------------------------------------------
-- 3. Private helpers
-- ---------------------------------------------------------------------------------------------------------
-- who gets an e-mail: 'all' = every active student eligible for the exam; 'completed' = eligible students who have a result row (took the exam)
create function private.release_audience(p_exam uuid, p_scope text) returns table (student_id uuid, email text)
language sql stable security definer set search_path = '' as $$
  select p.id, p.email from public.profiles p
  where private.exam_eligible(p_exam, p.id) and nullif(btrim(p.email), '') is not null
    and (p_scope = 'all' or exists (select 1 from public.exam_results r where r.exam_id = p_exam and r.student_id = p.id));
$$;

create function private.enqueue_emails(p_kind text, p_exam uuid, p_ref text, p_scope text, p_payload jsonb) returns int
language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  insert into public.email_notifications (kind, ref_id, exam_id, student_id, email, payload)
  select p_kind, p_ref, p_exam, a.student_id, a.email, p_payload from private.release_audience(p_exam, p_scope) a
  on conflict (kind, ref_id, student_id) do nothing;
  get diagnostics n = row_count;
  return n;
end $$;

-- ---------------------------------------------------------------------------------------------------------
-- 4. Admin functions
-- ---------------------------------------------------------------------------------------------------------
-- Option A: change the release date/time. NEVER releases anything: the new time must be in the future.
create function public.admin_reschedule_results(p_exam uuid, p_release_at timestamptz, p_reason text default null, p_key uuid default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare e public.exams; v_old timestamptz; v_ev bigint; v_n int; v_prev record;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if p_release_at is null then raise exception 'invalid_input' using errcode = '22023'; end if;
  if p_key is not null then
    select * into v_prev from public.results_release_events where idem_key = p_key;
    if found then return jsonb_build_object('event_id', v_prev.id, 'queued', v_prev.recipients, 'duplicate', true, 'old_release_at', v_prev.old_release_at, 'new_release_at', v_prev.new_release_at); end if;
  end if;
  select * into e from public.exams where id = p_exam for update;
  if not found then raise exception 'exam_not_found' using errcode = 'P0002'; end if;
  if e.status <> 'published' then raise exception 'exam_not_published' using errcode = '55000'; end if;
  if private.exam_released(e) then raise exception 'already_released' using errcode = '55000'; end if;
  if p_release_at <= now() + interval '1 minute' then raise exception 'release_time_not_future' using errcode = '22023'; end if;   -- rescheduling must not release results
  if p_release_at = e.release_at then raise exception 'release_time_unchanged' using errcode = '22023'; end if;
  v_old := e.release_at;
  update public.exams set release_at = p_release_at, release_changes = release_changes + 1, release_changed_at = now() where id = p_exam;   -- ex_release check applies
  insert into public.results_release_events (exam_id, action, admin_id, old_release_at, new_release_at, reason, idem_key)
  values (p_exam, 'rescheduled', (select auth.uid()), v_old, p_release_at, nullif(btrim(coalesce(p_reason, '')), ''), p_key) returning id into v_ev;
  v_n := private.enqueue_emails('schedule_changed', p_exam, v_ev::text, 'all',
           jsonb_build_object('exam_title', e.title, 'previous_release_at', v_old, 'new_release_at', p_release_at, 'reason', nullif(btrim(coalesce(p_reason, '')), '')));
  update public.results_release_events set recipients = v_n where id = v_ev;
  perform private.exam_audit('result_release_rescheduled', 'exam', p_exam, jsonb_build_object('old_release_at', v_old, 'new_release_at', p_release_at, 'reason', p_reason, 'event_id', v_ev, 'emails_queued', v_n));
  return jsonb_build_object('event_id', v_ev, 'queued', v_n, 'duplicate', false, 'old_release_at', v_old, 'new_release_at', p_release_at);
end $$;

-- Option B: emergency release now. Same safety rule as before (nobody may still be sitting the exam). One time only per exam.
create function public.admin_emergency_release(p_exam uuid, p_key uuid default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare e public.exams; x uuid; v_old timestamptz; v_ev bigint; v_n int; v_prev record;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if p_key is not null then
    select * into v_prev from public.results_release_events where idem_key = p_key;
    if found then return jsonb_build_object('event_id', v_prev.id, 'queued', v_prev.recipients, 'duplicate', true); end if;
  end if;
  select * into e from public.exams where id = p_exam for update;
  if not found then raise exception 'exam_not_found' using errcode = 'P0002'; end if;
  if e.status <> 'published' then raise exception 'exam_not_published' using errcode = '55000'; end if;
  if private.exam_released(e) then raise exception 'already_released' using errcode = '55000'; end if;
  for x in select id from public.exam_attempts where exam_id = p_exam and status = 'in_progress' and now() >= deadline loop perform private.exam_grade(x, 'auto_submitted'); end loop;
  if private.exam_phase(e) <> 'closed' or exists (select 1 from public.exam_attempts where exam_id = p_exam and status = 'in_progress') then
    raise exception 'exam_still_running' using errcode = '55000';
  end if;
  v_old := e.release_at;
  update public.exams set release_at = now(), results_hold = false, emergency_released_at = now() where id = p_exam;
  insert into public.results_release_events (exam_id, action, admin_id, old_release_at, new_release_at, idem_key)
  values (p_exam, 'emergency_release', (select auth.uid()), v_old, now(), p_key) returning id into v_ev;
  v_n := private.enqueue_emails('results_released', p_exam, p_exam::text, 'completed', jsonb_build_object('exam_title', e.title));
  update public.results_release_events set recipients = v_n where id = v_ev;
  perform private.exam_audit('results_released_now', 'exam', p_exam, jsonb_build_object('old_release_at', v_old, 'event_id', v_ev, 'emails_queued', v_n));
  return jsonb_build_object('event_id', v_ev, 'queued', v_n, 'duplicate', false);
end $$;

-- Option C: emergency announcement. Touches NOTHING about the exam or its release time.
create function public.admin_create_announcement(p_exam uuid, p_title text, p_message text, p_key uuid default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare e public.exams; v_id uuid; v_n int; v_prev record; v_t text := btrim(coalesce(p_title, '')); v_m text := btrim(coalesce(p_message, ''));
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if char_length(v_t) not between 3 and 120 or char_length(v_m) not between 10 and 2000 then raise exception 'invalid_input' using errcode = '22023'; end if;
  if p_key is not null then
    select * into v_prev from public.exam_announcements where idem_key = p_key;
    if found then return jsonb_build_object('announcement_id', v_prev.id, 'queued', v_prev.recipient_count, 'duplicate', true); end if;
  end if;
  select * into e from public.exams where id = p_exam;
  if not found then raise exception 'exam_not_found' using errcode = 'P0002'; end if;
  if e.status <> 'published' then raise exception 'exam_not_published' using errcode = '55000'; end if;
  if not exists (select 1 from private.release_audience(p_exam, 'all')) then raise exception 'no_recipients' using errcode = '55000'; end if;
  insert into public.exam_announcements (exam_id, title, message, admin_id, idem_key) values (p_exam, v_t, v_m, (select auth.uid()), p_key) returning id into v_id;
  v_n := private.enqueue_emails('announcement', p_exam, v_id::text, 'all', jsonb_build_object('exam_title', e.title, 'title', v_t, 'message', v_m));
  update public.exam_announcements set recipient_count = v_n where id = v_id;
  perform private.exam_audit('announcement_sent', 'exam', p_exam, jsonb_build_object('announcement_id', v_id, 'title', v_t, 'emails_queued', v_n));
  return jsonb_build_object('announcement_id', v_id, 'queued', v_n, 'duplicate', false);
end $$;

-- Everything the admin panel needs in one call (no private student data other than counts)
create function public.admin_release_overview(p_exam uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare e public.exams; v_state text;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into e from public.exams where id = p_exam;
  if not found then raise exception 'exam_not_found' using errcode = 'P0002'; end if;
  v_state := case when private.exam_released(e) then 'RELEASED' when e.release_changes > 0 then 'RESCHEDULED' else 'SCHEDULED' end;
  return jsonb_build_object('exam_id', e.id, 'title', e.title, 'state', v_state, 'release_at', e.release_at, 'hold', e.results_hold, 'phase', private.exam_phase(e),
    'release_changes', e.release_changes, 'release_changed_at', e.release_changed_at, 'emergency_released_at', e.emergency_released_at,
    'audience_all', (select count(*) from private.release_audience(p_exam, 'all')), 'audience_completed', (select count(*) from private.release_audience(p_exam, 'completed')),
    'email', (select coalesce(jsonb_object_agg(k, c), '{}'::jsonb) from (select status as k, count(*) as c from public.email_notifications where exam_id = p_exam group by status) s),
    'events', coalesce((select jsonb_agg(jsonb_build_object('id', v.id, 'action', v.action, 'at', v.created_at, 'admin', coalesce(a.full_name, a.email), 'old_release_at', v.old_release_at,
        'new_release_at', v.new_release_at, 'reason', v.reason, 'recipients', v.recipients,
        'email', (select coalesce(jsonb_object_agg(k, c), '{}'::jsonb) from (select n.status as k, count(*) as c from public.email_notifications n
                   where n.exam_id = p_exam and ((v.action = 'rescheduled' and n.kind = 'schedule_changed' and n.ref_id = v.id::text) or (v.action = 'emergency_release' and n.kind = 'results_released')) group by n.status) s2))
        order by v.created_at desc, v.id desc)
      from public.results_release_events v left join public.admins a on a.id = v.admin_id where v.exam_id = p_exam), '[]'::jsonb),
    'announcements', coalesce((select jsonb_agg(jsonb_build_object('id', n.id, 'title', n.title, 'at', n.created_at, 'admin', coalesce(a.full_name, a.email), 'recipients', n.recipient_count,
        'email', (select coalesce(jsonb_object_agg(k, c), '{}'::jsonb) from (select m.status as k, count(*) as c from public.email_notifications m where m.kind = 'announcement' and m.ref_id = n.id::text group by m.status) s3))
        order by n.created_at desc)
      from public.exam_announcements n left join public.admins a on a.id = n.admin_id where n.exam_id = p_exam), '[]'::jsonb));
end $$;

-- E-mail log for one exam (admin only; shows addresses to admins, never to students)
create function public.admin_email_log(p_exam uuid, p_limit int default 100) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', n.id, 'kind', n.kind, 'email', n.email, 'student_name', p.full_name, 'status', n.status, 'attempts', n.attempts,
      'provider', n.provider, 'provider_message_id', n.provider_message_id, 'error', n.error, 'created_at', n.created_at, 'sent_at', n.sent_at, 'delivered_at', n.delivered_at)
      order by n.created_at desc, n.id)
    from (select * from public.email_notifications where exam_id = p_exam order by created_at desc limit least(greatest(coalesce(p_limit, 100), 1), 500)) n
    left join public.profiles p on p.id = n.student_id), '[]'::jsonb);
end $$;

-- put failed (not bounced) e-mails back in the queue so the sender tries them again
create function public.admin_retry_failed_emails(p_exam uuid) returns int
language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  update public.email_notifications set status = 'pending', attempts = 0, next_attempt_at = now(), updated_at = now() where exam_id = p_exam and status = 'failed';
  get diagnostics n = row_count;
  perform private.exam_audit('emails_retry_requested', 'exam', p_exam, jsonb_build_object('count', n));
  return n;
end $$;

-- The two Stage 2 entry points now go through the same audited, e-mailing logic (no way around it)
create or replace function public.admin_release_results_now(p_exam uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  perform public.admin_emergency_release(p_exam, null);
end $$;

create or replace function public.admin_set_result_release(p_exam uuid, p_release_at timestamptz default null, p_hold boolean default null) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if p_release_at is not null then perform public.admin_reschedule_results(p_exam, p_release_at, null, null); end if;
  if p_hold is not null then
    update public.exams set results_hold = p_hold where id = p_exam;
    if not found then raise exception 'exam_not_found' using errcode = 'P0002'; end if;
    perform private.exam_audit('result_release_set', 'exam', p_exam, jsonb_build_object('hold', p_hold));
  end if;
end $$;

-- ---------------------------------------------------------------------------------------------------------
-- 5. SERVER-ONLY functions for the e-mail sender (service role). Never executable by the browser.
-- ---------------------------------------------------------------------------------------------------------
create function public.email_is_admin(p_uid uuid) returns boolean
language sql stable security definer set search_path = '' as $$ select exists (select 1 from public.admins where id = p_uid and is_active); $$;

-- claim due rows (pending, or 'sending' whose 10-minute lease expired) and lease them; SKIP LOCKED so two senders never take the same row
create function public.email_claim_batch(p_limit int default 40, p_exam uuid default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v jsonb;
begin
  with c as (
    select id from public.email_notifications
    where status in ('pending', 'sending') and next_attempt_at <= now() and (p_exam is null or exam_id = p_exam)
    order by created_at, id limit least(greatest(coalesce(p_limit, 40), 1), 100) for update skip locked),
  u as (
    update public.email_notifications n set status = 'sending', attempts = n.attempts + 1, next_attempt_at = now() + interval '10 minutes', updated_at = now()
    from c where n.id = c.id returning n.*)
  select coalesce(jsonb_agg(jsonb_build_object('id', u.id, 'kind', u.kind, 'email', u.email, 'payload', u.payload, 'attempts', u.attempts,
         'student_name', (select p.full_name from public.profiles p where p.id = u.student_id))), '[]'::jsonb) into v from u;
  return v;
end $$;

create function public.email_mark_result(p_id uuid, p_ok boolean, p_provider text, p_message_id text, p_error text, p_temporary boolean default true) returns text
language plpgsql security definer set search_path = '' as $$
declare n public.email_notifications; v_status text;
begin
  select * into n from public.email_notifications where id = p_id for update;
  if not found then raise exception 'not_found' using errcode = 'P0002'; end if;
  if n.status in ('sent', 'delivered', 'bounced') then return n.status; end if;   -- never downgrade or resend
  if p_ok then
    update public.email_notifications set status = 'sent', provider = p_provider, provider_message_id = p_message_id, error = null, sent_at = now(), updated_at = now() where id = p_id;
    return 'sent';
  end if;
  v_status := case when coalesce(p_temporary, true) and n.attempts < 5 then 'pending' else 'failed' end;
  update public.email_notifications set status = v_status, provider = p_provider, error = left(coalesce(p_error, 'unknown error'), 500),
         next_attempt_at = now() + make_interval(mins => power(2, n.attempts)::int), updated_at = now() where id = p_id;   -- 2, 4, 8, 16 minutes
  return v_status;
end $$;

create function public.email_apply_event(p_message_id text, p_event text) returns int
language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  if p_event not in ('delivered', 'bounced') or nullif(p_message_id, '') is null then raise exception 'invalid_input' using errcode = '22023'; end if;
  update public.email_notifications set status = p_event, delivered_at = case when p_event = 'delivered' then now() else delivered_at end, updated_at = now()
  where provider_message_id = p_message_id and (status in ('sent', 'delivered') or (p_event = 'bounced'));
  get diagnostics n = row_count;
  return n;
end $$;

-- ---------------------------------------------------------------------------------------------------------
-- 6. Grants
-- ---------------------------------------------------------------------------------------------------------
revoke all on function private.release_audience(uuid, text), private.enqueue_emails(text, uuid, text, text, jsonb) from public, anon, authenticated;
do $$
declare f text;
begin
  foreach f in array array['admin_reschedule_results(uuid,timestamptz,text,uuid)', 'admin_emergency_release(uuid,uuid)', 'admin_create_announcement(uuid,text,text,uuid)',
    'admin_release_overview(uuid)', 'admin_email_log(uuid,int)', 'admin_retry_failed_emails(uuid)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
  foreach f in array array['email_is_admin(uuid)', 'email_claim_batch(int,uuid)', 'email_mark_result(uuid,boolean,text,text,text,boolean)', 'email_apply_event(text,text)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
end $$;
