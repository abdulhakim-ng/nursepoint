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
create table t.snap_before as
  select 'fn' k, p.oid::regprocedure::text n, md5(p.prosrc || coalesce(p.proacl::text,'')) h from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname in ('public','private')
  union all select 'pol', schemaname||'.'||tablename||'.'||policyname, md5(coalesce(qual,'')||coalesce(with_check,'')||cmd::text) from pg_policies where schemaname = 'public'
  union all select 'col', table_name||'.'||column_name, data_type from information_schema.columns where table_schema = 'public';
create table t.cnt_before as select (select count(*) from public.exams) exams, (select count(*) from public.exam_results) results, (select count(*) from public.certificates) certs, (select count(*) from public.profiles) profiles, (select count(*) from public.book_access) access;
\i ../migrations/0023_event_center_e1.sql

-- ===== A. nothing existing changed =====
select t.act_super();
select t.ok('A1 no existing function, policy or column was changed or removed by 0023',
  (select count(*) = 0 from t.snap_before b where not exists (select 1 from (
     select 'fn' k, p.oid::regprocedure::text n, md5(p.prosrc || coalesce(p.proacl::text,'')) h from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname in ('public','private')
     union all select 'pol', schemaname||'.'||tablename||'.'||policyname, md5(coalesce(qual,'')||coalesce(with_check,'')||cmd::text) from pg_policies where schemaname = 'public'
     union all select 'col', table_name||'.'||column_name, data_type from information_schema.columns where table_schema = 'public') a where a.k = b.k and a.n = b.n and a.h = b.h)));
select t.ok('A2 existing data counts unchanged', (select (select count(*) from public.exams) = exams and (select count(*) from public.exam_results) = results and (select count(*) from public.certificates) = certs and (select count(*) from public.profiles) = profiles and (select count(*) from public.book_access) = access from t.cnt_before));
select t.ok('A3 new tables have RLS enabled', (select bool_and(relrowsecurity) from pg_class where relname in ('events','event_audit_log') and relnamespace = 'public'::regnamespace));
select t.ok('A4 new tables are not writable by anon or authenticated (no INSERT/UPDATE/DELETE/TRUNCATE grants)', (select count(*) = 0 from information_schema.role_table_grants where table_name in ('events','event_audit_log') and grantee in ('anon','authenticated') and privilege_type in ('INSERT','UPDATE','DELETE','TRUNCATE')));
select t.ok('A5 anon cannot execute any event function', (select count(*) = 0 from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname like 'admin\_%event%' or p.proname in ('my_events','my_event','event_history')) and has_function_privilege('anon', p.oid, 'execute')));
select t.ok('A6 every new function has a fixed search_path and every public one is SECURITY DEFINER', (select bool_and((prosecdef or pronamespace::regnamespace::text = 'private') and 'search_path=""' = any(proconfig)) from pg_proc where proname in ('admin_save_event','admin_set_event_host','admin_start_event','admin_end_event','admin_cancel_event','admin_set_event_history','admin_events','admin_event_overview','admin_event_hosts','admin_event_audit','my_events','my_event','event_history','event_audit','event_eligible','event_json')));
select t.ok('A7 text only: no audio, video, voice or microphone object exists in the event tables or functions', (select count(*) = 0 from (select column_name n from information_schema.columns where table_name like 'event%' union all select proname from pg_proc where proname like '%event%') x where n ~* '(audio|video|voice|micro|record|stream|agora|livekit)'));
select t.ok('A8 the event tables are not published to Realtime in E1 (no live data channel exists yet)', (select count(*) = 0 from pg_publication_tables where tablename in ('events','event_audit_log')));

-- ===== B. administrator creation and validation =====
select t.act_as(t.adm());
insert into t.refs values ('e1', t.ev('Excellence Awards 2026', '{"description":"Annual recognition event","banner_theme":"gold"}')::text);
select t.act_super();
select t.ok('B1 admin creates an event: scheduled, creator is host, cap 150, retention 90, chat off', (select status = 'scheduled' and host_id = t.adm() and created_by = t.adm() and participant_cap = 150 and chat_retention_days = 90 and not chat_enabled and banner_theme = 'gold' from public.events where id = t.ref('e1')::uuid));
select t.ok('B2 creation is audited', (select count(*) = 1 from public.event_audit_log where action = 'event_created' and event_id = t.ref('e1')::uuid and admin_id = t.adm()));
select t.act_as(t.a());
select t.expect_error('B3 a student cannot create an event', $$select public.admin_save_event('{"title":"Sneaky event","starts_at":"2030-01-01T10:00:00Z"}'::jsonb)$$, '42501');
select t.expect_error('B4 a student cannot start an event', format($$select public.admin_start_event(%L)$$, t.ref('e1')), '42501');
select t.expect_error('B5 a student cannot cancel an event', format($$select public.admin_cancel_event(%L, 'no reason at all')$$, t.ref('e1')), '42501');
select t.expect_error('B6 a student cannot nominate a host', format($$select public.admin_set_event_host(%L, %L)$$, t.ref('e1'), t.a()), '42501');
select t.expect_error('B7 a student cannot read the admin list', $$select public.admin_events()$$, '42501');
select t.expect_error('B8 a student cannot read the audit log through the function', $$select public.admin_event_audit()$$, '42501');
select t.expect_error('B9 a student cannot insert into events directly', $$insert into public.events (title, starts_at) values ('Direct insert', now())$$, '42501');
select t.expect_error('B10 a student cannot update events directly', $$update public.events set title = 'Hacked'$$, '42501');
select t.expect_error('B11 a student cannot delete events directly', $$delete from public.events$$, '42501');
select t.ok('B12 a student sees no rows when selecting from events directly (RLS)', (select count(*) = 0 from public.events));
select t.ok('B13 a student sees no rows in the audit table (RLS)', (select count(*) = 0 from public.event_audit_log));
select t.act_anon();
select t.expect_error('B14 anon cannot call my_events', $$select public.my_events()$$, '42501');
select t.expect_error('B15 anon cannot read events', $$select count(*) from public.events$$, '42501');
select t.act_as(t.f());
select t.expect_error('B16 a deactivated student cannot call my_events', $$select public.my_events()$$, '42501');
select t.act_as(t.adm());
select t.expect_error('B17 title too short', $$select public.admin_save_event('{"title":"ab","starts_at":"2030-01-01T10:00:00Z"}'::jsonb)$$, '23514');
select t.expect_error('B18 start time required', $$select public.admin_save_event('{"title":"No start time"}'::jsonb)$$, '22023');
select t.expect_error('B19 end must be after start', $$select public.admin_save_event('{"title":"Backwards event","starts_at":"2030-01-01T10:00:00Z","expected_end_at":"2030-01-01T09:00:00Z"}'::jsonb)$$, '23514');
select t.expect_error('B20 participant cap 0 refused', $$select public.admin_save_event('{"title":"Cap zero","starts_at":"2030-01-01T10:00:00Z","participant_cap":0}'::jsonb)$$, '23514');
select t.expect_error('B21 participant cap above the Free plan limit (200) refused', $$select public.admin_save_event('{"title":"Cap huge","starts_at":"2030-01-01T10:00:00Z","participant_cap":201}'::jsonb)$$, '23514');
select t.expect_error('B22 unknown banner theme refused', $$select public.admin_save_event('{"title":"Odd theme","starts_at":"2030-01-01T10:00:00Z","banner_theme":"neon"}'::jsonb)$$, '23514');
select t.expect_error('B23 programme without department refused', format($$select public.admin_save_event(jsonb_build_object('title','Bad restriction','starts_at','2030-01-01T10:00:00Z','programme_id',%L))$$, t.ref('prog_a')), '22023');
select t.expect_error('B24 programme from another department refused', format($$select public.admin_save_event(jsonb_build_object('title','Bad restriction two','starts_at','2030-01-01T10:00:00Z','department_id',%L,'programme_id',%L))$$, t.ref('dep_c'), t.ref('prog_a')), '22023');
select t.expect_error('B25 level without programme refused', format($$select public.admin_save_event(jsonb_build_object('title','Bad restriction three','starts_at','2030-01-01T10:00:00Z','level_id',%L))$$, t.ref('lvl_a')), '22023');
select t.expect_error('B26 host must be an administrator', format($$select public.admin_save_event(jsonb_build_object('title','Host student','starts_at','2030-01-01T10:00:00Z','host_id',%L))$$, t.a()), '22023');
select t.expect_error('B27 host must be an ACTIVE administrator', format($$select public.admin_save_event(jsonb_build_object('title','Host inactive','starts_at','2030-01-01T10:00:00Z','host_id',%L))$$, t.adm3()), '22023');
select t.expect_error('B28 unknown event id', $$select public.admin_save_event('{"id":"00000000-0000-0000-0000-00000000dead","title":"Ghost event"}'::jsonb)$$, 'P0002');
select t.expect_error('B29 invalid date text', $$select public.admin_save_event('{"title":"Bad date","starts_at":"not a date"}'::jsonb)$$);
select t.act_super();
select t.ok('B30 no event was created by a refused request', (select count(*) = 1 from public.events));

-- ===== C. restrictions: who can see which event =====
select t.act_as(t.adm());
insert into t.refs values
 ('e_all',  t.ev('Open to every student')::text),
 ('e_dep',  t.ev('Department only', jsonb_build_object('department_id', t.ref('dep_a')))::text),
 ('e_prog', t.ev('Programme only', jsonb_build_object('department_id', t.ref('dep_a'), 'programme_id', t.ref('prog_a')))::text),
 ('e_lvl',  t.ev('Level only', jsonb_build_object('department_id', t.ref('dep_a'), 'programme_id', t.ref('prog_a'), 'level_id', t.ref('lvl_a')))::text),
 ('e_dep_c', t.ev('Other department only', jsonb_build_object('department_id', t.ref('dep_c')))::text);
select t.act_super();
create function t.titles(p_key text) returns text[] language plpgsql as $$
declare r jsonb := public.my_events();
begin return coalesce((select array_agg(x ->> 'title' order by x ->> 'title') from jsonb_array_elements(r -> p_key) x), '{}'); end $$;
grant execute on function t.titles(text) to authenticated;
select t.act_as(t.a());
select t.ok('C1 student A (programme + level matched) sees all four events that fit and not the other department', (select t.titles('upcoming') = array['Department only','Excellence Awards 2026','Level only','Open to every student','Programme only']));
select t.act_as(t.b());
select t.ok('C2 student B (same programme, no level) does not see the level-restricted event', (select t.titles('upcoming') = array['Department only','Excellence Awards 2026','Open to every student','Programme only']));
select t.act_as(t.c());
select t.ok('C3 student C (other department) sees the open events and its own department only', (select t.titles('upcoming') = array['Excellence Awards 2026','Open to every student','Other department only']));
select t.expect_error('C4 student C asking for a restricted event gets event_not_found', format($$select public.my_event(%L)$$, t.ref('e_prog')), 'P0002');
select t.expect_error('C5 asking for a non-existent event gives the same error (no information leak)', $$select public.my_event('00000000-0000-0000-0000-00000000dead')$$, 'P0002');
select t.ok('C6 student C can open an event that fits', (select public.my_event(t.ref('e_all')::uuid) ->> 'title' = 'Open to every student'));
select t.act_as(t.adm());
select t.ok('C7 admin sees the eligible count of a restricted event (admin only)', (select (x ->> 'eligible_count')::int = (select count(*) from public.profiles where account_status = 'active' and department_id = t.ref('dep_a')::uuid) from jsonb_array_elements(public.admin_events()) x where x ->> 'title' = 'Department only'));
select t.ok('C8 eligible count of an open event = all active students (the deactivated one is excluded)', (select (x ->> 'eligible_count')::int = (select count(*) from public.profiles where account_status = 'active') from jsonb_array_elements(public.admin_events()) x where x ->> 'title' = 'Open to every student'));
select t.ok('C9 restriction names are shown (department, programme, level)', (select x ->> 'department_name' is not null and x ->> 'programme_name' is not null and x ->> 'level_name' is not null from jsonb_array_elements(public.admin_events()) x where x ->> 'title' = 'Level only'));
select t.act_as(t.a());
select t.ok('C10 students never receive admin-only fields', (select not (x ? 'cancel_reason' or x ? 'eligible_count' or x ? 'created_by' or x ? 'host_id' or x ? 'history_published' or x ? 'chat_retention_days') from jsonb_array_elements(public.my_events() -> 'upcoming') x limit 1));
select t.ok('C11 students see the host name', (select x ->> 'host_name' = 'Admin One' from jsonb_array_elements(public.my_events() -> 'upcoming') x where x ->> 'title' = 'Open to every student'));

-- ===== D. lifecycle =====
select t.act_as(t.adm());
select t.ok('D1 starting a scheduled event works', (public.admin_start_event(t.ref('e1')::uuid))::text = '');
select t.act_super();
select t.ok('D2 event is live with a start time', (select status = 'live' and started_at is not null from public.events where id = t.ref('e1')::uuid));
select t.act_as(t.adm());
select t.expect_error('D3 starting a live event again is refused', format($$select public.admin_start_event(%L)$$, t.ref('e1')), '55000');
select t.expect_error('D4 a live event cannot be cancelled (it must be ended)', format($$select public.admin_cancel_event(%L, 'changed my mind')$$, t.ref('e1')), '55000');
select t.expect_error('D5 history cannot be published before the event has ended', format($$select public.admin_set_event_history(%L, true, 'x')$$, t.ref('e1')), '55000');
select t.ok('D6 editing a live event changes only the description (title, time, restriction stay)', (select public.admin_save_event(jsonb_build_object('id', t.ref('e1'), 'title', 'RENAMED', 'description', 'Updated while live', 'department_id', t.ref('dep_c'), 'starts_at', '2031-01-01T00:00:00Z')) = t.ref('e1')::uuid));
select t.act_super();
select t.ok('D7 live edit kept title, time and restrictions but updated the description', (select title = 'Excellence Awards 2026' and description = 'Updated while live' and department_id is null and starts_at < '2030-12-31' from public.events where id = t.ref('e1')::uuid));
select t.act_as(t.a());
select t.ok('D8 a student sees the live event under Live', (select 'Excellence Awards 2026' = any (t.titles('live'))));
select t.act_as(t.adm());
select t.ok('D9 ending a live event works', (public.admin_end_event(t.ref('e1')::uuid))::text = '');
select t.act_super();
select t.ok('D10 event is ended with times and chat switched off', (select status = 'ended' and ended_at >= started_at and not chat_enabled from public.events where id = t.ref('e1')::uuid));
select t.act_as(t.adm());
select t.expect_error('D11 ending twice is refused', format($$select public.admin_end_event(%L)$$, t.ref('e1')), '55000');
select t.expect_error('D12 an ended event cannot be edited', format($$select public.admin_save_event(jsonb_build_object('id', %L, 'title', 'Changed after end'))$$, t.ref('e1')), '55000');
select t.expect_error('D13 an ended event cannot be cancelled', format($$select public.admin_cancel_event(%L, 'too late now')$$, t.ref('e1')), '55000');
select t.expect_error('D14 an ended event cannot be started', format($$select public.admin_start_event(%L)$$, t.ref('e1')), '55000');
select t.expect_error('D15 ending a scheduled event is refused', format($$select public.admin_end_event(%L)$$, t.ref('e_all')), '55000');
select t.expect_error('D16 cancelling needs a reason of at least 5 characters', format($$select public.admin_cancel_event(%L, 'no')$$, t.ref('e_all')), '22023');
select t.ok('D17 cancelling a scheduled event with a reason works', (public.admin_cancel_event(t.ref('e_dep_c')::uuid, 'Venue not available'))::text = '');
select t.expect_error('D18 a cancelled event cannot be cancelled again', format($$select public.admin_cancel_event(%L, 'cancel again please')$$, t.ref('e_dep_c')), '55000');
select t.expect_error('D19 a cancelled event cannot be started', format($$select public.admin_start_event(%L)$$, t.ref('e_dep_c')), '55000');
select t.expect_error('D20 a cancelled event cannot be edited', format($$select public.admin_save_event(jsonb_build_object('id', %L, 'title', 'Revive attempt'))$$, t.ref('e_dep_c')), '55000');
select t.ok('D21 a scheduled event can be fully edited (title, time, restriction cleared)', (select public.admin_save_event(jsonb_build_object('id', t.ref('e_dep'), 'title', 'Department only renamed', 'department_id', null, 'starts_at', now() + interval '5 days')) = t.ref('e_dep')::uuid));
select t.act_as(t.c());
select t.ok('D22 after the restriction was cleared student C sees the renamed event', ('Department only renamed' = any (t.titles('upcoming'))));
select t.ok('D23 student C sees the cancelled event of its own department, without the admin-only reason', (select count(*) = 1 and bool_and(not (x ? 'cancel_reason')) from jsonb_array_elements(public.my_events() -> 'cancelled') x));
select t.act_as(t.a());
select t.ok('D24 student A does not see a cancelled event of another department', (select cardinality(t.titles('cancelled')) = 0));
select t.act_super();
select t.ok('D25 database constraint: a live row without a start time is impossible', (select count(*) = 0 from public.events where status = 'live' and started_at is null));
select t.expect_error('D26 database constraint refuses a cancelled event without a reason', format($$update public.events set status = 'cancelled', cancelled_at = now() where id = %L$$, t.ref('e_all')), '23514');
select t.expect_error('D27 database constraint refuses published history on an event that has not ended', format($$update public.events set history_published = true where id = %L$$, t.ref('e_all')), '23514');

-- ===== E. host nomination =====
select t.act_as(t.adm2());
select t.ok('E1 another active administrator may nominate a host', (public.admin_set_event_host(t.ref('e_all')::uuid, t.adm2()))::text = '');
select t.act_super();
select t.ok('E2 the host changed and is audited with the previous host', (select host_id = t.adm2() from public.events where id = t.ref('e_all')::uuid) and (select count(*) = 1 from public.event_audit_log where action = 'event_host_set' and (detail ->> 'previous_host')::uuid = t.adm() and admin_id = t.adm2()));
select t.act_as(t.adm());
select t.expect_error('E3 a student cannot be host', format($$select public.admin_set_event_host(%L, %L)$$, t.ref('e_all'), t.b()), '22023');
select t.expect_error('E4 a deactivated administrator cannot be host', format($$select public.admin_set_event_host(%L, %L)$$, t.ref('e_all'), t.adm3()), '22023');
select t.expect_error('E5 host cannot be cleared', format($$select public.admin_set_event_host(%L, null)$$, t.ref('e_all')), '22023');
select t.expect_error('E6 host of an ended event cannot be changed', format($$select public.admin_set_event_host(%L, %L)$$, t.ref('e1'), t.adm2()), '55000');
select t.ok('E7 the host list contains active administrators only', (select jsonb_array_length(public.admin_event_hosts()) = 2));
select t.act_as(t.b());
select t.ok('E8 students see the new host name', (select x ->> 'host_name' = 'Admin Two' from jsonb_array_elements(public.my_events() -> 'upcoming') x where x ->> 'title' = 'Open to every student'));

-- ===== F. history foundation =====
select t.act_as(t.a());
select t.expect_error('F1 an ended event is invisible while history is not published', format($$select public.my_event(%L)$$, t.ref('e1')), 'P0002');
select t.ok('F2 the history list is empty before publishing', (select jsonb_array_length(public.event_history()) = 0));
select t.act_as(t.adm());
select t.ok('F3 admin publishes history with an approved note', (public.admin_set_event_history(t.ref('e1')::uuid, true, 'Thank you to everyone who attended.'))::text = '');
select t.act_as(t.a());
select t.ok('F4 student now sees the event in history with the note and no admin-only data', (select jsonb_array_length(public.event_history()) = 1 and (public.event_history() -> 0 ->> 'history_note') = 'Thank you to everyone who attended.' and not (public.event_history() -> 0) ? 'eligible_count'));
select t.ok('F5 student can open the published event', (select public.my_event(t.ref('e1')::uuid) ->> 'status' = 'ended'));
select t.act_as(t.c());
select t.ok('F6 history respects restrictions (event had no restriction after the live edit, so C sees it)', (select jsonb_array_length(public.event_history()) = 1));
select t.act_as(t.adm());
select t.expect_error('F7 history note limited to 2000 characters', format($$select public.admin_set_event_history(%L, true, repeat('x', 2001))$$, t.ref('e1')), '22023');
select t.ok('F8 admin hides the history again', (public.admin_set_event_history(t.ref('e1')::uuid, false, null))::text = '');
select t.act_as(t.a());
select t.ok('F9 hidden history disappears for students', (select jsonb_array_length(public.event_history()) = 0));
select t.act_as(t.adm());
select t.ok('F10 admin can filter by status and sees ended events with private fields', (select count(*) = 1 and bool_and(x ? 'history_published') from jsonb_array_elements(public.admin_events('ended')) x));
select t.expect_error('F11 unknown status filter refused', $$select public.admin_events('bogus')$$, '22023');
select t.ok('F12 overview counts are right', (select (public.admin_event_overview() ->> 'live')::int = 0 and (public.admin_event_overview() ->> 'ended')::int = 1 and (public.admin_event_overview() ->> 'cancelled')::int = 1 and (public.admin_event_overview() ->> 'scheduled')::int = 4));

-- ===== G. audit trail =====
select t.act_as(t.adm());
select t.ok('G1 every lifecycle action is in the audit log', (select count(distinct action) = 8 from public.event_audit_log where action in ('event_created','event_updated','event_started','event_ended','event_cancelled','event_host_set','history_published','history_hidden')));
select t.ok('G2 admin_event_audit returns entries with admin and event names, newest first', (select jsonb_array_length(public.admin_event_audit(null, 500)) >= 12 and (public.admin_event_audit(null, 5) -> 0 ->> 'admin_name') is not null));
select t.ok('G3 audit can be filtered by event', (select bool_and((x ->> 'event_id')::uuid = t.ref('e1')::uuid) from jsonb_array_elements(public.admin_event_audit(t.ref('e1')::uuid, 100)) x));
select t.expect_error('G4 audit rows cannot be edited even by an administrator through the API', $$update public.event_audit_log set action = 'x'$$, '42501');
select t.expect_error('G5 audit rows cannot be deleted through the API', $$delete from public.event_audit_log$$, '42501');
select t.ok('G6 an administrator can read events directly (RLS policy)', (select count(*) = 6 from public.events));

-- ===== H. rollback =====
select t.act_super();
create table t.ex_before as select count(*) n from public.exams;
\i ../rollback/0023_rollback.sql
select t.ok('H1 rollback removes every Event Center object', (select count(*) = 0 from pg_proc where proname in ('admin_save_event','admin_set_event_host','admin_start_event','admin_end_event','admin_cancel_event','admin_set_event_history','admin_events','admin_event_overview','admin_event_hosts','admin_event_audit','my_events','my_event','event_history','event_audit','event_eligible','event_json')) and (select count(*) = 0 from pg_class where relname in ('events','event_audit_log')));
select t.ok('H2 rollback leaves the existing platform untouched', (select n from t.ex_before) = (select count(*) from public.exams)
  and (select count(*) = 0 from t.snap_before b where not exists (select 1 from (
     select 'fn' k, p.oid::regprocedure::text n, md5(p.prosrc || coalesce(p.proacl::text,'')) h from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname in ('public','private')
     union all select 'pol', schemaname||'.'||tablename||'.'||policyname, md5(coalesce(qual,'')||coalesce(with_check,'')||cmd::text) from pg_policies where schemaname = 'public'
     union all select 'col', table_name||'.'||column_name, data_type from information_schema.columns where table_schema = 'public') a where a.k = b.k and a.n = b.n and a.h = b.h)));

select t.act_super();
select name, detail from t.results where not passed;
select count(*) filter (where passed) as passed, count(*) filter (where not passed) as failed from t.results;
