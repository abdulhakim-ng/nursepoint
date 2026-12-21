-- Rollback of 0017_exam_results.sql (run BEFORE 0016_rollback.sql). Destroys result rows and the correction history.
begin;
drop function if exists public.my_exam_results(), public.get_exam_review(uuid), public.admin_exam_results(uuid,uuid,uuid,uuid,uuid,uuid,text), public.admin_exam_result_stats(uuid),
  public.admin_exam_attempts(uuid), public.admin_correct_result(uuid,uuid,numeric,text), public.admin_result_corrections(uuid), public.admin_set_result_release(uuid,timestamptz,boolean),
  public.admin_release_results_now(uuid);
-- restore the 0016 marking hook (does nothing)
create or replace function private.exam_after_grade(p_attempt uuid) returns void language plpgsql set search_path = '' as $$ begin null; end $$;
drop function if exists private.exam_released(public.exams);
drop table if exists public.result_corrections, public.exam_results cascade;
commit;
