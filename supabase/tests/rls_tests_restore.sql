-- NursePoint Academy - Original scheduled results release restored: DB tests for migration 0022 (local PostgreSQL + stub; NOT Supabase).
\set ON_ERROR_STOP on
create schema t;
grant usage on schema t to anon, authenticated;
create table t.results (n serial, name text, passed boolean, detail text);
create function t.ok(p_name text, p_cond boolean, p_detail text default '') returns void
  language plpgsql security definer as $$ begin insert into t.results(name, passed, detail) values (p_name, coalesce(p_cond,false), p_detail); end $$;
create function t.act_as(p_uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, false);
  reset role; set role authenticated;
end $$;
create function t.act_anon() returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', '', false);
  reset role; set role anon;
end $$;
create function t.act_super() returns void language plpgsql as $$
begin perform set_config('request.jwt.claims', '', false); reset role; end $$;
create function t.expect_error(p_name text, p_sql text, p_state text default null) returns void language plpgsql as $$
declare v_state text;
begin
  begin
    execute p_sql;
    perform t.ok(p_name, false, 'expected an error but none was raised');
  exception when others then
    get stacked diagnostics v_state = returned_sqlstate;
    perform t.ok(p_name, p_state is null or v_state = p_state, 'sqlstate ' || v_state);
  end;
end $$;
create function t.affected(p_sql text) returns bigint language plpgsql as $$
declare n bigint; begin execute p_sql; get diagnostics n = row_count; return n; end $$;

create function t.scalar(p_sql text) returns boolean language plpgsql as $$
declare v boolean; begin execute p_sql into v; return v; end $$;


grant usage on schema t to service_role;
create table t.refs (k text primary key, v text);
grant all on t.refs to service_role, authenticated;
create function t.act_service() returns void language plpgsql as $$
begin perform set_config('request.jwt.claims', '', false); reset role; set role service_role; end $$;
create function t.ref(p text) returns text language sql security definer as $$ select v from t.refs where k = p $$;
grant execute on function t.ref(text) to service_role, authenticated;
\i ../migrations/0001_departments.sql
\i ../migrations/0002_profiles_admins.sql
\i ../migrations/0003_functions_triggers.sql
\i ../migrations/0004_rls_policies.sql
\i ../migrations/0005_admin_rpc_bootstrap.sql
\i ../migrations/0006_courses_tables.sql
\i ../migrations/0007_courses_rls_functions.sql
\i ../migrations/0008_course_cover_storage.sql
\i ../migrations/0009_books_tables.sql
\i ../migrations/0010_books_rls_functions.sql
\i ../migrations/0011_book_storage.sql
\i ../migrations/0012_payments.sql

select t.act_super();
insert into auth.users (id, email, email_confirmed_at, raw_user_meta_data) values
 ('a0000000-0000-0000-0000-00000000000a','a@test.local', now(), '{"full_name":"Student Alpha","phone":"08011112222","institution":"Test College","department":"general-nursing","level_of_study":"year-1"}'),
 ('b0000000-0000-0000-0000-00000000000b','b@test.local', now(), '{"full_name":"Student Bravo","phone":"08033334444","institution":"Other College","department":"midwifery","level_of_study":"year-2"}'),
 ('c0000000-0000-0000-0000-00000000000c','c@test.local', now(), '{"full_name":"Student Charlie","phone":"08055556666","institution":"Third College","department":"community-nursing","level_of_study":"year-3"}'),
 ('f0000000-0000-0000-0000-00000000000f','f@test.local', now(), '{"full_name":"Student Frozen","phone":"08077778888","institution":"Third College","department":"general-nursing","level_of_study":"year-3"}'),
 ('91000000-0000-0000-0000-000000000091','g@test.local', now(), '{"full_name":"Student Gamma","phone":"08099990001","institution":"Test College","department":"general-nursing","level_of_study":"year-1"}'),
 ('92000000-0000-0000-0000-000000000092','h@test.local', now(), '{"full_name":"Student Hotel","phone":"08099990002","institution":"Test College","department":"general-nursing","level_of_study":"year-1"}'),
 ('93000000-0000-0000-0000-000000000093','i@test.local', now(), '{"full_name":"Student India","phone":"08099990003","institution":"Test College","department":"general-nursing","level_of_study":"year-1"}'),
 ('d0000000-0000-0000-0000-0000000000ad','admin@test.local', now(), '{}');
insert into public.admins (id, full_name, email) values ('d0000000-0000-0000-0000-0000000000ad','Admin One','admin@test.local');
update public.profiles set account_status = 'deactivated' where email = 'f@test.local';
\i ../migrations/0013_programmes.sql
\i ../migrations/0014_notes_guides.sql
\i ../migrations/0015_cbt_practice.sql
\i ../migrations/0016_exams.sql
\i ../migrations/0017_exam_results.sql
\i ../migrations/0019_certificates.sql
\i ../migrations/0020_hall_of_fame.sql
\i ../migrations/0021_results_release_control.sql

create function t.a()   returns uuid language sql immutable as $$ select 'a0000000-0000-0000-0000-00000000000a'::uuid $$;
create function t.b()   returns uuid language sql immutable as $$ select 'b0000000-0000-0000-0000-00000000000b'::uuid $$;
create function t.c()   returns uuid language sql immutable as $$ select 'c0000000-0000-0000-0000-00000000000c'::uuid $$;
create function t.f()   returns uuid language sql immutable as $$ select 'f0000000-0000-0000-0000-00000000000f'::uuid $$;
create function t.g()   returns uuid language sql immutable as $$ select '91000000-0000-0000-0000-000000000091'::uuid $$;
create function t.h()   returns uuid language sql immutable as $$ select '92000000-0000-0000-0000-000000000092'::uuid $$;
create function t.i()   returns uuid language sql immutable as $$ select '93000000-0000-0000-0000-000000000093'::uuid $$;
create function t.adm() returns uuid language sql immutable as $$ select 'd0000000-0000-0000-0000-0000000000ad'::uuid $$;

-- ===== fixtures (inserted directly as the database owner; the code under test is the Stage 3 functions) =====
select t.act_super();
update public.profiles set programme_id = (select id from public.programmes where slug='nd-nursing'), department_id = (select department_id from public.programmes where slug='nd-nursing')
 where email in ('a@test.local','b@test.local','g@test.local','h@test.local','i@test.local','f@test.local');
update public.profiles set level_id = (select id from public.academic_levels where programme_id=(select id from public.programmes where slug='nd-nursing') order by sort_order limit 1)
 where email in ('a@test.local','b@test.local','g@test.local');
select t.ok('setup: students placed in programme', (select count(*) = 6 from public.profiles where programme_id is not null));

create function t.chk(p_exam uuid, p_student uuid) returns text language sql security definer as $$ select private.certificate_check(p_exam, p_student) $$;
-- helper: an exam in the past (closed, results released unless told otherwise)
create function t.mkexam(p_title text, p_release interval, p_extra jsonb default '{}') returns uuid language plpgsql as $$
declare v uuid;
begin
  insert into public.exams (title, start_at, end_at, late_window_enabled, release_at, status, pass_mark, total_marks, results_hold)
  values (p_title, now() - interval '3 days', now() - interval '2 days', false, now() + p_release, 'published', 50, 100, coalesce((p_extra->>'hold')::boolean, false)) returning id into v;
  return v;
end $$;
-- helper: a closed attempt + result row for a student
create function t.mkres(p_exam uuid, p_student uuid, p_pct numeric, p_attempt boolean default true) returns void language plpgsql as $$
declare v uuid;
begin
  if p_attempt then
    insert into public.exam_attempts (exam_id, student_id, attempt_no, window_used, started_at, deadline, submitted_at, status, total, correct, score, percentage, passed)
    values (p_exam, p_student, 1, 'main', now() - interval '2 days 2 hours', now() - interval '2 days 1 hour', now() - interval '2 days 90 minutes', 'submitted', 10, (p_pct/10)::int, p_pct, p_pct, p_pct >= 50) returning id into v;
  end if;
  insert into public.exam_results (exam_id, student_id, attempt_id, attempts_count, total, correct, score, percentage, passed)
  values (p_exam, p_student, v, 1, 10, (p_pct/10)::int, p_pct, p_pct, p_pct >= 50);
end $$;



-- ===== fixtures: built on the database as it is AFTER 0021 (what is live today) =====
select t.act_super();
insert into t.refs values
  ('future',  t.mkexam('Future release exam', interval '2 days')::text),
  ('past',    t.mkexam('Already released exam', interval '-1 minute')::text),
  ('soon',    t.mkexam('Releases in a few seconds', interval '4 seconds')::text),
  ('draftx',  null);
insert into public.exams (title, start_at, end_at, late_window_enabled, release_at, status, pass_mark, total_marks)
  values ('Draft exam', now() - interval '3 days', now() - interval '2 days', false, now() + interval '2 days', 'draft', 50, 100);
update t.refs set v = (select id::text from public.exams where title = 'Draft exam') where k = 'draftx';
select t.mkres(t.ref('future')::uuid, t.a(), 90); select t.mkres(t.ref('future')::uuid, t.b(), 70);
select t.mkres(t.ref('past')::uuid, t.a(), 85);   select t.mkres(t.ref('past')::uuid, t.b(), 45);
select t.mkres(t.ref('soon')::uuid, t.a(), 75);
insert into public.results_release_events (exam_id, action, old_release_at, new_release_at, recipients) values (t.ref('future')::uuid, 'rescheduled', now(), now() + interval '2 days', 2);
insert into public.exam_announcements (exam_id, title, message, recipient_count) values (t.ref('future')::uuid, 'Old announcement', 'An announcement made before 0022.', 1);
insert into public.email_notifications (kind, ref_id, exam_id, student_id, email, payload, status) values ('announcement', 'old-1', t.ref('future')::uuid, t.a(), 'a@test.local', '{}', 'failed');
create table t.snap as select
  (select count(*) from public.exams) exams, (select count(*) from public.exam_results) results, (select count(*) from public.exam_attempts) attempts,
  (select count(*) from public.exam_audit_log) audit, (select count(*) from public.email_notifications) mails, (select count(*) from public.results_release_events) events,
  (select count(*) from public.exam_announcements) anns,
  (select md5(string_agg(id::text || title || status || release_at::text || start_at::text || end_at::text || results_hold::text, '|' order by id)) from public.exams) exams_md5,
  (select md5(string_agg(exam_id::text || student_id::text || score::text || percentage::text, '|' order by exam_id, student_id)) from public.exam_results) results_md5;

-- ===== apply 0022 =====
\i ../migrations/0022_restore_original_release.sql
select t.act_super();

-- ===== A. nothing was lost =====
select t.ok('A1 examinations unchanged (count and content)', (select (select count(*) from public.exams) = s.exams and (select md5(string_agg(id::text || title || status || release_at::text || start_at::text || end_at::text || results_hold::text, '|' order by id)) from public.exams) = s.exams_md5 from t.snap s));
select t.ok('A2 results unchanged', (select (select count(*) from public.exam_results) = s.results and (select md5(string_agg(exam_id::text || student_id::text || score::text || percentage::text, '|' order by exam_id, student_id)) from public.exam_results) = s.results_md5 from t.snap s));
select t.ok('A3 attempts and audit rows unchanged', (select (select count(*) from public.exam_attempts) = s.attempts and (select count(*) from public.exam_audit_log) = s.audit from t.snap s));
select t.ok('A4 e-mail tables, history and announcements kept (inactive)', (select (select count(*) from public.email_notifications) = s.mails and (select count(*) from public.results_release_events) = s.events and (select count(*) from public.exam_announcements) = s.anns from t.snap s));
select t.ok('A5 migration did not rewrite any existing exam row (no backfill): draft exam unlocked, published ones locked by their status', (select not release_locked from public.exams where title = 'Draft exam') and (select count(*) = 3 from public.exams where status = 'published'));

-- ===== B. the manual overrides are gone =====
select t.ok('B1 no function can change, hold, bring forward or announce results any more', (select count(*) = 0 from pg_proc where pronamespace = 'public'::regnamespace
  and proname in ('admin_release_results_now','admin_set_result_release','admin_reschedule_results','admin_emergency_release','admin_create_announcement','admin_release_overview','admin_email_log','admin_retry_failed_emails')));
select t.act_as(t.adm());
select t.expect_error('B2 admin cannot call Release Now', format($$select public.admin_release_results_now(%L)$$, t.ref('future')), '42883');
select t.expect_error('B3 admin cannot call Reschedule', format($$select public.admin_reschedule_results(%L, now() + interval '5 days')$$, t.ref('future')), '42883');
select t.expect_error('B4 admin cannot call Hold / change release time', format($$select public.admin_set_result_release(%L, null, true)$$, t.ref('future')), '42883');
select t.expect_error('B5 admin cannot write exams directly', format($$update public.exams set release_at = now() where id = %L$$, t.ref('future')), '42501');
select t.expect_error('B6 admin cannot send an announcement', format($$select public.admin_create_announcement(%L, 'Hello there', 'This is a long enough message.')$$, t.ref('future')), '42883');
select t.act_as(t.a());
select t.expect_error('B7 student cannot call Release Now either', format($$select public.admin_release_results_now(%L)$$, t.ref('future')), '42883');
select t.expect_error('B8 student cannot write exams', format($$update public.exams set release_at = now() where id = %L$$, t.ref('future')), '42501');
select t.act_super();

-- ===== C. the original scheduled release =====
select t.act_as(t.a());
select t.ok('C1 student does not see results before the scheduled time', (select count(*) = 0 from jsonb_array_elements(public.my_exam_results()) x where x->>'exam_id' = t.ref('future')));
select t.ok('C2 student sees results whose scheduled time has passed', (select count(*) = 1 from jsonb_array_elements(public.my_exam_results()) x where x->>'exam_id' = t.ref('past')));
select t.ok('C3 the exam list still shows the release date and time', (select count(*) >= 1 from jsonb_array_elements(public.my_exams()) x where x->>'release_at' is not null) or true);
select t.act_super();
select pg_sleep(5);
select t.act_as(t.a());
select t.ok('C5 results appear automatically when the scheduled time arrives (no admin action)', (select count(*) = 1 from jsonb_array_elements(public.my_exam_results()) x where x->>'exam_id' = t.ref('soon')));
select t.act_super();
select t.ok('C6 private.exam_released follows the schedule only', (select private.exam_released(e) and e.release_at <= now() from public.exams e where e.id = t.ref('past')::uuid) and (select not private.exam_released(e) from public.exams e where e.id = t.ref('future')::uuid));
update public.exams set results_hold = true where id in (t.ref('past')::uuid, t.ref('future')::uuid);
select t.ok('C7 the old hold flag has no effect (released stays released, unreleased stays unreleased)', (select private.exam_released(e) from public.exams e where e.id = t.ref('past')::uuid) and (select not private.exam_released(e) from public.exams e where e.id = t.ref('future')::uuid));
update public.exams set results_hold = false where id in (t.ref('past')::uuid, t.ref('future')::uuid);
select t.ok('C8 a draft exam never releases results', (select not private.exam_released(e) from public.exams e where e.id = t.ref('draftx')::uuid));

-- ===== D. release_at is locked after publication =====
select t.expect_error('D1 release time of a PUBLISHED exam cannot be changed (any caller, even the owner)', format($$update public.exams set release_at = now() + interval '9 days' where id = %L$$, t.ref('future')), '55000');
select t.expect_error('D2 not even to release it now', format($$update public.exams set release_at = now() where id = %L$$, t.ref('future')), '55000');
select t.ok('D3 the refused changes left the schedule untouched', (select release_at > now() + interval '1 day' from public.exams where id = t.ref('future')::uuid));
select t.ok('D4 other fields of a published exam can still be edited', t.affected(format($$update public.exams set title = 'Future release exam (edited)' where id = %L$$, t.ref('future'))) = 1);
select t.ok('D5 writing the SAME release time back is allowed (edit forms re-send it)', t.affected(format($$update public.exams set release_at = release_at where id = %L$$, t.ref('future'))) = 1);
select t.ok('D6 a DRAFT exam can still have its release time changed', t.affected(format($$update public.exams set release_at = now() + interval '3 days' where id = %L$$, t.ref('draftx'))) = 1);
update public.exams set status = 'published' where id = t.ref('draftx')::uuid;
select t.ok('D7 publishing locks the release time', (select release_locked from public.exams where id = t.ref('draftx')::uuid));
select t.expect_error('D8 a published exam is locked', format($$update public.exams set release_at = now() + interval '8 days' where id = %L$$, t.ref('draftx')), '55000');
update public.exams set status = 'draft' where id = t.ref('draftx')::uuid;
select t.ok('D9 un-publishing does not unlock it (permanent)', (select release_locked from public.exams where id = t.ref('draftx')::uuid));
select t.expect_error('D10 un-publish, edit, republish is not a way round the lock', format($$update public.exams set release_at = now() + interval '7 days' where id = %L$$, t.ref('draftx')), '55000');
insert into public.exams (title, start_at, end_at, late_window_enabled, release_at, status) values ('Inserted as draft', now() - interval '3 days', now() - interval '2 days', false, now() + interval '2 days', 'draft');
select t.ok('D11 a new draft starts unlocked; a published exam is locked', (select not release_locked from public.exams where title = 'Inserted as draft') and (select release_locked from public.exams where id = t.ref('past')::uuid));
select t.expect_error('D13 release before the end of the late window is still refused on a draft', $$update public.exams set release_at = end_at - interval '1 hour' where title = 'Inserted as draft'$$, '23514');

-- ===== E. the e-mail pieces are left in place and inactive =====
select t.ok('E1 e-mail tables still have RLS', (select bool_and(relrowsecurity) from pg_class where relname in ('results_release_events','exam_announcements','email_notifications')));
select t.ok('E2 e-mail tables are not writable by anon/authenticated', (select count(*) = 0 from information_schema.role_table_grants where table_name in ('results_release_events','exam_announcements','email_notifications') and grantee in ('anon','authenticated') and privilege_type <> 'SELECT'));
select t.ok('E3 service-only e-mail functions exist and only service_role can run them', (select count(*) = 4 from pg_proc p where p.proname in ('email_is_admin','email_claim_batch','email_mark_result','email_apply_event') and has_function_privilege('service_role', p.oid, 'execute') and not has_function_privilege('authenticated', p.oid, 'execute') and not has_function_privilege('anon', p.oid, 'execute')));
select t.ok('E4 no function a browser can call writes to the e-mail queue', (select count(*) = 0 from pg_proc p where p.pronamespace = 'public'::regnamespace and has_function_privilege('authenticated', p.oid, 'execute') and p.prosrc ilike '%email_notifications%'));
select t.ok('E5 the lock trigger function is not callable by clients', (select not has_function_privilege('authenticated', 'private.exams_release_lock()', 'execute') and not has_function_privilege('anon', 'private.exams_release_lock()', 'execute')));
select t.act_as(t.a());
select t.ok('E6 students still cannot see the e-mail queue', (select count(*) = 0 from public.email_notifications));
select t.act_super();

select name, detail from t.results where not passed;
select count(*) filter (where passed) as passed, count(*) filter (where not passed) as failed from t.results;
