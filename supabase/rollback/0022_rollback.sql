-- Rollback of 0022: removes the release_at lock and brings back the 0021 release-control functions (and the Stage 2 hold behaviour of exam_released).
-- Deletes no examination, result or e-mail data. The function bodies below are the ones from 0021.
drop trigger if exists exams_release_lock on public.exams;
drop function if exists private.exams_release_lock();
alter table public.exams drop column if exists release_locked;
create or replace function private.exam_released(e public.exams) returns boolean
language sql stable set search_path = '' as $$
  select e.status = 'published' and not e.results_hold and now() >= e.release_at;
$$;

create or replace function public.admin_reschedule_results(p_exam uuid, p_release_at timestamptz, p_reason text default null, p_key uuid default null) returns jsonb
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

create or replace function public.admin_emergency_release(p_exam uuid, p_key uuid default null) returns jsonb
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

create or replace function public.admin_create_announcement(p_exam uuid, p_title text, p_message text, p_key uuid default null) returns jsonb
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

create or replace function public.admin_release_overview(p_exam uuid) returns jsonb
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

create or replace function public.admin_email_log(p_exam uuid, p_limit int default 100) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', n.id, 'kind', n.kind, 'email', n.email, 'student_name', p.full_name, 'status', n.status, 'attempts', n.attempts,
      'provider', n.provider, 'provider_message_id', n.provider_message_id, 'error', n.error, 'created_at', n.created_at, 'sent_at', n.sent_at, 'delivered_at', n.delivered_at)
      order by n.created_at desc, n.id)
    from (select * from public.email_notifications where exam_id = p_exam order by created_at desc limit least(greatest(coalesce(p_limit, 100), 1), 500)) n
    left join public.profiles p on p.id = n.student_id), '[]'::jsonb);
end $$;

create or replace function public.admin_retry_failed_emails(p_exam uuid) returns int
language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  update public.email_notifications set status = 'pending', attempts = 0, next_attempt_at = now(), updated_at = now() where exam_id = p_exam and status = 'failed';
  get diagnostics n = row_count;
  perform private.exam_audit('emails_retry_requested', 'exam', p_exam, jsonb_build_object('count', n));
  return n;
end $$;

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

do $$
declare f text;
begin
  foreach f in array array['admin_reschedule_results(uuid,timestamptz,text,uuid)', 'admin_emergency_release(uuid,uuid)', 'admin_create_announcement(uuid,text,text,uuid)',
    'admin_release_overview(uuid)', 'admin_email_log(uuid,int)', 'admin_retry_failed_emails(uuid)', 'admin_release_results_now(uuid)', 'admin_set_result_release(uuid,timestamptz,boolean)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
