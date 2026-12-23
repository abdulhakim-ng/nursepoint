-- Rollback of 0021. Restores the Stage 2 versions of the two release functions. Deletes e-mail queue/log, release events and announcements.
create or replace function public.admin_set_result_release(p_exam uuid, p_release_at timestamptz default null, p_hold boolean default null) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  update public.exams set release_at = coalesce(p_release_at, release_at), results_hold = coalesce(p_hold, results_hold) where id = p_exam;
  if not found then raise exception 'exam_not_found' using errcode = 'P0002'; end if;
  perform private.exam_audit('result_release_set', 'exam', p_exam, jsonb_build_object('release_at', p_release_at, 'hold', p_hold));
end $$;
create or replace function public.admin_release_results_now(p_exam uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare e public.exams; x uuid;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into e from public.exams where id = p_exam;
  if not found then raise exception 'exam_not_found' using errcode = 'P0002'; end if;
  if e.status <> 'published' then raise exception 'exam_not_published' using errcode = '55000'; end if;
  for x in select id from public.exam_attempts where exam_id = p_exam and status = 'in_progress' and now() >= deadline loop perform private.exam_grade(x, 'auto_submitted'); end loop;
  if private.exam_phase(e) <> 'closed' or exists (select 1 from public.exam_attempts where exam_id = p_exam and status = 'in_progress') then
    raise exception 'exam_still_running' using errcode = '55000';
  end if;
  update public.exams set release_at = now(), results_hold = false where id = p_exam;
  perform private.exam_audit('results_released_now', 'exam', p_exam, '{}'::jsonb);
end $$;
drop function public.email_apply_event(text, text), public.email_mark_result(uuid, boolean, text, text, text, boolean), public.email_claim_batch(int, uuid), public.email_is_admin(uuid),
  public.admin_retry_failed_emails(uuid), public.admin_email_log(uuid, int), public.admin_release_overview(uuid), public.admin_create_announcement(uuid, text, text, uuid),
  public.admin_emergency_release(uuid, uuid), public.admin_reschedule_results(uuid, timestamptz, text, uuid),
  private.enqueue_emails(text, uuid, text, text, jsonb), private.release_audience(uuid, text);
drop table public.email_notifications, public.exam_announcements, public.results_release_events;
alter table public.exams drop column release_changes, drop column release_changed_at, drop column emergency_released_at;
