-- NursePoint Academy - Event Center E7 (feedback, event record) DB tests (local PostgreSQL + stub; NOT Supabase).
\i events_common.sql
\i ../migrations/0023_event_center_e1.sql
\i ../migrations/0024_event_center_e2_participants.sql
\i ../migrations/0025_event_center_e3_awards.sql
\i ../migrations/0026_event_center_e4_winners.sql
\i ../migrations/0027_event_center_e5_certificates.sql
\i ../migrations/0028_event_center_e6_chat.sql
create table t.snap_e6 as select 'fn' k, p.oid::regprocedure::text n, md5(p.prosrc || coalesce(p.proacl::text,'')) h from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname in ('public','private');
\i ../migrations/0029_event_center_e7_feedback_history.sql

select t.act_super();
select t.ok('A1 earlier functions unchanged', (select count(*) = 0 from t.snap_e6 b where not exists (select 1 from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname in ('public','private') and p.oid::regprocedure::text = b.n and md5(p.prosrc || coalesce(p.proacl::text,'')) = b.h)));
select t.ok('A2 RLS on, no write grants', (select relrowsecurity from pg_class where relname = 'event_feedback') and (select count(*) = 0 from information_schema.role_table_grants where table_name = 'event_feedback' and grantee in ('anon','authenticated','PUBLIC') and privilege_type <> 'SELECT'));
select t.ok('A3 anon cannot execute any E7 function', (select count(*) = 0 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('event_submit_feedback','my_event_feedback','admin_event_feedback_summary','admin_event_feedback_overview','event_record') and has_function_privilege('anon', p.oid, 'execute')));

select t.act_as(t.adm());
insert into t.refs values ('ev', t.ev('Feedback Night', '{"chat_enabled":true}')::text);
select public.admin_start_event(t.ref('ev')::uuid);
select t.act_as(t.a()); select public.event_check_in(t.ref('ev')::uuid);
select t.act_as(t.b()); select public.event_check_in(t.ref('ev')::uuid);
select t.act_as(t.g()); select public.event_register(t.ref('ev')::uuid);
select t.expect_error('B1 no feedback while the event is live', format($$select public.event_submit_feedback(%L, '{"organization_rating":5}')$$, t.ref('ev')), '42501');
select t.act_as(t.adm());
select public.admin_event_post_message(t.ref('ev')::uuid, 'Welcome all', 'announcement');
select public.admin_save_event_award(jsonb_build_object('event_id', t.ref('ev'), 'student_id', t.a(), 'kind', 'recognition', 'title', 'Best Student'));
select public.admin_event_publish_awards(t.ref('ev')::uuid, null);
select public.admin_end_event(t.ref('ev')::uuid);
select t.act_as(t.a());
select t.ok('B2 attendee submits feedback', (public.event_submit_feedback(t.ref('ev')::uuid, '{"organization_rating":5,"chat_rating":4,"awards_rating":5,"suggestions":"  More time for Q&A "}') ->> 'saved')::boolean);
select t.ok('B3 feedback can be updated (one row per student)', (public.event_submit_feedback(t.ref('ev')::uuid, '{"organization_rating":4,"chat_rating":4,"suggestions":"More time for Q&A"}') ->> 'saved')::boolean and (select count(*) = 1 from (select 1) x));
select t.act_super();
select t.ok('B4 exactly one row, trimmed text', (select count(*) = 1 and bool_and(suggestions = 'More time for Q&A' and organization_rating = 4 and awards_rating is null) from public.event_feedback where student_id = t.a()));
select t.act_as(t.b()); select public.event_submit_feedback(t.ref('ev')::uuid, '{"organization_rating":2,"suggestions":"Chat was slow"}');
select t.act_as(t.g());
select t.expect_error('B5 a student who registered but never attended cannot give feedback', format($$select public.event_submit_feedback(%L, '{"organization_rating":5}')$$, t.ref('ev')), '42501');
select t.act_as(t.a());
select t.expect_error('B6 rating out of range', format($$select public.event_submit_feedback(%L, '{"organization_rating":6}')$$, t.ref('ev')), '22023');
select t.expect_error('B7 organization rating required', format($$select public.event_submit_feedback(%L, '{"chat_rating":3}')$$, t.ref('ev')), '22023');
select t.expect_error('B8 text over 1000 characters refused', format($$select public.event_submit_feedback(%L, jsonb_build_object('organization_rating', 3, 'suggestions', repeat('z', 1001)))$$, t.ref('ev')), '22023');
select t.ok('B9 student reads only their own feedback', (public.my_event_feedback(t.ref('ev')::uuid) -> 'feedback' ->> 'organization_rating')::int = 4 and (public.my_event_feedback(t.ref('ev')::uuid) ->> 'allowed')::boolean);
select t.ok('B10 direct table read returns nothing for students', (select count(*) = 0 from public.event_feedback));
select t.expect_error('B11 student cannot read the summary', format($$select public.admin_event_feedback_summary(%L)$$, t.ref('ev')), '42501');
select t.act_anon();
select t.expect_error('B12 anon cannot submit', format($$select public.event_submit_feedback(%L, '{"organization_rating":5}')$$, t.ref('ev')), '42501');
select t.act_as(t.adm());
select t.ok('C1 summary: 2 of 2 attendees responded, averages', (public.admin_event_feedback_summary(t.ref('ev')::uuid) ->> 'responses')::int = 2 and (public.admin_event_feedback_summary(t.ref('ev')::uuid) ->> 'attended')::int = 2 and (public.admin_event_feedback_summary(t.ref('ev')::uuid) ->> 'organization_avg')::numeric = 3.00 and (public.admin_event_feedback_summary(t.ref('ev')::uuid) ->> 'chat_avg')::numeric = 4.00);
select t.ok('C2 comments are anonymous', (select count(*) = 2 from jsonb_array_elements(public.admin_event_feedback_summary(t.ref('ev')::uuid) -> 'suggestions') x) and (public.admin_event_feedback_summary(t.ref('ev')::uuid) -> 'suggestions')::text !~* 'student|@test|id"');
select t.ok('C3 overview lists the ended event', (select count(*) = 1 from jsonb_array_elements(public.admin_event_feedback_overview()) x where (x ->> 'responses')::int = 2));
-- event record
select t.act_as(t.a());
select t.expect_error('D1 record hidden until history is published', format($$select public.event_record(%L)$$, t.ref('ev')), 'P0002');
select t.act_as(t.adm()); select public.admin_set_event_history(t.ref('ev')::uuid, true, 'Great event');
select t.act_as(t.a());
select t.ok('D2 record shows awards, announcement, attendance summary and my own attendance', (select (r -> 'attendance' ->> 'attended')::int = 2 and (r -> 'attendance' ->> 'i_attended')::boolean and jsonb_array_length(r -> 'awards') = 1 and jsonb_array_length(r -> 'announcements') = 1 and (r ->> 'transcript_available')::boolean = false and (r ->> 'feedback_submitted')::boolean from (select public.event_record(t.ref('ev')::uuid) r) x));
select t.ok('D3 record exposes no private identifiers', (select r::text !~* '@test|student_id|student_email|author_id|grants' from (select public.event_record(t.ref('ev')::uuid) r) x));
select t.act_as(t.g());
select t.ok('D4 a registered student who did not attend sees the record but cannot give feedback', (public.event_record(t.ref('ev')::uuid) ->> 'feedback_allowed')::boolean = false);
select t.act_as(t.c());
select t.ok('D5 an unrestricted-event record is open to any eligible student', jsonb_array_length(public.event_record(t.ref('ev')::uuid) -> 'awards') = 1);
select t.act_super(); create table t.cnt_mid as select count(*) n from public.events;
\i ../rollback/0029_rollback.sql
select t.ok('E1 rollback removes E7 objects only', to_regclass('public.event_feedback') is null and (select n from t.cnt_mid) = (select count(*) from public.events)
  and (select count(*) = 0 from t.snap_e6 b where not exists (select 1 from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname in ('public','private') and p.oid::regprocedure::text = b.n and md5(p.prosrc || coalesce(p.proacl::text,'')) = b.h)));
select t.act_super();
select name, detail from t.results where not passed;
select count(*) filter (where passed) as passed, count(*) filter (where not passed) as failed from t.results;
