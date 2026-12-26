-- GENERATED from rls_tests_stage3.sql: the same tests run against the database AFTER migration 0022 (original scheduled release restored).
-- Tests that used the removed release overrides are replaced by checks that the overrides are gone.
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
-- harness only: the real database keeps release_at locked after publication; these tests fast-forward time by moving dates
alter table public.exams disable trigger exams_release_lock;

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

insert into t.refs values ('x1', t.mkexam('Released exam one', interval '-1 day')::text), ('x2', t.mkexam('Unreleased exam', interval '1 day')::text),
  ('x3', t.mkexam('Held exam', interval '-1 day', '{"hold":true}')::text), ('x4', t.mkexam('Minimum score exam', interval '-1 day')::text);
-- after 0022 there is no hold: the exam that used to be 'held' is simply one whose scheduled release time has not arrived yet
update public.exams set results_hold = false, release_at = now() + interval '2 days' where title = 'Held exam';
select t.mkres(t.ref('x1')::uuid, t.a(), 90); select t.mkres(t.ref('x1')::uuid, t.b(), 90); select t.mkres(t.ref('x1')::uuid, t.g(), 80);
select t.mkres(t.ref('x1')::uuid, t.c(), 40); select t.mkres(t.ref('x1')::uuid, t.f(), 95);
-- student i started but never finished: in-progress attempt, no result row; student h never took it
insert into public.exam_attempts (exam_id, student_id, attempt_no, window_used, deadline, status) values (t.ref('x1')::uuid, t.i(), 1, 'main', now() + interval '1 hour', 'in_progress');
select t.mkres(t.ref('x2')::uuid, t.a(), 90); select t.mkres(t.ref('x3')::uuid, t.a(), 90);
select t.mkres(t.ref('x4')::uuid, t.a(), 90); select t.mkres(t.ref('x4')::uuid, t.g(), 80);
-- a result row without a counting attempt (never completed)
select t.mkres(t.ref('x4')::uuid, t.h(), 99, false);

-- ===== CERTIFICATES =====
select t.act_as(t.adm());
select t.ok('certificates are OFF by default for every exam', (select count(*) = 0 from public.exams where certificate_enabled));
select t.expect_error('disabled exam: single issue refused', format($$select public.admin_issue_certificates(%L, t.a())$$, t.ref('x1')), '55000');
select t.ok('disabled exam: bulk issue creates nothing', (public.admin_issue_certificates(t.ref('x1')::uuid)->>'issued')::int = 0);
select t.expect_error('invalid minimum percentage rejected', format($$select public.admin_set_exam_certificate(%L, true, 101)$$, t.ref('x1')), '22023');
select t.expect_error('settings for an unknown exam rejected', $$select public.admin_set_exam_certificate(gen_random_uuid(), true, null)$$, 'P0002');
select public.admin_set_exam_certificate(t.ref('x1')::uuid, true, null);
select t.ok('admin enabled certificates for exam 1', (select certificate_enabled from public.exams where id = t.ref('x1')::uuid));

-- unreleased / held / not-completed / failed
select public.admin_set_exam_certificate(t.ref('x2')::uuid, true, null);
select public.admin_set_exam_certificate(t.ref('x3')::uuid, true, null);
select t.expect_error('unreleased exam cannot issue', format($$select public.admin_issue_certificates(%L, t.a())$$, t.ref('x2')), '55000');
select t.ok('unreleased: reason is results_not_released', (select t.chk(t.ref('x2')::uuid, t.a())) = 'results_not_released');
select t.ok('results of an exam whose release time has not arrived cannot issue (reason)', (select t.chk(t.ref('x3')::uuid, t.a())) = 'results_not_released');
select t.ok('bulk on unreleased exam issues nothing', (public.admin_issue_certificates(t.ref('x2')::uuid)->>'issued')::int = 0);
select t.ok('failed student: reason not_passed', (select t.chk(t.ref('x1')::uuid, t.c())) = 'not_passed');
select t.expect_error('failed student cannot get a pass certificate', format($$select public.admin_issue_certificates(%L, t.c())$$, t.ref('x1')), '55000');
select t.ok('student who never started: reason not_completed', (select t.chk(t.ref('x1')::uuid, t.h())) = 'not_completed');
select t.ok('student with only an in-progress attempt: not_completed', (select t.chk(t.ref('x1')::uuid, t.i())) = 'not_completed');
select t.ok('deactivated student: reason student_inactive', (select t.chk(t.ref('x1')::uuid, t.f())) = 'student_inactive');

-- bulk issue
select t.ok('bulk issue: 3 eligible students (A, B, G) get certificates', (public.admin_issue_certificates(t.ref('x1')::uuid)->>'issued')::int = 3);
select t.act_super();
select t.ok('exactly 3 certificates exist', (select count(*) = 3 from public.certificates));
select t.ok('failed / inactive / incomplete students got none', (select count(*) = 0 from public.certificates where student_id in (t.c(), t.f(), t.h(), t.i())));
select t.ok('certificates are linked to the right student and exam', (select count(*) = 3 and bool_and(exam_id = t.ref('x1')::uuid) from public.certificates));
select t.ok('certificate snapshot carries name, exam, programme, department, percentage', (select student_name = 'Student Alpha' and exam_title = 'Released exam one' and programme_name is not null and department_name is not null and percentage = 90 and status = 'valid' and version = 1 from public.certificates where student_id = t.a()));
select t.ok('certificate numbers look like NPA-YYYY-XXXXXXXXXX and are unique', (select count(distinct certificate_no) = 3 and bool_and(certificate_no ~ '^NPA-[0-9]{4}-[0-9A-F]{10}$') from public.certificates));
select t.ok('verification tokens are 64 hex chars and unique', (select count(distinct verification_token) = 3 and bool_and(verification_token ~ '^[0-9a-f]{64}$') from public.certificates));
select t.ok('tokens are not derived from the certificate number', (select count(*) = 0 from public.certificates where position(lower(replace(certificate_no, '-', '')) in verification_token) > 0));
select t.ok('issuance audited', (select count(*) = 3 from public.certificate_audit_logs where action = 'issued' and admin_id = t.adm()));
select t.act_as(t.adm());
select t.ok('duplicate prevention: second bulk run issues nothing', (public.admin_issue_certificates(t.ref('x1')::uuid)->>'issued')::int = 0);
select t.expect_error('duplicate prevention: single re-issue refused', format($$select public.admin_issue_certificates(%L, t.a())$$, t.ref('x1')), '23505');
select t.act_super();
select t.expect_error('database refuses a second VALID certificate for the same student+exam', format($$insert into public.certificates (certificate_no, verification_token, exam_id, student_id, student_name, exam_title, exam_date, score, total_marks, percentage)
  values ('NPA-2026-AAAAAAAAAA', repeat('a', 64), %L, t.a(), 'X', 'Y', now(), 1, 100, 1)$$, t.ref('x1')), '23505');
select t.expect_error('token format enforced', format($$insert into public.certificates (certificate_no, verification_token, exam_id, student_id, student_name, exam_title, exam_date, score, total_marks, percentage)
  values ('NPA-2026-BBBBBBBBBB', 'short', %L, t.c(), 'X', 'Y', now(), 1, 100, 1)$$, t.ref('x1')), '23514');

-- student access
select t.act_as(t.a());
select t.ok('student A sees exactly their own certificate', (select jsonb_array_length(public.my_certificates()) = 1 and public.my_certificates()->0->>'exam_title' = 'Released exam one'));
select t.ok('my_certificates exposes no token or other student data', (select not (public.my_certificates()::text like '%verification_token%') and not (public.my_certificates()::text like '%Bravo%')));
insert into t.refs select 'cert_a', (public.my_certificates()->0->>'id');
select t.ok('get_my_certificate returns the printable data + token for a valid one', (select (public.get_my_certificate(t.ref('cert_a')::uuid)->>'verification_token') ~ '^[0-9a-f]{64}$' and public.get_my_certificate(t.ref('cert_a')::uuid)->>'student_name' = 'Student Alpha'));
select t.ok('certificate data has no email / phone', (select not (public.get_my_certificate(t.ref('cert_a')::uuid)::text ~* '(@|0801111)')));
select t.ok('student cannot read the certificates table directly (RLS)', (select count(*) = 0 from public.certificates));
select t.ok('student cannot read audit or verification logs', (select count(*) = 0 from public.certificate_audit_logs) and (select count(*) = 0 from public.certificate_verification_log));
select t.act_as(t.b());
select t.expect_error('student B cannot open student A certificate by id (URL manipulation)', format($$select public.get_my_certificate(%L)$$, t.ref('cert_a')), 'P0002');
select t.ok('student B list contains only B', (select jsonb_array_length(public.my_certificates()) = 1 and not (public.my_certificates()::text like '%' || t.ref('cert_a') || '%')));
select t.expect_error('student cannot issue certificates', format($$select public.admin_issue_certificates(%L, t.b())$$, t.ref('x1')), '42501');
select t.expect_error('student cannot revoke', format($$select public.admin_revoke_certificate(%L, 'because I want to')$$, t.ref('cert_a')), '42501');
select t.expect_error('student cannot reissue', format($$select public.admin_reissue_certificate(%L, 'because I want to')$$, t.ref('cert_a')), '42501');
select t.expect_error('student cannot change certificate settings', format($$select public.admin_set_exam_certificate(%L, true, 1)$$, t.ref('x2')), '42501');
select t.expect_error('student cannot list admin certificates', $$select public.admin_certificates()$$, '42501');
select t.expect_error('student cannot read the audit history', $$select public.admin_certificate_audit()$$, '42501');
select t.expect_error('student cannot insert a certificate directly', format($$insert into public.certificates (certificate_no, verification_token, exam_id, student_id, student_name, exam_title, exam_date, score, total_marks, percentage)
  values ('NPA-2026-CCCCCCCCCC', repeat('c', 64), %L, t.b(), 'X', 'Y', now(), 1, 100, 1)$$, t.ref('x1')), '42501');
select t.expect_error('student cannot update a certificate directly', $$update public.certificates set status = 'valid'$$, '42501');
select t.expect_error('student cannot delete a certificate directly', $$delete from public.certificates$$, '42501');
select t.ok('student failed in exam 1 (C) has no certificates', (select jsonb_array_length(public.my_certificates()) = 1));
select t.act_as(t.c());
select t.ok('failed student C sees no certificates', jsonb_array_length(public.my_certificates()) = 0);
select t.act_as(t.f());
select t.expect_error('deactivated student cannot list certificates', $$select public.my_certificates()$$, '42501');

-- anon
select t.act_anon();
select t.expect_error('anon cannot read certificates', $$select count(*) from public.certificates$$, '42501');
select t.expect_error('anon cannot insert certificates', $$insert into public.certificates (certificate_no) values ('x')$$, '42501');
select t.expect_error('anon cannot update certificates', $$update public.certificates set status = 'valid'$$, '42501');
select t.expect_error('anon cannot delete certificates', $$delete from public.certificates$$, '42501');
select t.expect_error('anon cannot call my_certificates', $$select public.my_certificates()$$, '42501');
select t.expect_error('anon cannot call admin_issue_certificates', format($$select public.admin_issue_certificates(%L)$$, t.ref('x1')), '42501');
select t.expect_error('anon cannot read verification log', $$select count(*) from public.certificate_verification_log$$, '42501');
select t.expect_error('anon cannot read audit logs', $$select count(*) from public.certificate_audit_logs$$, '42501');
select t.expect_error('anon cannot call private helpers', $$select private.certificate_check(gen_random_uuid(), gen_random_uuid())$$);

-- public verification
select t.act_super();
insert into t.refs select 'tok_a', verification_token from public.certificates where student_id = t.a();
insert into t.refs select 'tok_b', verification_token from public.certificates where student_id = t.b();
select t.act_anon();
select t.ok('valid token: status VALID with name, number, exam, programme, issue date', (select v->>'status' = 'valid' and v->>'student_name' = 'Student Alpha' and v->>'exam_title' = 'Released exam one'
   and v->>'certificate_no' ~ '^NPA-' and (v->>'issued_at') is not null and (v ? 'programme_name') from (select public.verify_certificate(t.ref('tok_a')) v) q));
select t.ok('verification result contains no private data (email, phone, score, ids)', (select not (v::text ~* '(@|08011|percentage|score|student_id|a0000000|user)') from (select public.verify_certificate(t.ref('tok_a')) v) q));
select t.ok('verification returns only the expected keys', (select (select array_agg(k order by k) from jsonb_object_keys(v) k) = array['certificate_no','exam_title','issued_at','programme_name','status','student_name'] from (select public.verify_certificate(t.ref('tok_a')) v) q));
select t.ok('upper-case / padded token still works', (select public.verify_certificate('  ' || upper(t.ref('tok_a')) || ' ')->>'status' = 'valid'));
select t.ok('unknown 64-hex token: INVALID', public.verify_certificate(repeat('0', 64))->>'status' = 'invalid');
select t.ok('malformed tokens: INVALID (short, long, symbols, empty, null, SQL-ish)', (select bool_and(public.verify_certificate(x)->>'status' = 'invalid') from unnest(array['abc', repeat('a', 65), repeat('g', 64), '', ' ', E'x'' or ''1''=''1', 'NPA-2026-AAAAAAAAAA']) x) and public.verify_certificate(null)->>'status' = 'invalid');
select t.ok('certificate number alone cannot be used to look a certificate up (no enumeration)', (select public.verify_certificate(certificate_no)->>'status' = 'invalid' from (select 'NPA-' || to_char(now(),'YYYY') || '-0000000000' certificate_no) z));
select t.ok('invalid answers are identical (do not reveal whether a token ever existed)', public.verify_certificate(repeat('1', 64)) = public.verify_certificate('zzz'));
select t.expect_error('anon cannot modify certificate rows via verification', $$update public.certificates set status = 'revoked'$$, '42501');
select t.act_super();
select t.ok('verification of real tokens is logged (rate limited to one per minute)', (select count(*) = 1 from public.certificate_verification_log l join public.certificates c on c.id = l.certificate_id where c.student_id = t.a()));
select t.ok('invalid tokens are NOT stored (log cannot be flooded by strangers)', (select count(*) = 1 from public.certificate_verification_log));

-- revoke
select t.act_as(t.adm());
select t.expect_error('revoke needs a reason', format($$select public.admin_revoke_certificate(%L, 'no')$$, t.ref('cert_a')), '22023');
select t.expect_error('revoke unknown certificate', $$select public.admin_revoke_certificate(gen_random_uuid(), 'some reason')$$, 'P0002');
select public.admin_revoke_certificate(t.ref('cert_a')::uuid, 'Issued in error, exam malpractice review');
select t.ok('certificate is revoked with date, admin and reason recorded', (select status = 'revoked' and revoked_at is not null and revoked_by = t.adm() and revoke_reason like 'Issued in error%' from public.certificates where id = t.ref('cert_a')::uuid));
select t.expect_error('revoking twice refused', format($$select public.admin_revoke_certificate(%L, 'second time again')$$, t.ref('cert_a')), '55000');
select t.act_anon();
select t.ok('revoked token verifies as REVOKED', public.verify_certificate(t.ref('tok_a'))->>'status' = 'revoked');
select t.ok('REVOKED answer does not reveal the student name or exam', (select not (public.verify_certificate(t.ref('tok_a'))::text ~* '(Alpha|Released)')));
select t.ok('other (valid) certificate unaffected', public.verify_certificate(t.ref('tok_b'))->>'status' = 'valid');
select t.act_as(t.a());
select t.ok('student sees the certificate as revoked and without token', (select (public.my_certificates()->0->>'status') = 'revoked' and (public.get_my_certificate(t.ref('cert_a')::uuid)->>'verification_token') is null));
select t.act_as(t.adm());
select t.expect_error('revoked: single issue still refused (needs authorized reissue)', format($$select public.admin_issue_certificates(%L, t.a())$$, t.ref('x1')), '23505');
select t.ok('revoked: bulk issue does not recreate it', (public.admin_issue_certificates(t.ref('x1')::uuid)->>'issued')::int = 0);

-- reissue
select t.expect_error('reissue needs a reason', format($$select public.admin_reissue_certificate(%L, 'x')$$, t.ref('cert_a')), '22023');
insert into t.refs select 'cert_a2', (public.admin_reissue_certificate(t.ref('cert_a')::uuid, 'Review finished, result confirmed')->>'certificate_id');
select t.act_super();
select t.ok('reissue creates version 2 with a NEW number and token', (select n.version = 2 and n.status = 'valid' and n.certificate_no <> o.certificate_no and n.verification_token <> o.verification_token and n.reissued_from = o.id
   from public.certificates n, public.certificates o where n.id = t.ref('cert_a2')::uuid and o.id = t.ref('cert_a')::uuid));
select t.ok('old certificate stays revoked, only one valid for A', (select count(*) filter (where status = 'valid') = 1 and count(*) = 2 from public.certificates where student_id = t.a()));
select t.ok('reissue audited with reason', (select count(*) = 1 from public.certificate_audit_logs where action = 'reissued' and detail->>'reason' like 'Review finished%'));
select t.ok('revocation audited with reason', (select count(*) = 1 from public.certificate_audit_logs where action = 'revoked' and detail->>'reason' like 'Issued in error%'));
insert into t.refs select 'tok_a2', verification_token from public.certificates where id = t.ref('cert_a2')::uuid;
select t.act_anon();
select t.ok('old token still REVOKED, new token VALID', public.verify_certificate(t.ref('tok_a'))->>'status' = 'revoked' and public.verify_certificate(t.ref('tok_a2'))->>'status' = 'valid');
select t.act_as(t.adm());
-- reissue of a still-valid certificate revokes it automatically
insert into t.refs select 'cert_b2', (public.admin_reissue_certificate((select id from public.certificates where student_id = t.b() and status = 'valid'), 'Name spelling corrected')->>'certificate_id');
select t.ok('reissuing a valid certificate revokes the old one (still exactly one valid)', (select count(*) filter (where status = 'valid') = 1 and count(*) = 2 from public.certificates where student_id = t.b()));
select t.act_anon();
select t.ok('B old token now REVOKED', public.verify_certificate(t.ref('tok_b'))->>'status' = 'revoked');

-- result correction later makes the student ineligible: reissue refused, admin sees the flag
select t.act_as(t.adm());
select public.admin_correct_result(t.ref('x1')::uuid, t.b(), 30, 'Marking error found on review');
select t.ok('after correction B is no longer eligible', (select t.chk(t.ref('x1')::uuid, t.b())) = 'not_passed');
select t.expect_error('reissue refused when the corrected result no longer passes', format($$select public.admin_reissue_certificate(%L, 'try again anyway')$$, t.ref('cert_b2')), '55000');
select t.ok('admin list flags certificates that no longer match the result', (select (x->>'still_eligible')::boolean = false from jsonb_array_elements(public.admin_certificates(t.ref('x1')::uuid, 'valid')) x where x->>'student_name' = 'Student Bravo'));
select public.admin_correct_result(t.ref('x1')::uuid, t.b(), 90, 'Corrected back after re-check');

-- minimum score
select public.admin_set_exam_certificate(t.ref('x4')::uuid, true, 85);
select t.ok('result row without a counting attempt is not a completed exam', (select t.chk(t.ref('x4')::uuid, t.h())) = 'not_completed');
select t.expect_error('no completed attempt: cannot issue', format($$select public.admin_issue_certificates(%L, t.h())$$, t.ref('x4')), '55000');
select t.ok('minimum score: 90% eligible, 80% below minimum', (select t.chk(t.ref('x4')::uuid, t.a())) = 'ok' and (select t.chk(t.ref('x4')::uuid, t.g())) = 'below_minimum');
select t.expect_error('below the configured minimum cannot be issued', format($$select public.admin_issue_certificates(%L, t.g())$$, t.ref('x4')), '55000');
select public.admin_set_exam_certificate(t.ref('x1')::uuid, true, 10);
select t.ok('minimum below the pass mark never lets a failed student through', (select t.chk(t.ref('x1')::uuid, t.c())) = 'not_passed');
select public.admin_set_exam_certificate(t.ref('x1')::uuid, true, null);

-- admin lists
select t.ok('admin list shows issuer, status and filters by exam', (select count(*) = 5 from jsonb_array_elements(public.admin_certificates(t.ref('x1')::uuid)) x) and (select count(*) = 2 from jsonb_array_elements(public.admin_certificates(t.ref('x1')::uuid, 'revoked')) x));
select t.ok('admin search by name works', (select count(*) = 2 from jsonb_array_elements(public.admin_certificates(null, null, 'alpha')) x));
select t.ok('overview counts', (select (x->>'issued_valid')::int = 3 and (x->>'revoked')::int = 2 from jsonb_array_elements(public.admin_certificate_overview()) x where x->>'exam_id' = t.ref('x1')));
select t.ok('audit history lists issued, revoked and reissued', (select count(distinct x->>'action') = 4 from jsonb_array_elements(public.admin_certificate_audit()) x));
select t.ok('verification records list counts', (public.admin_verification_records()->'totals'->>'checks')::int >= 3);
select t.ok('admin can fetch one certificate for preview', public.admin_get_certificate(t.ref('cert_a2')::uuid)->>'status' = 'valid');

-- snapshot immutability
select t.act_super();
update public.profiles set full_name = 'Renamed Person' where id = t.g();
select t.ok('certificate keeps the name printed at issuance after profile edit', (select student_name = 'Student Gamma' from public.certificates where student_id = t.g()));
select t.ok('the Stage 2 result is untouched by certificates', (select percentage = 90 from public.exam_results where exam_id = t.ref('x1')::uuid and student_id = t.a()));

-- ===== HALL OF FAME =====
select t.act_anon();
select t.ok('Hall of Fame empty until an admin publishes one', jsonb_array_length(public.hall_of_fame()->'exams') = 0);
select t.act_as(t.adm());
select t.ok('Hall of Fame is off by default', (select count(*) = 0 from public.exams where hof_enabled or hof_published));
select t.expect_error('cannot publish a Hall of Fame that is not enabled', format($$select public.admin_set_exam_hof(%L, false, 10, 'anonymous', true)$$, t.ref('x1')), '55000');
select t.expect_error('top N must be 1-100', format($$select public.admin_set_exam_hof(%L, true, 0, 'anonymous', false)$$, t.ref('x1')), '22023');
select t.expect_error('top N over 100 rejected', format($$select public.admin_set_exam_hof(%L, true, 101, 'anonymous', false)$$, t.ref('x1')), '22023');
select t.expect_error('invalid name mode rejected', format($$select public.admin_set_exam_hof(%L, true, 10, 'everything', false)$$, t.ref('x1')), '22023');
select t.expect_error('unknown exam rejected', $$select public.admin_set_exam_hof(gen_random_uuid(), true, 10, 'anonymous', false)$$, 'P0002');
select public.admin_set_exam_hof(t.ref('x1')::uuid, true, 2, 'anonymous', false);
select t.act_anon();
select t.ok('enabled but not published: still hidden from the public', jsonb_array_length(public.hall_of_fame()->'exams') = 0);
select t.act_as(t.adm());
select t.ok('preview works before publication, ties share rank 1', (select count(*) = 2 and bool_and((x->>'rank')::int = 1) from jsonb_array_elements(public.admin_hall_of_fame_preview(t.ref('x1')::uuid)->'entries') x));
select t.ok('preview shows real names to the admin', (select count(*) = 2 and bool_and(x->>'full_name' like 'Student %') from jsonb_array_elements(public.admin_hall_of_fame_preview(t.ref('x1')::uuid)->'entries') x));
select public.admin_set_exam_hof(t.ref('x1')::uuid, true, 2, 'anonymous', true);
select t.act_anon();
select t.ok('published: public sees the exam', jsonb_array_length(public.hall_of_fame()->'exams') = 1);
select t.ok('top 2 with a tie at rank 1: Gamma (rank 3) is outside the top 2', (select jsonb_array_length(e->'entries') = 2 from jsonb_array_elements(public.hall_of_fame()->'exams') e));
select t.act_as(t.adm());
select public.admin_set_exam_hof(t.ref('x1')::uuid, true, 5, 'anonymous', true);
select t.act_anon();
select t.ok('top 5: ranks are 1,1,3 (tie handled fairly, next rank skips)', (select array_agg((x->>'rank')::int order by (x->>'rank')::int) = array[1,1,3] from jsonb_array_elements(public.hall_of_fame()->'exams'->0->'entries') x));
select t.ok('failed (C), deactivated (F), incomplete (I) and absent (H) are excluded', (select jsonb_array_length(public.hall_of_fame()->'exams'->0->'entries') = 3));
select t.ok('each student appears once (no duplicate attempts)', (select count(*) = count(distinct x->>'name') from jsonb_array_elements(public.hall_of_fame()->'exams'->0->'entries') x));
select t.ok('anonymous mode: no real names, anonymous identifiers only', (select bool_and(x->>'name' ~ '^Student [0-9A-F]{8}$') from jsonb_array_elements(public.hall_of_fame()->'exams'->0->'entries') x));
select t.ok('public output has no e-mail, phone, ids or real names (anonymous mode)', (select not (public.hall_of_fame()::text ~* '(@test|0801|0803|0809|a0000000|b0000000|91000000|Alpha|Bravo|Gamma|Renamed)')));
select t.ok('entries show programme, department, score, percentage, exam title and date', (select bool_and(x ? 'programme' and x ? 'department' and x ? 'score' and x ? 'percentage' and x ? 'total_marks') from jsonb_array_elements(public.hall_of_fame()->'exams'->0->'entries') x)
   and (public.hall_of_fame()->'exams'->0->>'title') = 'Released exam one' and (public.hall_of_fame()->'exams'->0->>'exam_date') is not null);
-- privacy modes
select t.act_as(t.adm());
select public.admin_set_exam_hof(t.ref('x1')::uuid, true, 5, 'full', true);
select t.act_anon();
select t.ok('full-name mode shows real full names', (select count(*) = 3 and bool_and(x->>'name' ~ '^(Student (Alpha|Bravo)|Renamed Person)') from jsonb_array_elements(public.hall_of_fame()->'exams'->0->'entries') x));
select t.act_as(t.adm());
select public.admin_set_exam_hof(t.ref('x1')::uuid, true, 5, 'display', true);
select t.act_anon();
select t.ok('display-name mode without an approved name falls back to the anonymous id', (select bool_and(x->>'name' ~ '^Student [0-9A-F]{8}$') from jsonb_array_elements(public.hall_of_fame()->'exams'->0->'entries') x));
select t.act_as(t.adm());
select t.expect_error('display name with an e-mail address rejected', format($$select public.admin_set_hof_profile(%L, 'me@mail.com', false)$$, t.a()), '22023');
select t.expect_error('display name with a phone number rejected', format($$select public.admin_set_hof_profile(%L, 'Call 0801234567', false)$$, t.a()), '22023');
select t.expect_error('display name too short rejected', format($$select public.admin_set_hof_profile(%L, 'A', false)$$, t.a()), '22023');
select t.expect_error('unknown student rejected', $$select public.admin_set_hof_profile(gen_random_uuid(), 'Valid Name', false)$$, 'P0002');
select public.admin_set_hof_profile(t.a(), 'Alpha A.', false);
select t.act_anon();
select t.ok('display-name mode shows the approved name for A, anonymous ids for the rest', (select count(*) filter (where x->>'name' = 'Alpha A.') = 1 and count(*) filter (where x->>'name' ~ '^Student [0-9A-F]{8}$') = 2 from jsonb_array_elements(public.hall_of_fame()->'exams'->0->'entries') x));
select t.act_as(t.adm());
select public.admin_set_hof_profile(t.b(), null, true);
select t.act_anon();
select t.ok('a hidden student is excluded from the public list', (select jsonb_array_length(public.hall_of_fame()->'exams'->0->'entries') = 2));
select t.act_as(t.adm());
select public.admin_set_hof_profile(t.b(), null, false);

-- release gate, hold, correction
select public.admin_set_exam_hof(t.ref('x2')::uuid, true, 10, 'anonymous', false);
select t.act_super();
update public.exams set hof_published = true where id = t.ref('x2')::uuid;   -- force-publish an UNRELEASED exam to prove the gate itself
update public.exams set hof_enabled = true, hof_published = true where id = t.ref('x3')::uuid;   -- held exam
select t.act_anon();
select t.ok('unreleased results never appear even if flagged published', (select count(*) = 0 from jsonb_array_elements(public.hall_of_fame()->'exams') e where e->>'title' in ('Unreleased exam', 'Held exam')));
select t.act_as(t.adm());
select public.admin_set_exam_hof(t.ref('x1')::uuid, true, 5, 'anonymous', true);
select public.admin_correct_result(t.ref('x1')::uuid, t.a(), 60, 'Re-marked after appeal');
select t.act_anon();
select t.ok('ranking respects the audited correction (A dropped to 60, so B leads, then G, then A)', (select array_agg((x->>'score')::numeric order by (x->>'rank')::int) = array[90,80,60]::numeric[] from jsonb_array_elements(public.hall_of_fame()->'exams'->0->'entries') x));
select t.act_as(t.adm());
select public.admin_correct_result(t.ref('x1')::uuid, t.a(), 90, 'Re-marked: original mark restored');
select t.ok('result corrections remain in the existing audit table', (select count(*) = 4 from public.result_corrections where exam_id = t.ref('x1')::uuid));
select t.act_super();
insert into t.refs select 'dept_p', department_id::text from public.profiles where id = t.a();
insert into t.refs select 'prog_p', programme_id::text from public.profiles where id = t.a();
insert into t.refs select 'lvl_p', level_id::text from public.profiles where id = t.a();
insert into t.refs select 'dept_o', id::text from public.departments where id <> (select department_id from public.profiles where id = t.a()) limit 1;
select t.act_anon();
-- filters
select t.ok('filter by exam', jsonb_array_length(public.hall_of_fame(null, null, null, t.ref('x1')::uuid)->'exams') = 1);
select t.ok('filter by an unknown exam gives nothing', jsonb_array_length(public.hall_of_fame(null, null, null, gen_random_uuid())->'exams') = 0);
select t.ok('filter by department', jsonb_array_length(public.hall_of_fame(t.ref('dept_p')::uuid, null, null, null)->'exams') = 1);
select t.ok('filter by another department gives nothing', jsonb_array_length(public.hall_of_fame(t.ref('dept_o')::uuid, null, null, null)->'exams') = 0);
select t.ok('filter by programme and level', jsonb_array_length(public.hall_of_fame(null, t.ref('prog_p')::uuid, t.ref('lvl_p')::uuid, null)->'exams') = 1);
select t.ok('filter lists are provided to the page', (select jsonb_array_length(f->'departments') >= 1 and jsonb_array_length(f->'programmes') >= 1 and jsonb_array_length(f->'levels') >= 1 and jsonb_array_length(f->'exams') = 1 from (select public.hall_of_fame()->'filters' f) q));
select t.act_super();
select t.ok('Hall of Fame never changes scores', (select score = 90 from public.exam_results where exam_id = t.ref('x1')::uuid and student_id = t.b()));

-- unpublish
select t.act_as(t.adm());
select public.admin_set_exam_hof(t.ref('x1')::uuid, true, 5, 'anonymous', false);
select t.act_anon();
select t.ok('unpublished exam disappears from the public page', jsonb_array_length(public.hall_of_fame()->'exams') = 0);

-- security of the Hall of Fame admin side
select t.act_as(t.a());
select t.expect_error('student cannot configure Hall of Fame', format($$select public.admin_set_exam_hof(%L, true, 10, 'full', true)$$, t.ref('x1')), '42501');
select t.expect_error('student cannot preview (real names)', format($$select public.admin_hall_of_fame_preview(%L)$$, t.ref('x1')), '42501');
select t.expect_error('student cannot set display names', format($$select public.admin_set_hof_profile(%L, 'Hacker Name', false)$$, t.a()), '42501');
select t.expect_error('student cannot write hall_of_fame_profiles directly', format($$insert into public.hall_of_fame_profiles (student_id, display_name) values (%L, 'Hacker Name')$$, t.a()), '42501');
select t.expect_error('student cannot update exams to publish HoF', format($$update public.exams set hof_published = true where id = %L$$, t.ref('x1')), '42501');
select t.expect_error('student cannot see HoF overview', $$select public.admin_hof_overview()$$, '42501');
select t.ok('students cannot read the display-name table', (select count(*) = 0 from public.hall_of_fame_profiles));
select t.act_anon();
select t.expect_error('anon cannot preview', format($$select public.admin_hall_of_fame_preview(%L)$$, t.ref('x1')), '42501');
select t.expect_error('anon cannot configure', format($$select public.admin_set_exam_hof(%L, true, 10, 'full', true)$$, t.ref('x1')), '42501');
select t.expect_error('anon cannot read exams', $$select count(*) from public.exams$$, '42501');
select t.expect_error('anon cannot call the ranking helper', format($$select * from private.hof_ranking(%L)$$, t.ref('x1')));
select t.act_as(t.adm());
select t.ok('admin overview lists exams with settings', (select count(*) >= 4 from jsonb_array_elements(public.admin_hof_overview())));
select t.ok('Hall of Fame settings audited', (select count(*) >= 5 from public.certificate_audit_logs where action = 'hof_settings'));

-- ===== grants: exactly two NEW public functions are callable without signing in =====
select t.act_super();
select t.ok('only verify_certificate and hall_of_fame are executable by anon among Stage 3 functions',
  (select array_agg(p.proname::text order by p.proname) = array['hall_of_fame','verify_certificate'] from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
      and (p.proname like 'admin\_%certificate%' or p.proname in ('verify_certificate','hall_of_fame','my_certificates','get_my_certificate','admin_set_exam_hof','admin_hall_of_fame_preview','admin_set_hof_profile','admin_hof_overview','admin_set_exam_certificate','admin_issue_certificates','admin_verification_records'))));
select t.ok('all Stage 3 tables have RLS enabled', (select bool_and(relrowsecurity) from pg_class where relname in ('certificates','certificate_audit_logs','certificate_verification_log','hall_of_fame_profiles') and relnamespace = 'public'::regnamespace));
select t.ok('no table of Stage 3 is writable by anon or authenticated', (select count(*) = 0 from information_schema.role_table_grants where table_name in ('certificates','certificate_audit_logs','certificate_verification_log','hall_of_fame_profiles')
   and grantee in ('anon','authenticated') and privilege_type in ('INSERT','UPDATE','DELETE','TRUNCATE')));
select t.ok('verify and hall_of_fame are SECURITY DEFINER with a fixed search_path', (select bool_and(prosecdef and 'search_path=""' = any(proconfig)) from pg_proc where proname in ('verify_certificate','hall_of_fame') and pronamespace = 'public'::regnamespace));
select t.ok('regression: Stage 2 functions still present and admin-only', (select count(*) = 0 from pg_proc p where p.proname in ('admin_correct_result','admin_save_exam') and has_function_privilege('anon', p.oid, 'execute')));

select t.act_super();
select name, detail from t.results where not passed;
select count(*) filter (where passed) as passed, count(*) filter (where not passed) as failed from t.results;
