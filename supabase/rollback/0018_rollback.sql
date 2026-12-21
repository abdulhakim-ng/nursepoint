-- Rollback of 0018: stop the jobs and restore the 0016 sweep. (The pg_cron extension is dropped only if nothing else uses it.)
select cron.unschedule('nursepoint-exam-sweep');
select cron.unschedule('nursepoint-cron-history-cleanup');
create or replace function private.sweep_exam_attempts() returns int
language plpgsql security definer set search_path = '' as $$
declare x uuid; n int := 0;
begin
  for x in select id from public.exam_attempts where status = 'in_progress' and now() >= deadline order by deadline loop
    perform private.exam_grade(x, 'auto_submitted'); n := n + 1;
  end loop;
  return n;
end $$;
-- drop extension pg_cron;   -- only if no other job needs it
