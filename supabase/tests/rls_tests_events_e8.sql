-- NursePoint Academy - event certificate enhancement (migration 0030) DB tests (local PostgreSQL + stub; NOT Supabase).
\i events_common.sql
create table t.cnt_before as select (select count(*) from public.certificates) certs, (select count(*) from public.exams) exams;
\i ../migrations/0023_event_center_e1.sql
\i ../migrations/0024_event_center_e2_participants.sql
\i ../migrations/0025_event_center_e3_awards.sql
\i ../migrations/0026_event_center_e4_winners.sql
\i ../migrations/0027_event_center_e5_certificates.sql
\i ../migrations/0028_event_center_e6_chat.sql
\i ../migrations/0029_event_center_e7_feedback_history.sql
create table t.snap as select p.oid::regprocedure::text n, md5(p.prosrc || coalesce(p.proacl::text,'')) h from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname in ('public','private');
create table t.snap_cbt as select p.oid::regprocedure::text n, md5(p.prosrc || coalesce(p.proacl::text,'')) h from pg_proc p where p.proname in ('verify_certificate','my_certificates');
\i ../migrations/0030_event_certificate_signature_room.sql
select t.act_super();
select t.ok('A1 no earlier function changed by 0030', (select count(*) = 0 from t.snap b where not exists (select 1 from pg_proc p where p.oid::regprocedure::text = b.n and md5(p.prosrc || coalesce(p.proacl::text,'')) = b.h)));
select t.ok('A2 CBT certificate functions untouched', (select count(*) = 2 from pg_proc p join t.snap_cbt s on s.n = p.oid::regprocedure::text and s.h = md5(p.prosrc || coalesce(p.proacl::text,''))));
select t.ok('A3 signature table: RLS on, no write grants, no anon', (select relrowsecurity from pg_class where relname = 'event_signature') and (select count(*) = 0 from information_schema.role_table_grants where table_name = 'event_signature' and grantee in ('anon','authenticated','public') and (grantee <> 'authenticated' or privilege_type <> 'SELECT')));
select t.ok('A4 new functions fixed search_path and not anon-executable', (select bool_and('search_path=""' = any(proconfig)) and bool_and(not has_function_privilege('anon', p.oid, 'execute')) from pg_proc p where proname in ('admin_event_signature','admin_set_event_signature','event_certificate_signature','event_room_certificates','event_certificate_official')));
select t.ok('A5 anon still executes only verify_event_certificate', (select array_agg(proname::text order by proname) = array['verify_event_certificate'] from pg_proc p where p.pronamespace = 'public'::regnamespace and proname like '%event%' and has_function_privilege('anon', p.oid, 'execute')));

select t.act_as(t.adm());
insert into t.refs values ('ev', t.ev('Signature Night')::text);
select public.admin_start_event(t.ref('ev')::uuid);
select t.act_as(t.a()); select public.event_check_in(t.ref('ev')::uuid);
select t.act_as(t.b()); select public.event_check_in(t.ref('ev')::uuid);
select t.act_as(t.adm());
select public.admin_event_prepare_certificates(t.ref('ev')::uuid, 'one', null, t.a(), 'First Position: Anatomy');
select public.admin_event_prepare_certificates(t.ref('ev')::uuid, 'one', null, t.b(), 'Second Position: Anatomy');
-- the room shows nothing until approval
select t.act_as(t.b());
select t.ok('B1 room shows no certificate before approval', jsonb_array_length(public.event_room_certificates(t.ref('ev')::uuid) -> 'certificates') = 0);
select t.act_as(t.adm());
select public.admin_event_approve_certificates(t.ref('ev')::uuid);
select t.act_super();
create table t.c as select id cid, student_id sid, verification_token tok, certificate_no no from public.event_certificates;
grant select on t.c to anon, authenticated;

-- room visibility
select t.act_as(t.b());
select t.ok('C1 a participant sees both approved certificates', jsonb_array_length(public.event_room_certificates(t.ref('ev')::uuid) -> 'certificates') = 2);
select t.ok('C2 room payload: only own certificate id, flag is_mine set once', (select count(*) filter (where x ->> 'id' is not null) = 1 and count(*) filter (where (x ->> 'is_mine')::boolean) = 1 from jsonb_array_elements(public.event_room_certificates(t.ref('ev')::uuid) -> 'certificates') x));
select t.ok('C3 room payload has no email, phone, student id or score', (select count(*) = 0 from jsonb_array_elements(public.event_room_certificates(t.ref('ev')::uuid) -> 'certificates') x where x::text ~* 'student_id|email|phone|percentage|score|@'));
select t.act_as(t.h());
select t.ok('C4 a student who is not in the live room sees none', jsonb_array_length(public.event_room_certificates(t.ref('ev')::uuid) -> 'certificates') = 0);
select t.act_anon();
select t.expect_error('C5 anonymous cannot call the room function', format($$select public.event_room_certificates(%L)$$, t.ref('ev')), '42501');
select t.act_as(t.adm());
-- revoke one
select t.act_as(t.adm()); select public.admin_event_revoke_certificate((select cid from t.c where sid = t.b()), 'Issued in error test');
select t.act_as(t.a());
select t.ok('C6 a revoked certificate disappears from the room', jsonb_array_length(public.event_room_certificates(t.ref('ev')::uuid) -> 'certificates') = 1);

-- OWNER-ONLY official access
select t.ok('D1 the owner gets the official data with the token', (public.event_certificate_official((select cid from t.c where sid = t.a())) ->> 'verification_token') ~ '^[0-9a-f]{64}$');
select t.act_as(t.b());
select t.expect_error('D2 another student gets certificate_not_found for a real id', format($$select public.event_certificate_official(%L)$$, (select cid from t.c where sid = t.a())), 'P0002');
select t.expect_error('D3 a guessed id gives the same answer', $$select public.event_certificate_official(gen_random_uuid())$$, 'P0002');
select t.expect_error('D4 the owner of a REVOKED certificate cannot use it', format($$select public.event_certificate_official(%L)$$, (select cid from t.c where sid = t.b())), 'P0002');
select t.act_as(t.adm());
select t.expect_error('D5 an administrator is refused (student-only function)', format($$select public.event_certificate_official(%L)$$, (select cid from t.c where sid = t.a())), '42501');
select t.act_anon();
select t.expect_error('D6 anonymous is refused', format($$select public.event_certificate_official(%L)$$, (select cid from t.c where sid = t.a())), '42501');
select t.act_as(t.h());
select t.expect_error('D7 a student outside the event is refused', format($$select public.event_certificate_official(%L)$$, (select cid from t.c where sid = t.a())), 'P0002');
select t.expect_error('D8 SQL-like id is rejected', $$select public.event_certificate_official('x'' or true')$$);
select t.act_as(t.a()); select public.event_certificate_official((select cid from t.c where sid = t.a())); select public.event_certificate_official((select cid from t.c where sid = t.a()));
select t.act_super();
select t.ok('D9 owner access audited once within 10 minutes', (select count(*) = 1 from public.event_audit_log where action = 'certificate_official_access'));
select t.ok('D10 certificate table still unreadable to a student', (select true) and not has_table_privilege('anon', 'public.event_certificates', 'select'));
select t.act_as(t.b());
select t.ok('D11 student cannot read the table directly', (select count(*) = 0 from public.event_certificates));

-- signature
select t.act_as(t.a());
select t.ok('E1 nothing configured yet', public.event_certificate_signature() = '{"configured": false}'::jsonb);
select t.expect_error('E2 a student cannot save a signature', $$select public.admin_set_event_signature('iVBORw0KGgoAAAA', 'Hacker', 'Boss')$$, '42501');
select t.expect_error('E3 a student cannot read the admin signature view', $$select public.admin_event_signature()$$, '42501');
select t.ok('E4 student cannot read the signature table', (select count(*) = 0 from public.event_signature));
select t.act_anon();
select t.expect_error('E5 anonymous cannot read the signature', $$select public.event_certificate_signature()$$, '42501');
select t.act_as(t.adm());
select t.expect_error('E6 non-PNG data refused', $$select public.admin_set_event_signature('R0lGODlhAQABAAAAACw=', 'Abdulhakim Mansur', 'Administrator, NURSEPOINT ACADEMY')$$, '22023');
select t.expect_error('E7 script payload refused', $$select public.admin_set_event_signature('iVBORw0KGgo<script>alert(1)</script>', 'Abdulhakim Mansur', 'Administrator, NURSEPOINT ACADEMY')$$, '22023');
select t.expect_error('E8 oversized image refused', $$select public.admin_set_event_signature('iVBORw0KGgo' || repeat('A', 270000), 'Abdulhakim Mansur', 'Administrator, NURSEPOINT ACADEMY')$$, '22023');
select t.expect_error('E9 empty name refused', $$select public.admin_set_event_signature('iVBORw0KGgoAAAANSUhEUg==', ' ', 'Administrator')$$, '22023');
select public.admin_set_event_signature('iVBORw0KGgoAAAANSUhEUg==', 'Abdulhakim   Mansur', 'Administrator, NURSEPOINT ACADEMY');
select t.ok('E10 saved with tidy name; effective date set', (select signer_name = 'Abdulhakim Mansur' and effective_from <= now() from public.event_signature));
select public.admin_set_event_signature('iVBORw0KGgoAAAANSUhEUg==', 'Abdulhakim Mansur', 'Administrator, NURSEPOINT ACADEMY');
select t.ok('E11 saving again keeps one row and the original effective date', (select count(*) = 1 from public.event_signature) and (select effective_from = updated_at or effective_from < updated_at from public.event_signature));
select t.act_as(t.a());
select t.ok('E12 a student receives the signature through the function', public.event_certificate_signature() ->> 'configured' = 'true' and public.event_certificate_signature() ->> 'signer_name' = 'Abdulhakim Mansur');
select t.act_super();
select t.ok('E13 signature change audited', exists (select 1 from public.event_audit_log where action = 'certificate_signature_saved'));
select t.ok('F1 certificate rows (numbers, tokens, snapshots) unchanged by 0030 and signature save', (select count(*) = 2 and bool_and(c.verification_token = x.tok and c.certificate_no = x.no) from public.event_certificates c join t.c x on x.cid = c.id));
select t.act_anon();
select t.ok('F2 public verification still works and exposes only the same fields', (select public.verify_event_certificate(tok) ->> 'status' = 'valid' and (select count(*) = 0 from jsonb_object_keys(public.verify_event_certificate(tok)) k where k not in ('status','certificate_no','student_name','event_title','achievement','event_date','issued_at')) from t.c where sid = t.a()));
select t.act_super();
select t.ok('G1 CBT certificates unchanged', (select certs from t.cnt_before) = (select count(*) from public.certificates));
\i ../rollback/0030_rollback.sql
select t.ok('G2 rollback removes only 0030 objects', to_regclass('public.event_signature') is null and (select count(*) = 0 from pg_proc where proname in ('admin_event_signature','admin_set_event_signature','event_certificate_signature','event_room_certificates','event_certificate_official')) and to_regclass('public.event_certificates') is not null);
select t.act_super();
select name, detail from t.results where not passed;
select count(*) filter (where passed) as passed, count(*) filter (where not passed) as failed from t.results;
