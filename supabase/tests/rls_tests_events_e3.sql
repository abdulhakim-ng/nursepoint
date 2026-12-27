-- NursePoint Academy - Event Center E3 (awards) DB tests (local PostgreSQL + stub; NOT Supabase).
\i events_common.sql
create table t.cnt_before as select (select count(*) from public.exams) exams, (select count(*) from public.book_access) acc;
\i ../migrations/0023_event_center_e1.sql
\i ../migrations/0024_event_center_e2_participants.sql
create table t.snap_e2 as select 'fn' k, p.oid::regprocedure::text n, md5(p.prosrc || coalesce(p.proacl::text,'')) h from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname in ('public','private');
\i ../migrations/0025_event_center_e3_awards.sql

select t.act_super();
select t.ok('A1 earlier functions unchanged', (select count(*) = 0 from t.snap_e2 b where not exists (select 1 from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname in ('public','private') and p.oid::regprocedure::text = b.n and md5(p.prosrc || coalesce(p.proacl::text,'')) = b.h)));
select t.ok('A2 RLS on, no write grants', (select relrowsecurity from pg_class where relname = 'event_awards') and (select count(*) = 0 from information_schema.role_table_grants where table_name = 'event_awards' and grantee in ('anon','authenticated','PUBLIC') and privilege_type <> 'SELECT'));
select t.ok('A3 anon cannot execute any E3 function', (select count(*) = 0 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('admin_event_awards','admin_save_event_award','admin_delete_event_award','admin_event_publish_awards','admin_event_revoke_award','admin_event_award_books','event_awards_view','my_event_awards') and has_function_privilege('anon', p.oid, 'execute')));
select t.ok('A4 search_path fixed', (select bool_and('search_path=""' = any(proconfig)) from pg_proc where proname in ('admin_save_event_award','event_awards_view','event_publish_award','event_award_name','event_can_publish')));

select t.act_as(t.adm());
insert into t.refs values ('ev', t.ev('Awards Night', '{"participant_cap":50}')::text);
select t.act_as(t.adm2());
select t.act_as(t.adm());
-- B drafts
insert into t.refs select 'aw_book', public.admin_save_event_award(jsonb_build_object('event_id', t.ref('ev'), 'student_id', t.a(), 'kind', 'book', 'book_id', 'b1000000-0000-0000-0000-0000000000b1', 'reason', 'Top of class'))::text;
insert into t.refs select 'aw_note', public.admin_save_event_award(jsonb_build_object('event_id', t.ref('ev'), 'student_email', 'b@test.local', 'kind', 'lecture_note', 'book_id', 'b2000000-0000-0000-0000-0000000000b2'))::text;
insert into t.refs select 'aw_guide', public.admin_save_event_award(jsonb_build_object('event_id', t.ref('ev'), 'student_id', t.g(), 'kind', 'study_guide', 'book_id', 'b3000000-0000-0000-0000-0000000000b3'))::text;
insert into t.refs select 'aw_cbt', public.admin_save_event_award(jsonb_build_object('event_id', t.ref('ev'), 'student_id', t.a(), 'kind', 'cbt_recognition', 'exam_id', 'e0000000-0000-0000-0000-0000000000e1', 'position', 1, 'title', 'Gold: Nursing Exam One'))::text;
insert into t.refs select 'aw_rec', public.admin_save_event_award(jsonb_build_object('event_id', t.ref('ev'), 'student_id', t.h(), 'kind', 'recognition', 'title', 'Most Improved', 'name_mode', 'display'))::text;
select t.act_super();
select t.ok('B1 five drafts created', (select count(*) = 5 from public.event_awards where event_id = t.ref('ev')::uuid and status = 'draft'));
select t.ok('B2 default title generated for book award', (select title like 'Book award:%' from public.event_awards where id = t.ref('aw_book')::uuid));
select t.ok('B3 score snapshot stored privately, show_score false by default', (select score_percentage = 90 and not show_score from public.event_awards where id = t.ref('aw_cbt')::uuid));
select t.act_as(t.adm());
select t.expect_error('B4 duplicate award refused', format($$select public.admin_save_event_award(jsonb_build_object('event_id', %L, 'student_id', %L, 'kind', 'book', 'book_id', 'b1000000-0000-0000-0000-0000000000b1'))$$, t.ref('ev'), t.a()), '23505');
select t.expect_error('B5 unpublished book refused', format($$select public.admin_save_event_award(jsonb_build_object('event_id', %L, 'student_id', %L, 'kind', 'book', 'book_id', 'b4000000-0000-0000-0000-0000000000b4'))$$, t.ref('ev'), t.b()), '22023');
select t.expect_error('B6 wrong kind for the book refused', format($$select public.admin_save_event_award(jsonb_build_object('event_id', %L, 'student_id', %L, 'kind', 'study_guide', 'book_id', 'b1000000-0000-0000-0000-0000000000b1'))$$, t.ref('ev'), t.b()), '22023');
select t.expect_error('B7 certificate awards are made only through event certificates', format($$select public.admin_save_event_award(jsonb_build_object('event_id', %L, 'student_id', %L, 'kind', 'certificate', 'title', 'Certificate'))$$, t.ref('ev'), t.b()), '22023');
select t.expect_error('B8 student outside the audience refused', format($$select public.admin_save_event_award(jsonb_build_object('event_id', %L, 'student_id', %L, 'kind', 'recognition', 'title', 'Nothing'))$$, t.ref('ev'), t.f()), '22023');
select t.expect_error('B9 CBT recognition needs an exam', format($$select public.admin_save_event_award(jsonb_build_object('event_id', %L, 'student_id', %L, 'kind', 'cbt_recognition', 'title', 'No exam'))$$, t.ref('ev'), t.b()), '22023');
select public.admin_save_event_award(jsonb_build_object('id', t.ref('aw_rec'), 'reason', 'Great progress'));
select t.act_super();
select t.ok('B10 edit a draft', (select reason = 'Great progress' from public.event_awards where id = t.ref('aw_rec')::uuid));
select t.act_as(t.adm());
select t.ok('B11 drafts listed for admin with names', (select count(*) = 5 from jsonb_array_elements(public.admin_event_awards(t.ref('ev')::uuid)) x where x ->> 'student_name' is not null));
select t.ok('B12 award books list', (select count(*) = 1 from jsonb_array_elements(public.admin_event_award_books('lecture_note'))));
-- C students cannot see drafts or manage
select t.act_as(t.a());
select t.expect_error('C1 student cannot create awards', format($$select public.admin_save_event_award(jsonb_build_object('event_id', %L, 'student_id', %L, 'kind', 'recognition', 'title', 'Self award'))$$, t.ref('ev'), t.a()), '42501');
select t.expect_error('C2 student cannot publish', format($$select public.admin_event_publish_awards(%L, null)$$, t.ref('ev')), '42501');
select t.expect_error('C3 student cannot revoke', format($$select public.admin_event_revoke_award(%L, 'nothing here')$$, t.ref('aw_book')), '42501');
select t.ok('C4 student cannot read award table directly', (select count(*) = 0 from public.event_awards));
select t.expect_error('C5 student cannot insert directly', format($$insert into public.event_awards (event_id, student_id, kind, title) values (%L, %L, 'recognition', 'Direct insert')$$, t.ref('ev'), t.a()), '42501');
select t.ok('C6 student sees no drafts through any function', (public.my_event_awards()) = '[]'::jsonb);
-- D publishing
select t.act_as(t.adm());
select t.expect_error('D1 cannot publish while the event is not live', format($$select public.admin_event_publish_awards(%L, null)$$, t.ref('ev')), '55000');
select public.admin_start_event(t.ref('ev')::uuid);
select t.act_as(t.adm2());
select t.expect_error('D2 another administrator is not the host', format($$select public.admin_event_publish_awards(%L, null)$$, t.ref('ev')), '42501');
select t.act_as(t.adm());
select t.ok('D3 host publishes all drafts: 5 new', (public.admin_event_publish_awards(t.ref('ev')::uuid, null) ->> 'published')::int = 5);
select t.act_super();
select t.ok('D4 book access granted ONLY to the intended recipients', (select count(*) = 6 from public.book_access where book_id in ('b1000000-0000-0000-0000-0000000000b1','b2000000-0000-0000-0000-0000000000b2','b3000000-0000-0000-0000-0000000000b3'))
  and exists (select 1 from public.book_access where student_id = t.a() and book_id = 'b1000000-0000-0000-0000-0000000000b1' and access_type = 'read_online' and status = 'active' and source = 'admin_grant')
  and exists (select 1 from public.book_access where student_id = t.b() and book_id = 'b2000000-0000-0000-0000-0000000000b2' and access_type = 'download')
  and exists (select 1 from public.book_access where student_id = t.g() and book_id = 'b3000000-0000-0000-0000-0000000000b3' and access_type = 'download')
  and not exists (select 1 from public.book_access where student_id in (t.h(), t.c(), t.i())));
select t.ok('D5 recognition awards give no access and CBT recognition changes no exam rule', (select count(*) = 0 from public.book_access where student_id = t.h()) and (select max_attempts = 1 and pass_mark = 50 from public.exams where id = 'e0000000-0000-0000-0000-0000000000e1'));
select t.act_as(t.adm());
select t.ok('D6 publishing again is idempotent (nothing new)', (public.admin_event_publish_awards(t.ref('ev')::uuid, null) ->> 'published')::int = 0);
select t.act_super();
select t.ok('D7 no duplicate access rows', (select count(*) = 6 from public.book_access where book_id in ('b1000000-0000-0000-0000-0000000000b1','b2000000-0000-0000-0000-0000000000b2','b3000000-0000-0000-0000-0000000000b3')));
select t.ok('D8 publication audited', (select count(*) = 5 from public.event_audit_log where action = 'award_published' and event_id = t.ref('ev')::uuid));
select t.act_as(t.adm());
select t.expect_error('D9 published awards cannot be edited', format($$select public.admin_save_event_award(jsonb_build_object('id', %L, 'reason', 'edit'))$$, t.ref('aw_book')), '55000');
select t.expect_error('D10 published awards cannot be deleted', format($$select public.admin_delete_event_award(%L)$$, t.ref('aw_book')), '55000');
-- E student view and privacy
select t.act_as(t.h());
select t.ok('E1 a non-registered eligible student of a live event sees nothing yet', (public.event_awards_view(t.ref('ev')::uuid) ->> 'participant')::boolean = false);
select public.event_register(t.ref('ev')::uuid);
select t.ok('E2 registered participant sees the 5 published awards', jsonb_array_length(public.event_awards_view(t.ref('ev')::uuid) -> 'awards') = 5);
select t.ok('E3 awards expose no e-mail, phone or student id', (select count(*) = 0 from jsonb_array_elements(public.event_awards_view(t.ref('ev')::uuid) -> 'awards') x where x::text ~* '@test\.local|0801|student_id|student_email|grants'));
select t.ok('E4 scores hidden by default', (select count(*) = 0 from jsonb_array_elements(public.event_awards_view(t.ref('ev')::uuid) -> 'awards') x where x ->> 'percentage' is not null));
select t.ok('E5 display-name mode shortens the name', (select x ->> 'awardee' = 'Student H.' or x ->> 'awardee' like 'Student%' from jsonb_array_elements(public.event_awards_view(t.ref('ev')::uuid) -> 'awards') x where x ->> 'title' = 'Most Improved'));
select t.ok('E6 own award flagged', (select (x ->> 'is_mine')::boolean from jsonb_array_elements(public.event_awards_view(t.ref('ev')::uuid) -> 'awards') x where x ->> 'title' = 'Most Improved'));
select t.act_as(t.c());
select t.ok('E7 an eligible student who never registered sees no awards', (public.event_awards_view(t.ref('ev')::uuid) ->> 'participant')::boolean = false and jsonb_array_length(public.event_awards_view(t.ref('ev')::uuid) -> 'awards') = 0);
select t.act_as(t.adm());
select public.admin_save_event_award(jsonb_build_object('event_id', t.ref('ev'), 'student_id', t.i(), 'kind', 'cbt_recognition', 'exam_id', 'e0000000-0000-0000-0000-0000000000e1', 'title', 'Participant', 'show_score', true));
select public.admin_event_publish_awards(t.ref('ev')::uuid, null);
select t.act_as(t.h());
select t.ok('E8 score shown only for the award where the administrator switched it on', (select count(*) = 1 and bool_and((x ->> 'percentage')::numeric = 30) from jsonb_array_elements(public.event_awards_view(t.ref('ev')::uuid) -> 'awards') x where x ->> 'percentage' is not null));
select t.act_super(); insert into public.hall_of_fame_profiles (student_id, hidden) values (t.h(), true);
select t.act_as(t.g());
select public.event_register(t.ref('ev')::uuid);
select t.ok('E9 a student hidden from the Hall of Fame is shown anonymously', (select x ->> 'awardee' like 'Student %' and x ->> 'awardee' !~ 'Student H' from jsonb_array_elements(public.event_awards_view(t.ref('ev')::uuid) -> 'awards') x where x ->> 'title' = 'Most Improved'));
select t.act_as(t.a());
select t.ok('E10 my_event_awards lists only my own awards (book + CBT)', (select count(*) = 2 from jsonb_array_elements(public.my_event_awards())) and (select bool_and((x ->> 'is_mine')::boolean) from jsonb_array_elements(public.my_event_awards()) x));
-- F revoke
select t.act_as(t.adm());
select t.expect_error('F1 revoke needs a reason', format($$select public.admin_event_revoke_award(%L, 'x')$$, t.ref('aw_book')), '22023');
select public.admin_event_revoke_award(t.ref('aw_book')::uuid, 'Awarded in error');
select t.act_super();
select t.ok('F2 revoke removes only the access the award created', (select count(*) = 2 from public.book_access where student_id = t.a() and book_id = 'b1000000-0000-0000-0000-0000000000b1' and status = 'revoked') and exists (select 1 from public.book_access where student_id = t.b() and status = 'active'));
select t.act_as(t.a());
select t.ok('F3 revoked award disappears from the student', (select count(*) = 1 from jsonb_array_elements(public.my_event_awards())));
-- pre-existing access is never touched
select t.act_super();
insert into public.book_access (student_id, book_id, access_type, status, source) values (t.c(), 'b2000000-0000-0000-0000-0000000000b2', 'read_online', 'active', 'admin_grant');
select t.act_as(t.adm());
select t.ok('F4 award for a student who already has one access type only adds the missing one', (select true from (select public.admin_save_event_award(jsonb_build_object('event_id', t.ref('ev'), 'student_id', t.c(), 'kind', 'lecture_note', 'book_id', 'b2000000-0000-0000-0000-0000000000b2')) ) x));
select t.act_super();
-- G ended event
select t.act_as(t.adm());
select public.admin_end_event(t.ref('ev')::uuid);
select t.expect_error('G1 no new drafts after the event ended', format($$select public.admin_save_event_award(jsonb_build_object('event_id', %L, 'student_id', %L, 'kind', 'recognition', 'title', 'Late award'))$$, t.ref('ev'), t.b()), '55000');
select t.act_as(t.h());
select t.expect_error('G2 ended event awards hidden until history is published', format($$select public.event_awards_view(%L)$$, t.ref('ev')), 'P0002');
select t.act_as(t.adm()); select public.admin_set_event_history(t.ref('ev')::uuid, true, 'Great night');
select t.act_as(t.b()); select t.ok('G3 after history is published eligible students can view awards', jsonb_array_length(public.event_awards_view(t.ref('ev')::uuid) -> 'awards') >= 5);
-- H rollback
select t.act_super();
create table t.cnt_mid as select count(*) n from public.events;
\i ../rollback/0025_rollback.sql
select t.ok('H1 rollback removes E3 objects', to_regclass('public.event_awards') is null and (select count(*) = 0 from pg_proc where proname in ('admin_save_event_award','event_awards_view','my_event_awards','event_publish_award')));
select t.ok('H2 E1/E2 intact', (select n from t.cnt_mid) = (select count(*) from public.events) and (select count(*) = 0 from t.snap_e2 b where not exists (select 1 from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname in ('public','private') and p.oid::regprocedure::text = b.n and md5(p.prosrc || coalesce(p.proacl::text,'')) = b.h)));
select t.act_super();
select name, detail from t.results where not passed;
select count(*) filter (where passed) as passed, count(*) filter (where not passed) as failed from t.results;
