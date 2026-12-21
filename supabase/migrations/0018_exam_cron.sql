-- NursePoint Academy - Stage 2 - migration 0018: pg_cron job for automatic exam expiry / auto-submission / result refresh.
-- Applied only with the owner's explicit written approval (2026-12-21). Requires 0016 and 0017.
-- The job runs inside the database as the postgres role and calls private.sweep_exam_attempts(), which is NOT executable by API roles.
-- Result release itself needs no job: students see results only when now() >= release_at (checked on every read).
create extension if not exists pg_cron with schema pg_catalog;

-- harden the sweep: one bad attempt must not block the others; never run two sweeps at once
create or replace function private.sweep_exam_attempts() returns int
language plpgsql security definer set search_path = '' as $$
declare x uuid; n int := 0;
begin
  if not pg_try_advisory_xact_lock(hashtext('nursepoint_exam_sweep')) then return 0; end if;
  for x in select id from public.exam_attempts where status = 'in_progress' and now() >= deadline order by deadline limit 500 loop
    begin
      perform private.exam_grade(x, 'auto_submitted'); n := n + 1;
    exception when others then
      raise warning 'exam sweep: attempt % failed: %', x, sqlerrm;
    end;
  end loop;
  return n;
end $$;
revoke all on function private.sweep_exam_attempts() from public, anon, authenticated;

-- every minute: close expired attempts (auto-submit), mark them and refresh results
select cron.schedule('nursepoint-exam-sweep', '* * * * *', $job$select private.sweep_exam_attempts()$job$);
-- daily housekeeping: keep only 7 days of cron run history
select cron.schedule('nursepoint-cron-history-cleanup', '17 3 * * *', $job$delete from cron.job_run_details where end_time < now() - interval '7 days'$job$);
