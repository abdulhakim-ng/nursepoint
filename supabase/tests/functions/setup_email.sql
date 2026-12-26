-- Fixtures for the e-mail Edge Function tests (local PostgreSQL + stub; NOT Supabase) (local PostgreSQL + stub; NOT Supabase). Migration 0021.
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
\i ../migrations/0022_restore_original_release.sql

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



select t.act_super();
insert into public.exams (title, start_at, end_at, late_window_enabled, release_at, status, pass_mark, total_marks) values ('Mail exam', now() - interval '3 days', now() - interval '2 days', false, now() + interval '3 days', 'published', 50, 100);
select t.mkres((select id from public.exams where title = 'Mail exam'), t.a(), 90); select t.mkres((select id from public.exams where title = 'Mail exam'), t.b(), 70);
select t.mkres((select id from public.exams where title = 'Mail exam'), t.g(), 80); select t.mkres((select id from public.exams where title = 'Mail exam'), t.c(), 40);
-- (admin_emergency_release was removed by 0022; the e-mail functions are inactive in production, so the tests enqueue directly)
select t.act_super();
select private.enqueue_emails('results_released', (select id from public.exams where title = 'Mail exam'), (select id::text from public.exams where title = 'Mail exam'), 'completed', '{"exam_title":"Mail exam"}');
