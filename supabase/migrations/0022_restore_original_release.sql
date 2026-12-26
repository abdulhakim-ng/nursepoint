-- NursePoint Academy - restore the ORIGINAL scheduled results release - migration 0022.
-- Results are released automatically when the scheduled release time arrives (private.exam_released: now() >= release_at). Nothing else.
-- This migration (1) removes every administrator function that could change, bring forward, hold or bypass the schedule, (2) locks release_at once an
-- examination has been published, and (3) makes the release check depend on the schedule only.
-- It deletes NO data: examinations, attempts, results, certificates, audit rows and the e-mail tables from 0021 are untouched (the e-mail tables, the
-- service-role e-mail functions and the Edge Functions stay in place, inactive). Requires 0016-0021. Rollback: supabase/rollback/0022_rollback.sql.

-- 1. Remove the manual overrides (and the e-mail admin screens' database functions: nothing can queue or send e-mail from the admin side any more)
drop function if exists public.admin_reschedule_results(uuid, timestamptz, text, uuid);
drop function if exists public.admin_emergency_release(uuid, uuid);
drop function if exists public.admin_create_announcement(uuid, text, text, uuid);
drop function if exists public.admin_release_overview(uuid);
drop function if exists public.admin_email_log(uuid, int);
drop function if exists public.admin_retry_failed_emails(uuid);
drop function if exists public.admin_release_results_now(uuid);
drop function if exists public.admin_set_result_release(uuid, timestamptz, boolean);

-- 2. The release check follows the schedule only (the old "hold" switch no longer has any effect; no function can set it any more)
create or replace function private.exam_released(e public.exams) returns boolean
language sql stable set search_path = '' as $$
  select e.status = 'published' and now() >= e.release_at;
$$;

-- 3. release_at can be changed only while the examination has never been published. The flag survives an un-publish (published -> draft), so the lock is permanent.
alter table public.exams add column release_locked boolean not null default false;

create function private.exams_release_lock() returns trigger
language plpgsql set search_path = '' as $$
begin
  if tg_op = 'UPDATE' and (old.release_locked or old.status <> 'draft') then
    if new.release_at is distinct from old.release_at then
      raise exception 'release_locked' using errcode = '55000';
    end if;
    new.release_locked := true;
  end if;
  if new.status <> 'draft' then new.release_locked := true; end if;
  return new;
end $$;
revoke all on function private.exams_release_lock() from public, anon, authenticated;
create trigger exams_release_lock before insert or update on public.exams for each row execute function private.exams_release_lock();
