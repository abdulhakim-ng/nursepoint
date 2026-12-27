-- NursePoint Academy - Event Center E5 (event certificates) DB tests (local PostgreSQL + stub; NOT Supabase).
\i events_common.sql
create table t.cnt_before as select (select count(*) from public.certificates) certs, (select count(*) from public.exams) exams;
\i ../migrations/0023_event_center_e1.sql
\i ../migrations/0024_event_center_e2_participants.sql
\i ../migrations/0025_event_center_e3_awards.sql
\i ../migrations/0026_event_center_e4_winners.sql
create table t.snap_e4 as select 'fn' k, p.oid::regprocedure::text n, md5(p.prosrc || coalesce(p.proacl::text,'')) h from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname in ('public','private');
create table t.snap_cbt as select 'fn' k, p.oid::regprocedure::text n, md5(p.prosrc || coalesce(p.proacl::text,'')) h from pg_proc p where p.proname in ('verify_certificate','my_certificates','admin_issue_certificates','get_my_certificate','admin_revoke_certificate');
create table t.snap_cbt_cols as select column_name, data_type from information_schema.columns where table_name = 'certificates';
\i ../migrations/0027_event_center_e5_certificates.sql

select t.act_super();
select t.ok('A1 earlier functions unchanged', (select count(*) = 0 from t.snap_e4 b where not exists (select 1 from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname in ('public','private') and p.oid::regprocedure::text = b.n and md5(p.prosrc || coalesce(p.proacl::text,'')) = b.h)));
select t.ok('A2 CBT certificate functions and table untouched', (select count(*) = 5 from pg_proc p join t.snap_cbt s on s.n = p.oid::regprocedure::text and s.h = md5(p.prosrc || coalesce(p.proacl::text,''))) and (select count(*) = (select count(*) from t.snap_cbt_cols) from information_schema.columns where table_name = 'certificates'));
select t.ok('A3 RLS on, no write grants', (select relrowsecurity from pg_class where relname = 'event_certificates') and (select count(*) = 0 from information_schema.role_table_grants where table_name = 'event_certificates' and grantee in ('anon','authenticated','PUBLIC') and privilege_type <> 'SELECT'));
select t.ok('A4 anon may execute only the public verification function', (select array_agg(proname::text order by proname) = array['verify_event_certificate'] from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname like '%event\_certificate%' or p.proname like 'admin\_event\_%certificate%') and has_function_privilege('anon', p.oid, 'execute')));
select t.ok('A5 search_path fixed', (select bool_and('search_path=""' = any(proconfig)) from pg_proc where proname in ('verify_event_certificate','my_event_certificates','admin_event_approve_certificates','event_make_certificate')));

select t.act_as(t.adm());
insert into t.refs values ('ev', t.ev('Certificate Night')::text);
select public.admin_start_event(t.ref('ev')::uuid);
select t.act_as(t.a()); select public.event_check_in(t.ref('ev')::uuid);
select t.act_as(t.b()); select public.event_check_in(t.ref('ev')::uuid);
select t.act_as(t.adm());
insert into t.refs select 'run', public.admin_event_collect_winners(t.ref('ev')::uuid, 'e0000000-0000-0000-0000-0000000000e1', 'top_n', 3)::text;
select public.admin_event_decide_candidate(c.id, 'confirmed') from public.event_winner_candidates c where c.run_id = t.ref('run')::uuid;
select t.expect_error('B1 winners source needs a confirmed run', format($$select public.admin_event_prepare_certificates(%L, 'winners', %L)$$, t.ref('ev'), t.ref('run')), '55000');
select public.admin_event_confirm_run(t.ref('run')::uuid);
select t.ok('B2 drafts created for confirmed winners (3)', (public.admin_event_prepare_certificates(t.ref('ev')::uuid, 'winners', t.ref('run')::uuid) ->> 'created')::int = 3);
select t.ok('B3 repeat creates no duplicates', (public.admin_event_prepare_certificates(t.ref('ev')::uuid, 'winners', t.ref('run')::uuid) ->> 'created')::int = 0);
select t.act_super();
select t.ok('B4 drafts have NPE numbers, 64-hex tokens, snapshots and ordinal achievements', (select count(*) = 3 and bool_and(certificate_no ~ '^NPE-[0-9]{4}-[0-9A-F]{10}$' and verification_token ~ '^[0-9a-f]{64}$' and status = 'draft' and event_title = 'Certificate Night') and bool_or(achievement = '3rd Position: Nursing Exam One') and bool_or(achievement = '1st Position: Nursing Exam One') from public.event_certificates));
select t.ok('B5 tokens and numbers unique', (select count(distinct verification_token) = 3 and count(distinct certificate_no) = 3 from public.event_certificates));
select t.act_as(t.a());
select t.ok('B6 a student sees no draft certificate', public.my_event_certificates() = '[]'::jsonb);
select t.act_anon();
select t.act_super();
create table t.tok as select verification_token tok, student_id sid, id cid, student_name from public.event_certificates;
grant select on t.tok to anon, authenticated;
select t.act_anon();
select t.ok('B9 draft token is invalid for the public', (select bool_and(public.verify_event_certificate(tok) ->> 'status' = 'invalid') from t.tok));
select t.act_as(t.a());
select t.expect_error('C1 student cannot prepare certificates', format($$select public.admin_event_prepare_certificates(%L, 'attendees')$$, t.ref('ev')), '42501');
select t.expect_error('C2 student cannot approve', format($$select public.admin_event_approve_certificates(%L)$$, t.ref('ev')), '42501');
select t.expect_error('C3 student cannot correct names', format($$select public.admin_event_correct_certificate_name(%L, 'Hacker')$$, (select cid from t.tok limit 1)), '42501');
select t.ok('C4 student cannot read the table', (select count(*) = 0 from public.event_certificates));
-- name correction
select t.act_as(t.adm());
select t.expect_error('C5 invalid names refused (e-mail, digits)', format($$select public.admin_event_correct_certificate_name(%L, 'x@y.com')$$, (select cid from t.tok where sid = t.a())), '22023');
select public.admin_event_correct_certificate_name((select cid from t.tok where sid = t.a()), '  Amina   Yusuf Alpha ');
select t.act_super();
select t.ok('C6 correction stored, original kept, audited', (select student_name = 'Amina Yusuf Alpha' and original_name = 'Student Alpha' from public.event_certificates where student_id = t.a()) and exists (select 1 from public.event_audit_log where action = 'certificate_name_corrected'));
-- approval
select t.act_as(t.adm());
select t.ok('D1 approve all drafts', (public.admin_event_approve_certificates(t.ref('ev')::uuid) ->> 'approved')::int = 3);
select t.ok('D2 approving again changes nothing', (public.admin_event_approve_certificates(t.ref('ev')::uuid) ->> 'approved')::int = 0);
select t.expect_error('D3 an approved certificate name cannot be changed', format($$select public.admin_event_correct_certificate_name(%L, 'Another Name')$$, (select cid from t.tok where sid = t.a())), '55000');
select t.act_as(t.a());
select t.ok('D4 the student sees ONLY their own certificate with the corrected name', (select count(*) = 1 and bool_and(x ->> 'student_name' = 'Amina Yusuf Alpha' and x ->> 'verification_token' ~ '^[0-9a-f]{64}$') from jsonb_array_elements(public.my_event_certificates()) x));
select t.ok('D5 no email, phone or student id in the student view', (select count(*) = 0 from jsonb_array_elements(public.my_event_certificates()) x where x::text ~* '@test|student_id|student_email'));
select t.act_as(t.h());
select t.ok('D6 a student without a certificate sees none', public.my_event_certificates() = '[]'::jsonb);
select t.act_anon();
select t.ok('D7 public verification: valid, with limited fields only', (select public.verify_event_certificate(tok) ->> 'status' = 'valid' and (select count(*) = 0 from jsonb_object_keys(public.verify_event_certificate(tok)) k where k not in ('status','certificate_no','student_name','event_title','achievement','event_date','issued_at')) from t.tok where sid = t.a()));
select t.ok('D8 malformed, unknown and SQL-like tokens all give the same invalid answer', (select public.verify_event_certificate('abc') = public.verify_event_certificate(repeat('0', 64)) and public.verify_event_certificate(null) = public.verify_event_certificate($$' or 1=1 --$$)));
select t.act_super();
select t.ok('D9 CBT verification does not accept an event token', (select count(*) = 0 from t.tok, lateral (select public.verify_certificate(tok) ->> 'status' s) z where s = 'valid'));
select t.ok('D10 award display record added once per certificate', (select count(*) = 3 from public.event_awards where kind = 'certificate' and status = 'published' and event_id = t.ref('ev')::uuid));
select t.ok('D11 audit entries', exists (select 1 from public.event_audit_log where action = 'certificates_approved') and exists (select 1 from public.event_audit_log where action = 'certificates_prepared'));
-- revoke
select t.act_as(t.adm());
select t.expect_error('E1 revoke needs a reason', format($$select public.admin_event_revoke_certificate(%L, 'x')$$, (select cid from t.tok where sid = t.a())), '22023');
select public.admin_event_revoke_certificate((select cid from t.tok where sid = t.a()), 'Issued in error');
select t.act_anon();
select t.ok('E2 revoked certificate reports revoked (no name)', (select public.verify_event_certificate(tok) ->> 'status' = 'revoked' and public.verify_event_certificate(tok) ->> 'student_name' is null from t.tok where sid = t.a()));
select t.act_as(t.a());
select t.ok('E3 the student no longer sees the revoked certificate', public.my_event_certificates() = '[]'::jsonb);
select t.act_super();
select t.ok('E4 its display award is revoked too', (select status = 'revoked' from public.event_awards where kind = 'certificate' and student_id = t.a()));
-- attendees and manual
select t.act_as(t.adm());
select t.ok('F1 participation drafts for attendees (a and b attended; a already has a different achievement)', (public.admin_event_prepare_certificates(t.ref('ev')::uuid, 'attendees') ->> 'created')::int = 2);
select t.expect_error('F2 manual certificate needs an achievement', format($$select public.admin_event_prepare_certificates(%L, 'one', null, %L, 'ab')$$, t.ref('ev'), t.g()), '22023');
select t.ok('F3 manual certificate', (public.admin_event_prepare_certificates(t.ref('ev')::uuid, 'one', null, t.g(), 'Outstanding Contribution') ->> 'created')::int = 1);
select t.ok('F4 admin list', (select count(*) = 6 from jsonb_array_elements(public.admin_event_certificates(t.ref('ev')::uuid))));
select public.admin_event_delete_certificate_draft((select id from public.event_certificates where achievement = 'Outstanding Contribution'));
select t.ok('F5 draft deleted', (select count(*) = 5 from jsonb_array_elements(public.admin_event_certificates(t.ref('ev')::uuid))));
select t.expect_error('F6 approved certificate cannot be deleted', format($$select public.admin_event_delete_certificate_draft(%L)$$, (select id from public.event_certificates where status = 'approved' limit 1)), '55000');
select public.admin_end_event(t.ref('ev')::uuid);
select t.ok('F7 certificates can still be approved after the event ended', (public.admin_event_approve_certificates(t.ref('ev')::uuid) ->> 'approved')::int = 2);
insert into t.refs values ('ev_s', t.ev('Future Event')::text);
select t.expect_error('F8 no certificates for a scheduled event', format($$select public.admin_event_prepare_certificates(%L, 'attendees')$$, t.ref('ev_s')), '55000');
select t.act_super();
select t.ok('G1 CBT certificates unchanged', (select certs from t.cnt_before) = (select count(*) from public.certificates));
create table t.cnt_mid as select count(*) n from public.events;
\i ../rollback/0027_rollback.sql
select t.ok('G2 rollback removes E5 objects only', to_regclass('public.event_certificates') is null and (select count(*) = 0 from pg_proc where proname like '%event\_certificate%') and (select n from t.cnt_mid) = (select count(*) from public.events)
  and (select count(*) = 5 from pg_proc p join t.snap_cbt s on s.n = p.oid::regprocedure::text and s.h = md5(p.prosrc || coalesce(p.proacl::text,''))));
select t.act_super();
select name, detail from t.results where not passed;
select count(*) filter (where passed) as passed, count(*) filter (where not passed) as failed from t.results;
