-- Rollback of 0020_hall_of_fame.sql (run BEFORE 0019_rollback.sql). Removes the Hall of Fame settings, display names and functions. Exam results are untouched.
begin;
drop function if exists public.hall_of_fame(uuid,uuid,uuid,uuid), public.admin_set_exam_hof(uuid,boolean,int,text,boolean), public.admin_hall_of_fame_preview(uuid),
  public.admin_set_hof_profile(uuid,text,boolean), public.admin_hof_overview();
drop function if exists private.hof_ranking(uuid), private.hof_public_name(text,text,text,text);
drop table if exists public.hall_of_fame_profiles;
alter table public.exams drop constraint if exists ex_hof_pub, drop constraint if exists ex_hof_mode, drop constraint if exists ex_hof_top,
  drop column if exists hof_name_mode, drop column if exists hof_top_n, drop column if exists hof_published, drop column if exists hof_enabled;
commit;
