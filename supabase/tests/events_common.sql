-- NursePoint Academy - Stage 3 - certificates, QR verification and Hall of Fame DB tests (local PostgreSQL + stub; NOT Supabase).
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

-- ===== fixtures =====
select t.act_super();
update public.profiles set programme_id = (select id from public.programmes where slug='nd-nursing'), department_id = (select department_id from public.programmes where slug='nd-nursing')
 where email in ('a@test.local','b@test.local','g@test.local','h@test.local');
update public.profiles set level_id = (select id from public.academic_levels where programme_id=(select id from public.programmes where slug='nd-nursing') order by sort_order limit 1)
 where email in ('a@test.local','g@test.local');
insert into auth.users (id, email, email_confirmed_at, raw_user_meta_data) values ('d1000000-0000-0000-0000-0000000000a2','admin2@test.local', now(), '{}'), ('d2000000-0000-0000-0000-0000000000a3','admin3@test.local', now(), '{}');
insert into public.admins (id, full_name, email, is_active) values ('d1000000-0000-0000-0000-0000000000a2','Admin Two','admin2@test.local', true), ('d2000000-0000-0000-0000-0000000000a3','Admin Gone','admin3@test.local', false);
create function t.adm2() returns uuid language sql immutable as $$ select 'd1000000-0000-0000-0000-0000000000a2'::uuid $$;
create function t.adm3() returns uuid language sql immutable as $$ select 'd2000000-0000-0000-0000-0000000000a3'::uuid $$;
insert into t.refs select 'dep_a', department_id::text from public.profiles where id = t.a();
insert into t.refs select 'prog_a', programme_id::text from public.profiles where id = t.a();
insert into t.refs select 'lvl_a', level_id::text from public.profiles where id = t.a();
insert into t.refs select 'dep_c', department_id::text from public.profiles where id = t.c();
insert into t.refs select 'prog_other', id::text from public.programmes where department_id <> (select department_id from public.profiles where id = t.a()) limit 1;
create function t.ev(p_title text, p_extra jsonb default '{}') returns uuid language plpgsql as $$
begin return public.admin_save_event(jsonb_build_object('title', p_title, 'starts_at', (now() + interval '3 days')) || p_extra); end $$;
grant execute on function t.ev(text, jsonb) to authenticated;

-- snapshot of every EXISTING object before 0023 (functions, policies, tables, columns)
-- TEST-ONLY stand-in for Supabase Realtime's authorisation table
create schema realtime;
create table realtime.messages (id uuid primary key default gen_random_uuid(), topic text, extension text, payload jsonb);
create function realtime.topic() returns text language sql stable as $$ select nullif(current_setting('realtime.topic', true), '') $$;
alter table realtime.messages enable row level security;
grant usage on schema realtime to authenticated, anon;
grant select, insert on realtime.messages to authenticated;
grant execute on function realtime.topic() to authenticated;
create function t.topic(p text) returns void language plpgsql as $$ begin perform set_config('realtime.topic', p, false); end $$;
grant execute on function t.topic(text) to authenticated, anon;
create function realtime.send(payload jsonb, event text, topic text, private boolean default true) returns void language sql as $$ insert into realtime.messages (topic, extension, payload) values (topic, 'broadcast', payload || jsonb_build_object('_event', event)) $$;
select t.act_super();
insert into realtime.messages (topic, extension, payload) values ('event:x', 'presence', '{}');
create table t.snap_before as
  select 'fn' k, p.oid::regprocedure::text n, md5(p.prosrc || coalesce(p.proacl::text,'')) h from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname in ('public','private')
  union all select 'pol', schemaname||'.'||tablename||'.'||policyname, md5(coalesce(qual,'')||coalesce(with_check,'')||cmd::text) from pg_policies where schemaname = 'public'
  union all select 'col', table_name||'.'||column_name, data_type from information_schema.columns where table_schema = 'public';

-- shared fixtures for the Event Center suites: published books, a released exam with results
select t.act_super();
insert into public.books (id, title, author, applies_to_all, read_price, download_price, status, pdf_size_bytes, kind) values
 ('b1000000-0000-0000-0000-0000000000b1','Fundamentals of Nursing','Dr A',true,1000,2000,'published',1000,'book'),
 ('b2000000-0000-0000-0000-0000000000b2','Anatomy Lecture Notes','Dr B',true,500,500,'published',1000,'lecture_note'),
 ('b3000000-0000-0000-0000-0000000000b3','Midwifery Study Guide','Dr C',true,500,500,'published',1000,'study_guide'),
 ('b4000000-0000-0000-0000-0000000000b4','Unpublished Book','Dr D',true,500,500,'draft',null,'book');
insert into public.exams (id, title, start_at, end_at, release_at, status, total_marks, pass_mark, late_window_enabled)
 values ('e0000000-0000-0000-0000-0000000000e1','Nursing Exam One', now() - interval '10 days', now() - interval '9 days', now() - interval '5 days', 'published', 100, 50, false),
        ('e0000000-0000-0000-0000-0000000000e2','Future Exam', now() + interval '10 days', now() + interval '11 days', now() + interval '20 days', 'published', 100, 50, false);
insert into public.exam_results (exam_id, student_id, attempts_count, total, correct, score, percentage, passed) values
 ('e0000000-0000-0000-0000-0000000000e1', 'a0000000-0000-0000-0000-00000000000a', 1, 100, 90, 90, 90, true),
 ('e0000000-0000-0000-0000-0000000000e1', 'b0000000-0000-0000-0000-00000000000b', 1, 100, 90, 90, 90, true),
 ('e0000000-0000-0000-0000-0000000000e1', '91000000-0000-0000-0000-000000000091', 1, 100, 80, 80, 80, true),
 ('e0000000-0000-0000-0000-0000000000e1', '92000000-0000-0000-0000-000000000092', 1, 100, 70, 70, 70, true),
 ('e0000000-0000-0000-0000-0000000000e1', '93000000-0000-0000-0000-000000000093', 1, 100, 30, 30, 30, false),
 ('e0000000-0000-0000-0000-0000000000e1', 'f0000000-0000-0000-0000-00000000000f', 1, 100, 95, 95, 95, true),
 ('e0000000-0000-0000-0000-0000000000e2', 'a0000000-0000-0000-0000-00000000000a', 1, 100, 99, 99, 99, true);

insert into public.exam_attempts (exam_id, student_id, attempt_no, window_used, started_at, deadline, submitted_at, status, total, correct, score, percentage, passed)
 select r.exam_id, r.student_id, 1, 'main', now() - interval '9 days 2 hours', now() - interval '9 days', now() - interval '9 days 1 hour', 'submitted', r.total, r.correct, r.score, r.percentage, r.passed from public.exam_results r;
update public.exam_results r set attempt_id = (select a.id from public.exam_attempts a where a.exam_id = r.exam_id and a.student_id = r.student_id);
