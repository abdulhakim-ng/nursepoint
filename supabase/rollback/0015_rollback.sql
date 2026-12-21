-- NursePoint Academy - Stage 1 - ROLLBACK of migration 0015 (CBT Practice and Question Bank).
-- Removes ONLY the CBT objects. Questions, practice attempts and settings are deleted (export them first if needed).
-- Books, notes, payments, courses, profiles are untouched.
begin;
drop function if exists public.admin_cbt_stats();
drop function if exists public.admin_delete_question(uuid);
drop function if exists public.admin_set_question_status(uuid[], text);
drop function if exists public.admin_save_question(jsonb);
drop function if exists public.my_practice_history();
drop function if exists public.submit_practice(uuid);
drop function if exists public.clear_practice_answer(uuid, uuid);
drop function if exists public.save_practice_answer(uuid, uuid, uuid, boolean);
drop function if exists public.start_practice(uuid, int, text, text);
drop function if exists public.get_practice_attempt(uuid);
drop function if exists public.practice_catalog();
drop table if exists public.practice_attempt_questions;
drop table if exists public.practice_attempts;
drop table if exists public.practice_settings;
drop table if exists public.question_options;
drop table if exists public.questions;
drop table if exists public.cbt_audit_log;
drop function if exists private.finalize_if_expired(uuid);
drop function if exists private.grade_attempt(uuid, text);
drop function if exists private.eligible_questions(uuid, text, text);
drop function if exists private.practice_cfg(uuid);
drop function if exists private.psettings_audit();
drop function if exists private.cbt_audit(text, text, uuid, jsonb);
drop function if exists private.questions_guard();
commit;
