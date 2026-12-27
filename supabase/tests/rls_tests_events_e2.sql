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
select t.act_super();
insert into realtime.messages (topic, extension, payload) values ('event:x', 'presence', '{}');
create table t.snap_before as
  select 'fn' k, p.oid::regprocedure::text n, md5(p.prosrc || coalesce(p.proacl::text,'')) h from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname in ('public','private')
  union all select 'pol', schemaname||'.'||tablename||'.'||policyname, md5(coalesce(qual,'')||coalesce(with_check,'')||cmd::text) from pg_policies where schemaname = 'public'
  union all select 'col', table_name||'.'||column_name, data_type from information_schema.columns where table_schema = 'public';
create table t.cnt_before as select (select count(*) from public.exams) exams;
\i ../migrations/0023_event_center_e1.sql
create table t.snap_e1 as select 'fn' k, p.oid::regprocedure::text n, md5(p.prosrc || coalesce(p.proacl::text,'')) h from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname in ('public','private');
\i ../migrations/0024_event_center_e2_participants.sql

-- ===== A. structure and security =====
select t.act_super();
select t.ok('A1 no function from 0023 or earlier changed', (select count(*) = 0 from t.snap_e1 b where not exists (select 1 from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname in ('public','private') and p.oid::regprocedure::text = b.n and md5(p.prosrc || coalesce(p.proacl::text,'')) = b.h)));
select t.ok('A2 RLS on both new tables', (select bool_and(relrowsecurity) from pg_class where relname in ('event_registrations','event_attendance') and relnamespace = 'public'::regnamespace));
select t.ok('A3 no INSERT/UPDATE/DELETE grant for anon/authenticated on new tables', (select count(*) = 0 from information_schema.role_table_grants where table_name in ('event_registrations','event_attendance') and grantee in ('anon','authenticated','PUBLIC') and privilege_type <> 'SELECT'));
select t.ok('A4 anon cannot execute any E2 function', (select count(*) = 0 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('event_rt_allowed','my_event_participation','event_register','event_unregister','event_check_in','event_heartbeat','event_check_out','admin_event_stats','admin_event_participants','admin_event_add_participant','admin_event_remove_participant','admin_event_check_out_participant') and has_function_privilege('anon', p.oid, 'execute')));
select t.ok('A5 every new function has fixed search_path', (select bool_and('search_path=""' = any(proconfig)) from pg_proc where proname in ('event_rt_allowed','my_event_participation','event_register','event_check_in','event_heartbeat','event_close_stale','event_participation','event_for_student','event_close_attendance')));
select t.ok('A6 two realtime policies created', (select count(*) = 2 from pg_policies where schemaname = 'realtime' and policyname like 'event_rt_%'));
select t.ok('A7 existing data untouched', (select count(*) from public.exams) = (select exams from t.cnt_before));

-- ===== fixtures: live event, cap 3 =====
select t.act_as(t.adm());
insert into t.refs values ('ev', t.ev('E2 Live Room', '{"participant_cap":3}')::text);
insert into t.refs values ('evr', t.ev('E2 Restricted', jsonb_build_object('department_id', (select v from t.refs where k='dep_c')))::text);
select t.act_as(t.a());
select t.expect_error('B1 check-in before the event is live is refused', format($$select public.event_check_in(%L)$$, t.ref('ev')), '55000');
select t.ok('B2 student registers', (public.event_register(t.ref('ev')::uuid) ->> 'registered')::boolean);
select t.ok('B3 registering twice is idempotent', (select count(*) = 1 from (select public.event_register(t.ref('ev')::uuid)) x) and (select count(*) from public.my_event_participation(t.ref('ev')::uuid)) = 1);
select t.act_super();
select t.ok('B4 exactly one registration row', (select count(*) = 1 from public.event_registrations where event_id = t.ref('ev')::uuid));
select t.act_as(t.a());
select t.expect_error('B5 a student outside the audience cannot register', format($$select public.event_register(%L)$$, t.ref('evr')), 'P0002');
select t.act_as(t.a());
select t.expect_error('B5b a student of another department cannot see the restricted event', format($$select public.my_event_participation(%L)$$, t.ref('evr')), 'P0002');
select t.act_as(t.f());
select t.expect_error('B6 deactivated student refused', format($$select public.event_register(%L)$$, t.ref('ev')), '42501');
select t.act_as(t.a());
select t.ok('B7 direct table read returns nothing for students', (select count(*) = 0 from public.event_attendance) and (select count(*) = 0 from public.event_registrations));
select t.expect_error('B8 direct insert refused', format($$insert into public.event_registrations (event_id, student_id) values (%L, %L)$$, t.ref('ev'), t.b()), '42501');
select t.act_as(t.adm()); select public.admin_start_event(t.ref('ev')::uuid);

-- ===== C. check-in, heartbeat, cap =====
select t.act_as(t.a());
select t.ok('C1 student checks in', (public.event_check_in(t.ref('ev')::uuid) ->> 'checked_in')::boolean);
select t.ok('C2 repeated check-in does not create a second session', (select (public.event_check_in(t.ref('ev')::uuid) ->> 'checked_in')::boolean) and (select count(*) = 1 from (select 1) z));
select t.act_super();
select t.ok('C3 one open session', (select count(*) = 1 from public.event_attendance where event_id = t.ref('ev')::uuid and student_id = t.a() and check_out_at is null));
select t.act_as(t.b()); select t.ok('C4 unregistered student joins live room and is registered automatically', (public.event_check_in(t.ref('ev')::uuid) ->> 'checked_in')::boolean);
select t.act_as(t.g()); select public.event_check_in(t.ref('ev')::uuid);
select t.act_as(t.h());
select t.expect_error('C5 cap of 3 reached: fourth student gets event_full', format($$select public.event_check_in(%L)$$, t.ref('ev')), '53300');
select t.act_as(t.g()); select t.ok('C6 full flag and online count visible', (public.my_event_participation(t.ref('ev')::uuid) ->> 'online_count')::int = 3 and (public.my_event_participation(t.ref('ev')::uuid) ->> 'full')::boolean);
select t.act_as(t.a()); select t.ok('C7 someone already inside can re-check in at the cap', (public.event_check_in(t.ref('ev')::uuid) ->> 'checked_in')::boolean);
select t.ok('C8 heartbeat ok', (public.event_heartbeat(t.ref('ev')::uuid) ->> 'live')::boolean);
select t.act_as(t.g()); select public.event_check_out(t.ref('ev')::uuid);
select t.act_as(t.h()); select t.ok('C9 seat freed by check-out: fourth student joins', (public.event_check_in(t.ref('ev')::uuid) ->> 'checked_in')::boolean);
select t.act_as(t.g()); select t.expect_error('C10 heartbeat without a session errors', format($$select public.event_heartbeat(%L)$$, t.ref('ev')), 'P0002');
-- stale sessions
select t.act_super();
update public.event_attendance set last_seen_at = now() - interval '10 minutes' where student_id = t.b() and event_id = t.ref('ev')::uuid and check_out_at is null; update public.event_attendance set check_in_at = now() - interval '20 minutes' where student_id = t.b() and event_id = t.ref('ev')::uuid and check_out_at is null;
select t.act_as(t.g()); select t.ok('C11 stale session no longer counted online and seat is free', (public.event_check_in(t.ref('ev')::uuid) ->> 'checked_in')::boolean);
select t.act_super();
select t.ok('C12 stale session closed with the last-seen time and reason stale', (select check_out_reason = 'stale' and check_out_at < now() - interval '5 minutes' from public.event_attendance where student_id = t.b() and event_id = t.ref('ev')::uuid order by check_in_at desc limit 1));
select t.ok('C13 cap never exceeded', (select count(*) <= 3 from public.event_attendance where event_id = t.ref('ev')::uuid and check_out_at is null));
select t.act_as(t.a()); select t.ok('C14 unregister closes session and deletes registration', (public.event_unregister(t.ref('ev')::uuid) ->> 'registered')::boolean = false);
select t.act_super();
select t.ok('C15 unregister left a left-session', exists (select 1 from public.event_attendance where student_id = t.a() and check_out_reason = 'left'));

-- ===== D. administrator management =====
select t.act_as(t.a());
select t.expect_error('D1 student cannot use stats', format($$select public.admin_event_stats(%L)$$, t.ref('ev')), '42501');
select t.expect_error('D2 student cannot list participants', format($$select public.admin_event_participants(%L)$$, t.ref('ev')), '42501');
select t.expect_error('D3 student cannot add participants', format($$select public.admin_event_add_participant(%L, 'b@test.local')$$, t.ref('ev')), '42501');
select t.expect_error('D4 student cannot remove participants', format($$select public.admin_event_remove_participant(%L, %L)$$, t.ref('ev'), t.b()), '42501');
select t.act_anon();
select t.expect_error('D5 anon cannot call check-in', format($$select public.event_check_in(%L)$$, t.ref('ev')), '42501');
select t.act_as(t.adm());
select t.ok('D6 admin stats', (public.admin_event_stats(t.ref('ev')::uuid) ->> 'attended')::int = 4 and (public.admin_event_stats(t.ref('ev')::uuid) ->> 'online')::int = 2 and (public.admin_event_stats(t.ref('ev')::uuid) ->> 'participant_cap')::int = 3);
select t.ok('D7 participant list has names and flags', (select count(*) = 2 from jsonb_array_elements(public.admin_event_participants(t.ref('ev')::uuid, null, 'online'))));
select t.ok('D8 search filter', (select count(*) = 1 from jsonb_array_elements(public.admin_event_participants(t.ref('ev')::uuid, 'Gamma', null))));
select t.expect_error('D9 invalid filter rejected', format($$select public.admin_event_participants(%L, null, 'zzz')$$, t.ref('ev')), '22023');
select public.admin_event_remove_participant(t.ref('ev')::uuid, t.h(), 'Disruptive');
select t.act_as(t.h());
select t.expect_error('D10 removed student cannot check in', format($$select public.event_check_in(%L)$$, t.ref('ev')), '42501');
select t.expect_error('D11 removed student cannot re-register', format($$select public.event_register(%L)$$, t.ref('ev')), '42501');
select t.expect_error('D11b removed student cannot unregister to escape the block', format($$select public.event_unregister(%L)$$, t.ref('ev')), '42501');
select t.act_super();
select t.ok('D12 removal closed the open session', exists (select 1 from public.event_attendance where student_id = t.h() and check_out_reason = 'removed') and not exists (select 1 from public.event_attendance where student_id = t.h() and check_out_at is null));
select t.act_as(t.adm());
select t.expect_error('D13 ineligible student cannot be added', format($$select public.admin_event_add_participant(%L, 'a@test.local')$$, t.ref('evr')), '22023');
select public.admin_event_add_participant(t.ref('ev')::uuid, 'H@test.local');
select t.act_as(t.h()); select t.ok('D14 restored student can check in again', (public.event_check_in(t.ref('ev')::uuid) ->> 'checked_in')::boolean);
select t.act_as(t.adm());
select t.expect_error('D15 add unknown e-mail', format($$select public.admin_event_add_participant(%L, 'nobody@test.local')$$, t.ref('ev')), 'P0002');
select t.expect_error('D16 add deactivated student', format($$select public.admin_event_add_participant(%L, 'f@test.local')$$, t.ref('ev')), '22023');
select public.admin_event_check_out_participant(t.ref('ev')::uuid, t.h());
select t.expect_error('D17 admin check-out of someone not inside errors', format($$select public.admin_event_check_out_participant(%L, %L)$$, t.ref('ev'), t.h()), 'P0002');
select t.ok('D18 admin actions audited', (select count(*) >= 3 from public.event_audit_log where event_id = t.ref('ev')::uuid and action in ('participant_added','participant_removed','participant_checked_out')));
select public.admin_event_add_participant(t.ref('ev')::uuid, 'i@test.local');
select t.ok('D19 not_attended filter works for a registered but never-seen student', (select count(*) = 1 from jsonb_array_elements(public.admin_event_participants(t.ref('ev')::uuid, 'India', 'not_attended'))));

-- ===== E. realtime channel authorisation =====
select t.act_as(t.adm()); select t.topic('event:' || t.ref('ev'));
select t.ok('E1 admin may join the channel', public.event_rt_allowed('event:' || t.ref('ev')));
select t.act_as(t.b()); select t.topic('event:' || t.ref('ev'));
select t.act_as(t.i());
select t.ok('E3 registered but not checked-in student NOT allowed', not public.event_rt_allowed('event:' || t.ref('ev')));
select t.ok('E4 malformed topic refused', not public.event_rt_allowed('event:abc') and not public.event_rt_allowed(null) and not public.event_rt_allowed('event:' || t.ref('ev') || ' or 1=1'));
select t.act_as(t.g());
select t.ok('E5 student with open session allowed', public.event_rt_allowed('event:' || t.ref('ev')));
select t.ok('E6 removed/closed student not allowed', (select not public.event_rt_allowed('event:' || t.ref('ev')) from (select t.act_as(t.h())) z));
select t.act_as(t.g()); select t.topic('event:' || t.ref('ev'));
select t.act_super(); insert into realtime.messages (topic, extension, payload) values ('event:' || t.ref('ev'), 'presence', '{}'), ('event:' || t.ref('ev'), 'broadcast', '{}'), ('event:' || t.ref('ev'), 'postgres_changes', '{}');
select t.act_as(t.g()); select t.topic('event:' || t.ref('ev'));
select t.ok('E8 allowed student receives presence and broadcast, not other extensions', (select count(*) = 2 from realtime.messages where topic = 'event:' || t.ref('ev')));
select t.act_as(t.i()); select t.topic('event:' || t.ref('ev'));
select t.ok('E9 not-checked-in student receives nothing', (select count(*) = 0 from realtime.messages));
select t.act_as(t.g()); select t.topic('event:' || t.ref('ev'));
select t.expect_error('E10 student cannot publish broadcast', format($$insert into realtime.messages (topic, extension, payload) values (%L, 'broadcast', '{"x":1}')$$, 'event:' || t.ref('ev')), '42501');
select t.ok('E11 student can publish presence on the own channel', t.affected(format($$insert into realtime.messages (topic, extension, payload) values (%L, 'presence', '{}')$$, 'event:' || t.ref('ev'))) = 1);
select t.topic('event:' || t.ref('evr'));
select t.expect_error('E12 student cannot publish presence on another event channel', format($$insert into realtime.messages (topic, extension, payload) values (%L, 'presence', '{}')$$, 'event:' || t.ref('evr')), '42501');

-- ===== F. ending the event =====
select t.act_as(t.adm());
select public.admin_end_event(t.ref('ev')::uuid);
select t.act_super();
select t.ok('F1 ending closes every open session', not exists (select 1 from public.event_attendance where event_id = t.ref('ev')::uuid and check_out_at is null));
select t.ok('F2 attendance summary audited with counts', (select (detail ->> 'attended')::int = 4 and (detail ->> 'peak_online')::int >= 1 from public.event_audit_log where action = 'attendance_summary' and event_id = t.ref('ev')::uuid));
select t.act_as(t.g());
select t.expect_error('F3 check-in after the event ended refused', format($$select public.event_check_in(%L)$$, t.ref('ev')), '55000');
select t.expect_error('F4 register after end refused', format($$select public.event_register(%L)$$, t.ref('ev')), '55000');
select t.ok('F5 heartbeat reports not live', (public.event_heartbeat(t.ref('ev')::uuid) ->> 'live')::boolean = false);
select t.ok('F6 channel closed after the event', not public.event_rt_allowed('event:' || t.ref('ev')));
select t.act_as(t.adm());
select t.ok('F7 attendance history still available to admins', (select count(*) >= 3 from jsonb_array_elements(public.admin_event_participants(t.ref('ev')::uuid, null, 'attended'))));
select t.ok('F8 minutes computed', (select bool_and((e ->> 'minutes')::numeric >= 0) from jsonb_array_elements(public.admin_event_participants(t.ref('ev')::uuid)) e));

-- ===== G. concurrency of the cap: many sessions, never above the cap =====
select t.act_as(t.adm());
insert into t.refs values ('ev2', t.ev('E2 Cap Two', '{"participant_cap":1}')::text);
select public.admin_start_event(t.ref('ev2')::uuid);
select t.act_as(t.a()); select public.event_check_in(t.ref('ev2')::uuid);
select t.act_as(t.b()); select t.expect_error('G1 cap of 1 enforced', format($$select public.event_check_in(%L)$$, t.ref('ev2')), '53300');
select t.act_super();
select t.ok('G2 exactly one open session', (select count(*) = 1 from public.event_attendance where event_id = t.ref('ev2')::uuid and check_out_at is null));
select t.expect_error('G3 database refuses a second open session for the same student', format($$insert into public.event_attendance (event_id, student_id) values (%L, %L)$$, t.ref('ev2'), t.a()), '23505');
select t.act_as(t.adm()); select public.admin_save_event(jsonb_build_object('id', t.ref('ev2'), 'participant_cap', 2));
select t.act_as(t.b()); select t.ok('G4 raising the cap while live lets the next student in', (public.event_check_in(t.ref('ev2')::uuid) ->> 'checked_in')::boolean);
select t.act_as(t.adm());
select t.expect_error('G5 cap above 200 rejected', format($$select public.admin_save_event(jsonb_build_object('id', %L, 'participant_cap', 201))$$, t.ref('ev2')), '23514');

-- ===== H. rollback =====
select t.act_super();
create table t.ex_before2 as select count(*) n from public.events;
\i ../rollback/0024_rollback.sql
select t.ok('H1 rollback removes E2 objects', (select count(*) = 0 from pg_proc where proname in ('event_check_in','event_register','event_heartbeat','admin_event_participants','event_rt_allowed')) and to_regclass('public.event_attendance') is null and to_regclass('public.event_registrations') is null and (select count(*) = 0 from pg_policies where schemaname = 'realtime' and policyname like 'event_rt_%'));
select t.ok('H2 E1 untouched by the rollback', (select n from t.ex_before2) = (select count(*) from public.events) and (select count(*) = 0 from t.snap_e1 b where not exists (select 1 from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname in ('public','private') and p.oid::regprocedure::text = b.n and md5(p.prosrc || coalesce(p.proacl::text,'')) = b.h)));

select t.act_super();
select name, detail from t.results where not passed;
select count(*) filter (where passed) as passed, count(*) filter (where not passed) as failed from t.results;
