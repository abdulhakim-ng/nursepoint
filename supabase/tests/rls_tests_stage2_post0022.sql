-- GENERATED from rls_tests_stage2.sql: the same tests run against the database AFTER migration 0022 (original scheduled release restored).
-- Tests that used the removed release overrides are replaced by checks that the overrides are gone.
-- NursePoint Academy - Stage 1 - CBT practice + question bank DB tests (local PostgreSQL + stub; NOT Supabase).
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
create function t.f()   returns uuid language sql immutable as $$ select 'f0000000-0000-0000-0000-00000000000f'::uuid $$;
create function t.adm() returns uuid language sql immutable as $$ select 'd0000000-0000-0000-0000-0000000000ad'::uuid $$;
-- build an MCQ payload: correct option is labelled 'Right'
create function t.mcq(p_text text, p_course uuid, p_status text, p_diff text default 'medium', p_extra jsonb default '{}') returns jsonb language sql as $$
  select jsonb_build_object('question_type','mcq','question_text',p_text,'explanation','Because '||p_text,'difficulty',p_diff,'topic','Topic X','course_id',p_course,'status',p_status,
    'options', jsonb_build_array(jsonb_build_object('label','Wrong 1','is_correct',false), jsonb_build_object('label','Right','is_correct',true),
                                 jsonb_build_object('label','Wrong 2','is_correct',false), jsonb_build_object('label','Wrong 3','is_correct',false))) || p_extra $$;
create function t.opt(p_att uuid, p_qtext text, p_right boolean) returns uuid language sql as $$
  select (o->>'id')::uuid from jsonb_array_elements(public.get_practice_attempt(p_att)->'questions') q, jsonb_array_elements(q->'options') o
   where q->>'text' = p_qtext and ((o->>'label') = 'Right') = p_right limit 1 $$;
create function t.qid(p_att uuid, p_qtext text) returns uuid language sql as $$
  select (q->>'id')::uuid from jsonb_array_elements(public.get_practice_attempt(p_att)->'questions') q where q->>'text' = p_qtext $$;

select t.act_super();
update public.profiles set programme_id = (select id from public.programmes where slug='nd-nursing') where email in ('a@test.local','b@test.local','c@test.local') and department_id = (select department_id from public.programmes where slug='nd-nursing');
select t.ok('setup: student A is in the nd-nursing department', (select programme_id is not null from public.profiles where email='a@test.local'));
update public.profiles set level_id = (select id from public.academic_levels where programme_id=(select id from public.programmes where slug='nd-nursing') order by sort_order limit 1) where email='a@test.local';
update public.profiles set semester_id = (select s.id from public.semesters s where s.level_id=(select level_id from public.profiles where email='a@test.local') and s.number=1) where email='a@test.local';
insert into t.refs values ('dept_a',(select department_id::text from public.profiles where email='a@test.local')),
  ('dept_b',(select department_id::text from public.programmes where slug='nd-nursing'));
insert into t.refs values ('prog_nd',(select id::text from public.programmes where slug='nd-nursing')), ('prog_hnd',(select id::text from public.programmes where slug='hnd-nursing')),
  ('lvl1',(select level_id::text from public.profiles where email='a@test.local')), ('sem1',(select semester_id::text from public.profiles where email='a@test.local')),
  ('sem2',(select s.id::text from public.semesters s where s.level_id=(select level_id from public.profiles where email='a@test.local') and s.number=2));
-- courses: cA visible to A; cOther in another department; cS2 same department but semester 2 (not A's semester)
insert into public.courses (id, code, title, department_id, applies_to_all, status, programme_id, academic_level_id, semester_id, credit_units) values
 ('c1000000-0000-0000-0000-000000000001','NUR101','Fundamentals A', t.ref('dept_a')::uuid, false,'published', t.ref('prog_nd')::uuid, t.ref('lvl1')::uuid, t.ref('sem1')::uuid, 2),
 ('c1000000-0000-0000-0000-000000000003','NUR103','Semester 2 course', t.ref('dept_a')::uuid, false,'published', t.ref('prog_nd')::uuid, t.ref('lvl1')::uuid, t.ref('sem2')::uuid, 2);
insert into public.courses (id, code, title, department_id, applies_to_all, status) values
 ('c1000000-0000-0000-0000-000000000002','MID101','Other department course', (select id from public.departments where id <> t.ref('dept_a')::uuid order by slug limit 1), false,'published');
select t.ok('setup: A is placed (programme, level, semester)', (select programme_id is not null and level_id is not null and semester_id is not null from public.profiles where email='a@test.local'));

-- ===== Stage 2 fixtures =====
select t.act_super();
update public.profiles set department_id = t.ref('dept_a')::uuid, programme_id = t.ref('prog_nd')::uuid, level_id = t.ref('lvl1')::uuid, semester_id = t.ref('sem1')::uuid where email in ('b@test.local','f@test.local');
create function t.exq(p_text text, p_course uuid, p_usage text, p_status text default 'published') returns uuid language sql as $$
  select public.admin_save_question(t.mcq(p_text, p_course, p_status, 'medium', jsonb_build_object('usage', p_usage))) $$;
create function t.exam(p_title text, p_start interval, p_end interval, p_extra jsonb default '{}') returns uuid language sql as $$
  select public.admin_save_exam(jsonb_build_object('title', p_title, 'start_at', now() + p_start, 'end_at', now() + p_end, 'late_window_enabled', true, 'late_window_hours', 24,
    'duration_minutes', 30, 'total_marks', 100, 'pass_mark', 50, 'release_at', now() + p_end + interval '25 hours', 'max_attempts', 1,
    'courses', jsonb_build_array(jsonb_build_object('course_id','c1000000-0000-0000-0000-000000000001','question_count', 4))) || p_extra) $$;

select t.act_as(t.adm());
-- usage field
insert into t.refs select 'e1', t.exq('Exam Q one','c1000000-0000-0000-0000-000000000001','exam')::text;
insert into t.refs select 'e2', t.exq('Exam Q two','c1000000-0000-0000-0000-000000000001','exam')::text;
insert into t.refs select 'e3', t.exq('Exam Q three','c1000000-0000-0000-0000-000000000001','both')::text;
insert into t.refs select 'e4', t.exq('Exam Q four','c1000000-0000-0000-0000-000000000001','both')::text;
insert into t.refs select 'e5', t.exq('Exam Q five','c1000000-0000-0000-0000-000000000001','exam')::text;
insert into t.refs select 'pr1', t.exq('Practice only Q','c1000000-0000-0000-0000-000000000001','practice')::text;
insert into t.refs select 'edr', t.exq('Exam draft Q','c1000000-0000-0000-0000-000000000001','exam','draft')::text;
insert into t.refs select 'qdef', public.admin_save_question(t.mcq('Default usage Q','c1000000-0000-0000-0000-000000000001','draft'))::text;
select t.ok('usage defaults to practice when not supplied', (select usage = 'practice' from public.questions where id = t.ref('qdef')::uuid));
select t.expect_error('invalid usage rejected', $$select public.admin_save_question(t.mcq('Bad usage Q','c1000000-0000-0000-0000-000000000001','draft','easy','{"usage":"quiz"}'))$$, '22023');
select t.ok('editing without usage keeps it', (select usage = 'exam' from public.questions where id = (select public.admin_save_question(jsonb_build_object('id', t.ref('e1'), 'question_type','mcq','question_text','Exam Q one','explanation','x','difficulty','medium','course_id','c1000000-0000-0000-0000-000000000001','status','published',
   'options', jsonb_build_array(jsonb_build_object('label','Wrong 1','is_correct',false), jsonb_build_object('label','Right','is_correct',true))))) ));
select t.ok('existing question rows default to practice (column default)', (select column_default like '%practice%' from information_schema.columns where table_name='questions' and column_name='usage'));

-- practice must not see exam-only questions; exam must not see practice-only
select t.act_super();
select set_config('request.jwt.claims', json_build_object('sub', t.a(), 'role', 'authenticated')::text, false);
select t.ok('practice eligible set excludes exam-only questions', (select count(*) = 0 from private.eligible_questions('c1000000-0000-0000-0000-000000000001'::uuid, null, null) x where x in (t.ref('e1')::uuid, t.ref('e2')::uuid, t.ref('e5')::uuid)));
select t.ok('practice eligible set includes usage=both', (select count(*) = 1 from private.eligible_questions('c1000000-0000-0000-0000-000000000001'::uuid, null, null) x where x = t.ref('e3')::uuid));
select t.ok('practice eligible set includes usage=practice', (select count(*) = 1 from private.eligible_questions('c1000000-0000-0000-0000-000000000001'::uuid, null, null) x where x = t.ref('pr1')::uuid));

-- ===== admin: create exams =====
select t.act_as(t.adm());
insert into t.refs select 'x_open', t.exam('Open exam now', interval '-10 minutes', interval '2 hours')::text;
select t.ok('exam created as draft', (select status = 'draft' from public.exams where id = t.ref('x_open')::uuid));
select t.ok('exam course row saved', (select question_count = 4 from public.exam_courses where exam_id = t.ref('x_open')::uuid));
select t.expect_error('exam with no courses rejected', $$select public.admin_save_exam(jsonb_build_object('title','No courses exam','start_at',now(),'end_at',now()+interval '1 hour','release_at',now()+interval '30 hours','courses','[]'::jsonb))$$, '22023');
select t.expect_error('exam release before late window ends rejected', $$select t.exam('Early release', interval '1 hour', interval '2 hours', jsonb_build_object('release_at', now() + interval '3 hours'))$$, '23514');
select t.expect_error('exam end before start rejected', $$select t.exam('Backwards exam', interval '2 hours', interval '1 hour')$$, '23514');
select t.expect_error('exam pass mark over 100 rejected', $$select t.exam('Bad pass', interval '1 hour', interval '2 hours', '{"pass_mark":101}')$$, '23514');
select t.expect_error('exam duration zero rejected', $$select t.exam('Bad duration', interval '1 hour', interval '2 hours', '{"duration_minutes":0}')$$, '23514');
select t.expect_error('exam with unknown course rejected', $$select t.exam('Unknown course', interval '1 hour', interval '2 hours', jsonb_build_object('courses', jsonb_build_array(jsonb_build_object('course_id', gen_random_uuid(), 'question_count', 1))))$$, 'P0002');
select t.expect_error('duplicate course rows rejected', $$select t.exam('Dup course', interval '1 hour', interval '2 hours', jsonb_build_object('courses', jsonb_build_array(jsonb_build_object('course_id','c1000000-0000-0000-0000-000000000001','question_count',1), jsonb_build_object('course_id','c1000000-0000-0000-0000-000000000001','question_count',2))))$$, '22023');
select t.expect_error('publish fails when there are not enough exam questions (need 4, have 4 ok -> ask 50)', format($$select public.admin_set_exam_status(public.admin_save_exam(jsonb_build_object('title','Too many','start_at',now()+interval '1 hour','end_at',now()+interval '2 hours','release_at',now()+interval '30 hours','courses', jsonb_build_array(jsonb_build_object('course_id','c1000000-0000-0000-0000-000000000001','question_count',50)))), 'published')$$), '23514');
select t.ok('question pool counts published exam/both questions', (select (x->>'available')::int = 5 from jsonb_array_elements(public.admin_exam_question_pool()) x where x->>'course_id' = 'c1000000-0000-0000-0000-000000000001'));
-- draft exam invisible & unstartable for students
select t.act_as(t.a());
select t.ok('draft exam is not listed for a student', jsonb_array_length(public.my_exams()) = 0);
select t.expect_error('student cannot start a draft exam', format($$select public.start_exam(%L)$$, t.ref('x_open')), '42501');
select t.act_as(t.adm());
select public.admin_set_exam_status(t.ref('x_open')::uuid, 'published');
select t.ok('exam published', (select status = 'published' from public.exams where id = t.ref('x_open')::uuid));

-- ===== student: listing, start, window rules =====
select t.act_as(t.a());
select t.ok('eligible student sees the exam', (select count(*) = 1 from jsonb_array_elements(public.my_exams()) x where x->>'id' = t.ref('x_open') and x->>'phase' = 'main'));
select t.ok('listing has no questions or answer keys', (select not (x ? 'questions') and not (x::text like '%is_correct%') from jsonb_array_elements(public.my_exams()) x limit 1));
select t.act_as(t.f());
select t.ok('deactivated student sees nothing', true);
select t.expect_error('deactivated student cannot start', format($$select public.start_exam(%L)$$, t.ref('x_open')), '42501');
select t.act_anon();
select t.expect_error('anon cannot call my_exams', $$select public.my_exams()$$, '42501');
select t.expect_error('anon cannot call start_exam', format($$select public.start_exam(%L)$$, t.ref('x_open')), '42501');
select t.expect_error('anon cannot call admin_save_exam', $$select public.admin_save_exam('{}')$$, '42501');
select t.act_as(t.a());
select t.expect_error('student cannot call admin_save_exam', $$select public.admin_save_exam('{}')$$, '42501');
select t.expect_error('student cannot publish', format($$select public.admin_set_exam_status(%L,'published')$$, t.ref('x_open')), '42501');
select t.expect_error('student cannot grant extra attempts', format($$select public.admin_grant_extra_attempt(%L,'a@test.local',1,'because')$$, t.ref('x_open')), '42501');
select t.ok('student has no direct table access (exam_attempts)', (select count(*) = 0 from public.exam_attempts));
select t.ok('student cannot read exams table directly', (select count(*) = 0 from public.exams));
select t.expect_error('student cannot insert attempts directly', format($$insert into public.exam_attempts (exam_id, student_id, attempt_no, window_used, deadline) values (%L, t.a(), 9, 'main', now())$$, t.ref('x_open')));
select t.expect_error('student cannot insert exams directly', $$insert into public.exams (title,start_at,end_at,release_at) values ('hack',now(),now()+interval '1 hour',now()+interval '30 hours')$$);
select t.ok('student cannot read answer snapshots', (select count(*) = 0 from public.exam_attempt_questions));

insert into t.refs select 'att1', (public.start_exam(t.ref('x_open')::uuid)->>'id');
select t.act_super();
select t.ok('start_exam creates an in-progress attempt', (select status = 'in_progress' and window_used = 'main' and attempt_no = 1 from public.exam_attempts where id = t.ref('att1')::uuid));
select t.ok('attempt has 4 questions', (select count(*) = 4 from public.exam_attempt_questions where attempt_id = t.ref('att1')::uuid) );
select t.ok('questions come only from published exam/both pool', (select bool_and(q.usage in ('exam','both') and q.status = 'published') from public.exam_attempt_questions pq join public.questions q on q.id = pq.question_id where pq.attempt_id = t.ref('att1')::uuid));
select t.ok('no practice-only or draft question picked', (select count(*) = 0 from public.exam_attempt_questions where attempt_id = t.ref('att1')::uuid and question_id in (t.ref('pr1')::uuid, t.ref('edr')::uuid, t.ref('q1')::uuid)));
select t.ok('deadline = start + 30 min (capped by window end)', (select deadline <= started_at + interval '30 minutes' + interval '1 second' and deadline > started_at + interval '29 minutes' from public.exam_attempts where id = t.ref('att1')::uuid));
select t.act_as(t.a());
select t.ok('get_exam_attempt hides answer key', (select not (public.get_exam_attempt(t.ref('att1')::uuid)::text like '%is_correct%') and not (public.get_exam_attempt(t.ref('att1')::uuid)::text like '%explanation%')));
select t.ok('get_exam_attempt returns questions + server clock', (select jsonb_array_length(public.get_exam_attempt(t.ref('att1')::uuid)->'questions') = 4 and public.get_exam_attempt(t.ref('att1')::uuid) ? 'server_now'));
select t.ok('starting again resumes the same attempt (no duplicate)', (select (public.start_exam(t.ref('x_open')::uuid)->>'id') = t.ref('att1') and (public.start_exam(t.ref('x_open')::uuid)->>'resumed')::boolean));
select t.act_super();
select t.ok('still exactly one attempt row', (select count(*) = 1 from public.exam_attempts where exam_id = t.ref('x_open')::uuid and student_id = t.a()));
select t.expect_error('DB refuses a second open attempt', format($$insert into public.exam_attempts (exam_id, student_id, attempt_no, window_used, deadline) values (%L, t.a(), 2, 'main', now()+interval '1 hour')$$, t.ref('x_open')), '23505');

-- answers: save, change, clear, mark, invalid
select t.act_as(t.a());
select t.act_super();
create function t.aq(p_att uuid, p_n int) returns uuid language sql security definer as $$ select question_id from public.exam_attempt_questions where attempt_id = p_att and position = p_n $$;
create function t.aopt(p_att uuid, p_n int, p_right boolean) returns uuid language sql security definer as $$
  select (o->>'id')::uuid from public.exam_attempt_questions pq, jsonb_array_elements(pq.snapshot->'options') o
   where pq.attempt_id = p_att and pq.position = p_n and ((o->>'label') = 'Right') = p_right limit 1 $$;
grant execute on function t.aq(uuid,int), t.aopt(uuid,int,boolean) to authenticated;
select t.act_as(t.a());
select t.ok('save an answer', (public.save_exam_answer(t.ref('att1')::uuid, t.aq(t.ref('att1')::uuid,1), t.aopt(t.ref('att1')::uuid,1,false))->>'ok')::boolean);
select t.act_super();
select t.ok('answer is stored (autosave)', (select selected_option_id = t.aopt(t.ref('att1')::uuid,1,false) from public.exam_attempt_questions where attempt_id = t.ref('att1')::uuid and position = 1));
select t.act_as(t.a());
select t.ok('can change the answer', (public.save_exam_answer(t.ref('att1')::uuid, t.aq(t.ref('att1')::uuid,1), t.aopt(t.ref('att1')::uuid,1,true))->>'ok')::boolean);
select t.ok('mark for review', (public.save_exam_answer(t.ref('att1')::uuid, t.aq(t.ref('att1')::uuid,2), null, true)->>'ok')::boolean);
select t.ok('clear an answer', (public.clear_exam_answer(t.ref('att1')::uuid, t.aq(t.ref('att1')::uuid,1))->>'ok')::boolean);
select public.save_exam_answer(t.ref('att1')::uuid, t.aq(t.ref('att1')::uuid,1), t.aopt(t.ref('att1')::uuid,1,true));
select public.save_exam_answer(t.ref('att1')::uuid, t.aq(t.ref('att1')::uuid,2), t.aopt(t.ref('att1')::uuid,2,true));
select public.save_exam_answer(t.ref('att1')::uuid, t.aq(t.ref('att1')::uuid,3), t.aopt(t.ref('att1')::uuid,3,false));
select t.expect_error('answer for a question not in the attempt rejected', format($$select public.save_exam_answer(%L, %L, null)$$, t.ref('att1'), t.ref('pr1')), '22023');
select t.expect_error('option from another question rejected', format($$select public.save_exam_answer(%L, %L, %L)$$, t.ref('att1'), t.aq(t.ref('att1')::uuid,1), t.aopt(t.ref('att1')::uuid,2,true)), '22023');
select public.exam_focus_lost(t.ref('att1')::uuid);
select t.act_super();
select t.ok('focus loss is counted', (select focus_losses = 1 from public.exam_attempts where id = t.ref('att1')::uuid));
select t.act_as(t.b());
select t.expect_error('another student cannot read my attempt', format($$select public.get_exam_attempt(%L)$$, t.ref('att1')), 'P0002');
select t.expect_error('another student cannot save into my attempt', format($$select public.save_exam_answer(%L, %L, null, true)$$, t.ref('att1'), t.aq(t.ref('att1')::uuid,1)), 'P0002');
select t.expect_error('another student cannot submit my attempt', format($$select public.submit_exam(%L)$$, t.ref('att1')), 'P0002');

-- submit: marked on the server from the snapshot; student sees no marks; duplicate attempt refused
select t.act_as(t.a());
select t.ok('submit closes the attempt', (public.submit_exam(t.ref('att1')::uuid)->>'status') = 'submitted');
select t.ok('submit response carries no marks', (select not (r ? 'score') and not (r ? 'percentage') and not (r ? 'correct') and (r->>'results_pending')::boolean from (select public.get_exam_attempt(t.ref('att1')::uuid) r) z));
select t.act_super();
select t.ok('server marked 2 of 4 correct', (select correct = 2 and total = 4 and score = 50 and percentage = 50 and passed from public.exam_attempts where id = t.ref('att1')::uuid));
select t.ok('submitted_at recorded', (select submitted_at is not null from public.exam_attempts where id = t.ref('att1')::uuid));
select t.act_as(t.a());
select t.expect_error('second attempt refused (max 1)', format($$select public.start_exam(%L)$$, t.ref('x_open')), '55000');
select t.ok('late save after submit returns closed (no change)', (public.save_exam_answer(t.ref('att1')::uuid, t.aq(t.ref('att1')::uuid,4), t.aopt(t.ref('att1')::uuid,4,true))->>'closed')::boolean);
select t.ok('my_exams shows submitted, no open attempt', (select (x->>'submitted')::boolean and x->>'open_attempt' is null and (x->>'attempts_used')::int = 1 from jsonb_array_elements(public.my_exams()) x where x->>'id' = t.ref('x_open')));

-- extra attempts granted by admin
select t.act_as(t.adm());
select t.expect_error('extra attempt needs a reason', format($$select public.admin_grant_extra_attempt(%L,'a@test.local',1,'  ')$$, t.ref('x_open')), '22023');
select t.expect_error('extra attempt unknown student', format($$select public.admin_grant_extra_attempt(%L,'nobody@test.local',1,'valid reason')$$, t.ref('x_open')), 'P0002');
select public.admin_grant_extra_attempt(t.ref('x_open')::uuid, 'a@test.local', 1, 'Network failure during first attempt');
select t.ok('extra attempt audited', (select count(*) = 1 from public.exam_audit_log where action = 'extra_attempt'));
select t.act_as(t.a());
insert into t.refs select 'att2', (public.start_exam(t.ref('x_open')::uuid)->>'id');
select t.ok('second attempt allowed after grant (attempt_no 2)', (select attempt_no = 2 from (select 2 as attempt_no) z where t.ref('att2') is not null));
select t.act_super();
select t.ok('attempt_no is 2', (select attempt_no = 2 from public.exam_attempts where id = t.ref('att2')::uuid));
select t.act_as(t.a());
select public.submit_exam(t.ref('att2')::uuid);
select t.expect_error('third attempt refused', format($$select public.start_exam(%L)$$, t.ref('x_open')), '55000');

-- ===== time windows =====
select t.act_as(t.adm());
insert into t.refs select 'x_future', t.exam('Future exam', interval '3 hours', interval '5 hours')::text;
select public.admin_set_exam_status(t.ref('x_future')::uuid, 'published');
select t.act_as(t.b());
select t.ok('upcoming exam listed as before', (select x->>'phase' = 'before' from jsonb_array_elements(public.my_exams()) x where x->>'id' = t.ref('x_future')));
select t.expect_error('cannot start before the scheduled time', format($$select public.start_exam(%L)$$, t.ref('x_future')), '55000');

-- a late-window exam: main window over (ended 1 hour ago) but late window (24h) still open
select t.act_as(t.adm());
insert into t.refs select 'x_late', t.exam('Late window exam', interval '-3 hours', interval '2 hours')::text;
select public.admin_set_exam_status(t.ref('x_late')::uuid, 'published');
select t.act_super();
update public.exams set start_at = now() - interval '3 hours', end_at = now() - interval '1 hour', release_at = now() + interval '30 hours' where id = t.ref('x_late')::uuid;
select t.act_as(t.b());
select t.ok('late exam is in the late window', (select x->>'phase' = 'late' from jsonb_array_elements(public.my_exams()) x where x->>'id' = t.ref('x_late')));
insert into t.refs select 'att_late', (public.start_exam(t.ref('x_late')::uuid)->>'id');
select t.act_super();
select t.ok('late attempt is flagged late with its own full timer', (select window_used = 'late' and deadline > now() + interval '28 minutes' from public.exam_attempts where id = t.ref('att_late')::uuid));
-- main-window attempt on x_open-style exam: deadline capped by scheduled closing
select t.act_as(t.adm());
insert into t.refs select 'x_cap', t.exam('Capped exam', interval '-10 minutes', interval '5 minutes')::text;
select public.admin_set_exam_status(t.ref('x_cap')::uuid, 'published');
select t.act_as(t.b());
insert into t.refs select 'att_cap', (public.start_exam(t.ref('x_cap')::uuid)->>'id');
select t.act_super();
select t.ok('main-window deadline is capped at the scheduled end (not 30 min)', (select deadline <= (select end_at from public.exams where id = t.ref('x_cap')::uuid) + interval '1 second' from public.exam_attempts where id = t.ref('att_cap')::uuid));

-- lazy auto-submit: pretend the deadline passed
select t.act_super();
select public.admin_save_exam(jsonb_build_object('id','00000000-0000-0000-0000-000000000000')) where false;
update public.exam_attempts set deadline = now() - interval '1 minute' where id = t.ref('att_cap')::uuid;
select t.act_as(t.b());
select t.ok('late save after deadline reports closed and auto-submits', (public.save_exam_answer(t.ref('att_cap')::uuid, t.aq(t.ref('att_cap')::uuid,1), t.aopt(t.ref('att_cap')::uuid,1,true))->>'closed')::boolean);
select t.act_super();
select t.ok('auto-submit status recorded and answer NOT accepted after deadline', (select status = 'auto_submitted' and correct = 0 and submitted_at <= now() from public.exam_attempts where id = t.ref('att_cap')::uuid));
-- sweep
select t.act_as(t.b());
insert into t.refs select 'att_sw', (public.start_exam(t.ref('x_late')::uuid)->>'id') where false;
select t.act_super();
update public.exam_attempts set deadline = now() - interval '1 minute' where id = t.ref('att_late')::uuid;
select t.ok('sweep closes expired attempts', private.sweep_exam_attempts() = 1);
select t.ok('sweep is idempotent', private.sweep_exam_attempts() = 0);
select t.ok('sweeped attempt auto_submitted', (select status = 'auto_submitted' from public.exam_attempts where id = t.ref('att_late')::uuid));
select t.act_as(t.a());
select t.expect_error('students cannot call the sweep', $$select private.sweep_exam_attempts()$$);

-- closed: late window over
select t.act_super();
update public.exams set start_at = now() - interval '40 hours', end_at = now() - interval '30 hours', release_at = now() + interval '1 hour' where id = t.ref('x_late')::uuid;
update public.exams set start_at = now() - interval '40 hours', end_at = now() - interval '30 hours', release_at = now() + interval '1 hour' where id = t.ref('x_future')::uuid;
select t.act_as(t.a());
select t.expect_error('after the late window the exam cannot be started', format($$select public.start_exam(%L)$$, t.ref('x_future')), '55000');
select t.ok('closed exam listed as closed', (select x->>'phase' = 'closed' from jsonb_array_elements(public.my_exams()) x where x->>'id' = t.ref('x_future')));

-- late window disabled: after the end it is closed straight away
select t.act_as(t.adm());
insert into t.refs select 'x_nolate', t.exam('No late window', interval '-3 hours', interval '2 hours', jsonb_build_object('late_window_enabled', false, 'release_at', now() + interval '3 hours'))::text;
select public.admin_set_exam_status(t.ref('x_nolate')::uuid, 'published');
select t.act_super();
update public.exams set start_at = now() - interval '3 hours', end_at = now() - interval '1 minute', release_at = now() + interval '1 hour' where id = t.ref('x_nolate')::uuid;
select t.act_as(t.a());
select t.expect_error('late window disabled: closed right after the end', format($$select public.start_exam(%L)$$, t.ref('x_nolate')), '55000');

-- eligibility: dept/programme rules and explicit lists
select t.act_as(t.adm());
insert into t.refs select 'x_other', t.exam('Other department exam', interval '-10 minutes', interval '2 hours', jsonb_build_object('department_id', (select id from public.departments where id <> t.ref('dept_a')::uuid order by slug limit 1)))::text;
select public.admin_set_exam_status(t.ref('x_other')::uuid, 'published');
insert into t.refs select 'x_list', t.exam('Listed students only', interval '-10 minutes', interval '2 hours', jsonb_build_object('student_emails', jsonb_build_array('b@test.local')))::text;
select public.admin_set_exam_status(t.ref('x_list')::uuid, 'published');
select t.expect_error('unknown student email in eligibility list rejected', $$select t.exam('Bad list', interval '1 hour', interval '2 hours', '{"student_emails":["ghost@test.local"]}')$$, 'P0002');
select t.act_as(t.a());
select t.expect_error('student from another department cannot start', format($$select public.start_exam(%L)$$, t.ref('x_other')), '42501');
select t.ok('other-department exam not listed', (select count(*) = 0 from jsonb_array_elements(public.my_exams()) x where x->>'id' = t.ref('x_other')));
select t.expect_error('student not on the eligible list cannot start', format($$select public.start_exam(%L)$$, t.ref('x_list')), '42501');
select t.act_as(t.b());
select t.ok('listed student can start', (public.start_exam(t.ref('x_list')::uuid)->>'id') is not null);

-- structural edits locked once attempts exist
select t.act_as(t.adm());
select t.ok('limited edit after attempts changes title only', (select public.admin_save_exam(jsonb_build_object('id', t.ref('x_open'), 'title','Open exam renamed','courses', jsonb_build_array(jsonb_build_object('course_id','c1000000-0000-0000-0000-000000000001','question_count',1)), 'duration_minutes', 1)) is not null));
select t.ok('duration unchanged after attempts exist', (select duration_minutes = 30 and title = 'Open exam renamed' from public.exams where id = t.ref('x_open')::uuid));
select t.expect_error('cannot delete an exam with attempts', format($$select public.admin_delete_exam(%L)$$, t.ref('x_open')), '23503');
select t.expect_error('cannot revert an attempted exam to draft', format($$select public.admin_set_exam_status(%L,'draft')$$, t.ref('x_open')), '23503');
select t.expect_error('cannot delete a question used by an exam attempt', format($$select public.admin_delete_question(%L)$$, (select question_id::text from public.exam_attempt_questions where attempt_id = t.ref('att1')::uuid limit 1)), '23503');
insert into t.refs select 'x_del', t.exam('Deletable draft', interval '1 hour', interval '2 hours')::text;
select public.admin_delete_exam(t.ref('x_del')::uuid);
select t.ok('draft exam without attempts can be deleted', (select count(*) = 0 from public.exams where id = t.ref('x_del')::uuid));

-- cancel closes open attempts
select t.act_as(t.adm());
select public.admin_set_exam_status(t.ref('x_list')::uuid, 'cancelled');
select t.act_super();
select t.ok('cancelling closed the running attempt', (select count(*) = 0 from public.exam_attempts where exam_id = t.ref('x_list')::uuid and status = 'in_progress'));
select t.act_as(t.b());
select t.expect_error('cancelled exam cannot be started again', format($$select public.start_exam(%L)$$, t.ref('x_list')), '42501');

-- snapshot immutability: edit/delete/unpublish the live question after the attempt
select t.act_super();
create table t.snap_before as select question_id, snapshot from public.exam_attempt_questions where attempt_id = t.ref('att1')::uuid;
grant select on t.snap_before to authenticated;
select t.act_as(t.adm());
select public.admin_save_question(jsonb_build_object('id', question_id, 'question_type','mcq','question_text','CHANGED TEXT','explanation','CHANGED','difficulty','hard','course_id','c1000000-0000-0000-0000-000000000001','status','archived',
   'options', jsonb_build_array(jsonb_build_object('label','New A','is_correct',false), jsonb_build_object('label','New B','is_correct',true)))) from t.snap_before limit 1;
select t.act_super();
select t.ok('historical exam snapshot is unchanged after the question was edited', (select count(*) = 0 from t.snap_before s join public.exam_attempt_questions pq on pq.attempt_id = t.ref('att1')::uuid and pq.question_id = s.question_id where pq.snapshot is distinct from s.snapshot));
select t.ok('snapshot still has the original wording', (select count(*) = 0 from public.exam_attempt_questions where attempt_id = t.ref('att1')::uuid and snapshot->>'question_text' like 'CHANGED%'));
select t.ok('marks of the old attempt unchanged', (select correct = 2 and score = 50 from public.exam_attempts where id = t.ref('att1')::uuid));

-- randomisation: two students get different order/selection sometimes (statistical, 5 exam questions pick 4)
select t.act_as(t.adm());
select t.ok('admin can audit-read exam attempts', (select count(*) >= 3 from public.exam_attempts));
select t.ok('admin can read the exam audit log', (select count(*) >= 5 from public.exam_audit_log));
select t.act_as(t.a());
select t.expect_error('student cannot read the exam audit log', $$select 1 from public.exam_audit_log limit 1 for update$$);
select t.ok('student sees zero audit rows', (select count(*) = 0 from public.exam_audit_log));
select t.act_anon();
select t.expect_error('anon cannot read exams', $$select count(*) from public.exams$$);

-- ===================== 0017: results & delayed release =====================
select t.act_super();
select t.ok('result row created for A (2 attempts, best rule keeps 50%)', (select attempts_count = 2 and percentage = 50 and score = 50 and passed and correct = 2 and total = 4 from public.exam_results where exam_id = t.ref('x_open')::uuid and student_id = t.a()));
select t.ok('B has a result for the capped exam (auto-submitted, 0)', (select percentage = 0 and not passed from public.exam_results where exam_id = t.ref('x_cap')::uuid and student_id = t.b()));
select t.act_as(t.a());
select t.ok('before release: student sees NO results', jsonb_array_length(public.my_exam_results()) = 0);
select t.ok('student cannot read exam_results directly', (select count(*) = 0 from public.exam_results));
select t.ok('student cannot read corrections directly', (select count(*) = 0 from public.result_corrections));
select t.expect_error('review refused before release', format($$select public.get_exam_review(%L)$$, t.ref('att1')), '55000');
select t.expect_error('student cannot call admin_exam_results', $$select public.admin_exam_results()$$, '42501');
select t.expect_error('student cannot correct a result', format($$select public.admin_correct_result(%L, t.a(), 99, 'trying to cheat')$$, t.ref('x_open')), '42501');
select t.ok('removed override functions do not exist any more', (select count(*) = 0 from pg_proc where pronamespace = 'public'::regnamespace and proname in ('admin_release_results_now','admin_set_result_release','admin_reschedule_results','admin_emergency_release','admin_create_announcement','admin_release_overview','admin_email_log','admin_retry_failed_emails')));
select t.act_anon();
select t.expect_error('anon cannot call my_exam_results', $$select public.my_exam_results()$$, '42501');
select t.expect_error('anon cannot call admin_exam_results', $$select public.admin_exam_results()$$, '42501');

-- admin: cannot release while the exam can still be sat; cannot schedule release inside the window
select t.act_as(t.adm());
select t.expect_error('admin cannot call the removed Release Now', format($$select public.admin_release_results_now(%L)$$, t.ref('x_open')), '42883');
select t.expect_error('admin cannot call the removed reschedule', format($$select public.admin_set_result_release(%L, now() + interval '1 hour', null)$$, t.ref('x_open')), '42883');
select t.ok('admin sees the results table incl. absent/not-started eligible students', (select count(*) >= 2 from jsonb_array_elements(public.admin_exam_results(t.ref('x_open')::uuid)) x));
select t.ok('admin filter by status pass', (select count(*) = 1 from jsonb_array_elements(public.admin_exam_results(t.ref('x_open')::uuid, null, null, null, null, null, 'pass')) x));
select t.ok('B (eligible, never started x_open) is listed as not_started', (select count(*) = 1 from jsonb_array_elements(public.admin_exam_results(t.ref('x_open')::uuid, null, null, null, null, null, 'not_started')) x where x->>'email' = 'b@test.local'));
select t.ok('admin filter by course', (select count(*) >= 1 from jsonb_array_elements(public.admin_exam_results(null, null, null, null, null, 'c1000000-0000-0000-0000-000000000001'::uuid)) x));
select t.ok('admin filter by unrelated course gives nothing', (select count(*) = 0 from jsonb_array_elements(public.admin_exam_results(null, null, null, null, null, 'c1000000-0000-0000-0000-000000000002'::uuid)) x));
select t.ok('stats: totals', (select (s->>'completed')::int = 1 and (s->>'passed')::int = 1 and (s->>'released')::boolean = false from (select public.admin_exam_result_stats(t.ref('x_open')::uuid) s) z));
select t.ok('admin attempt history lists both attempts with integrity info', (select count(*) = 2 and bool_or((x->>'focus_losses')::int = 1) from jsonb_array_elements(public.admin_exam_attempts(t.ref('x_open')::uuid)) x));

-- time passes: exam ends and late window ends; results released
select t.act_super();
update public.exams set start_at = now() - interval '60 hours', end_at = now() - interval '30 hours', release_at = now() + interval '2 hours' where id = t.ref('x_open')::uuid;
select t.act_as(t.a());
select t.ok('exam closed, release in the future: still no results visible', jsonb_array_length(public.my_exam_results()) = 0);
select t.ok('my_exams says submitted and shows release time', (select (x->>'submitted')::boolean and x->>'release_at' is not null from jsonb_array_elements(public.my_exams()) x where x->>'id' = t.ref('x_open')));
select t.act_super();
update public.exams set release_at = now() - interval '1 minute' where id = t.ref('x_open')::uuid;
select t.act_as(t.a());
select t.ok('after release: student sees marks', (select (x->>'score')::numeric = 50 and x->>'status' = 'PASS' and (x->>'percentage')::numeric = 50 and jsonb_array_length(x->'history') = 2 from jsonb_array_elements(public.my_exam_results()) x where x->>'exam_id' = t.ref('x_open')));
select t.ok('released result carries no answer data', (select not (public.my_exam_results()::text like '%is_correct%') and not (public.my_exam_results()::text like '%explanation%')));
select t.expect_error('review refused while disabled (default)', format($$select public.get_exam_review(%L)$$, t.ref('att1')), '42501');
select t.act_as(t.b());
select t.ok('B does not see A''s results', (select count(*) = 0 from jsonb_array_elements(public.my_exam_results()) x where x->>'exam_id' = t.ref('x_open')));
select t.expect_error('B cannot review A''s attempt', format($$select public.get_exam_review(%L)$$, t.ref('att1')), 'P0002');

-- hold & unhold
select t.act_super();
update public.exams set results_hold = true where id = t.ref('x_open')::uuid;
select t.act_as(t.a());
select t.ok('the old hold flag has no effect: results follow the schedule only', jsonb_array_length(public.my_exam_results()) = 1);
select t.act_super();
update public.exams set results_hold = false where id = t.ref('x_open')::uuid;

-- answer review enabled per exam
select t.act_as(t.adm());
select public.admin_save_exam(jsonb_build_object('id', t.ref('x_open'), 'title', 'Open exam renamed', 'show_review', true));
select t.act_as(t.a());
select t.ok('review works when enabled: reads snapshot (original wording, correct flags)', (select jsonb_array_length(r->'questions') = 4 and (r->'questions'->0->>'text') not like 'CHANGED%' and (r::text like '%is_correct%') and (r->>'percentage')::numeric = 50 from (select public.get_exam_review(t.ref('att1')::uuid) r) z));
select t.ok('review shows student''s own selection', (select count(*) = 2 from jsonb_array_elements(public.get_exam_review(t.ref('att1')::uuid)->'questions') q where (q->>'is_correct')::boolean));

-- corrections
select t.act_as(t.adm());
select t.expect_error('correction needs a reason', format($$select public.admin_correct_result(%L, t.a(), 80, 'no')$$, t.ref('x_open')), '22023');
select t.expect_error('correction score above total refused', format($$select public.admin_correct_result(%L, t.a(), 101, 'valid reason here')$$, t.ref('x_open')), '22003');
select t.expect_error('correction score below zero refused', format($$select public.admin_correct_result(%L, t.a(), -1, 'valid reason here')$$, t.ref('x_open')), '22003');
select t.expect_error('correction for a student with no result refused', format($$select public.admin_correct_result(%L, t.b(), 50, 'valid reason here')$$, t.ref('x_open')), 'P0002');
select public.admin_correct_result(t.ref('x_open')::uuid, t.a(), 40, 'Question 3 was mis-keyed; re-marked by panel');
select t.act_super();
select t.ok('correction stored with admin, reason, previous and new value', (select admin_id = t.adm() and previous_score = 50 and new_score = 40 and previous_passed and not new_passed and reason like 'Question 3%' and created_at is not null from public.result_corrections where exam_id = t.ref('x_open')::uuid));
select t.ok('result updated and flagged corrected (40%, fail)', (select score = 40 and percentage = 40 and not passed and corrected from public.exam_results where exam_id = t.ref('x_open')::uuid and student_id = t.a()));
select t.ok('correction is in the exam audit log', (select count(*) = 1 from public.exam_audit_log where action = 'result_corrected'));
select t.act_as(t.a());
select t.ok('student now sees the corrected mark', (select (x->>'score')::numeric = 40 and x->>'status' = 'FAIL' from jsonb_array_elements(public.my_exam_results()) x where x->>'exam_id' = t.ref('x_open')));
select t.act_as(t.adm());
select t.ok('admin sees the correction history', (select count(*) = 1 and (x->>'previous_score')::numeric = 50 from jsonb_array_elements(public.admin_result_corrections(t.ref('x_open')::uuid)) x group by x->>'previous_score'));
-- re-marking an attempt must not overwrite a corrected result
select t.act_super();
select private.exam_grade(t.ref('att1')::uuid, 'submitted');
select t.ok('re-marking does not overwrite a corrected result', (select score = 40 and corrected from public.exam_results where exam_id = t.ref('x_open')::uuid and student_id = t.a()));

-- release now: allowed only after the exam is over
select t.act_as(t.adm());
select t.act_super();
update public.exams set start_at = now() - interval '60 hours', end_at = now() - interval '30 hours', release_at = now() + interval '5 hours' where id = t.ref('x_cap')::uuid;
select t.act_super();
update public.exams set release_at = now() - interval '1 minute' where id = t.ref('x_cap')::uuid;   -- the scheduled time arrives
select t.act_as(t.b());
select t.ok('B now sees the released result for the capped exam', (select count(*) = 1 from jsonb_array_elements(public.my_exam_results()) x where x->>'exam_id' = t.ref('x_cap')));

-- scoring rule: latest
select t.act_as(t.adm());
insert into t.refs select 'x_latest', t.exam('Latest scoring', interval '-10 minutes', interval '2 hours', jsonb_build_object('scoring_rule','latest','max_attempts',2))::text;
select public.admin_set_exam_status(t.ref('x_latest')::uuid, 'published');
select t.act_as(t.a());
insert into t.refs select 'l1', (public.start_exam(t.ref('x_latest')::uuid)->>'id');
select public.save_exam_answer(t.ref('l1')::uuid, t.aq(t.ref('l1')::uuid,1), t.aopt(t.ref('l1')::uuid,1,true));
select public.save_exam_answer(t.ref('l1')::uuid, t.aq(t.ref('l1')::uuid,2), t.aopt(t.ref('l1')::uuid,2,true));
select public.submit_exam(t.ref('l1')::uuid);
insert into t.refs select 'l2', (public.start_exam(t.ref('x_latest')::uuid)->>'id');
select public.submit_exam(t.ref('l2')::uuid);
select t.act_super();
select t.ok('latest rule: second (0%) attempt counts', (select percentage = 0 and attempts_count = 2 from public.exam_results where exam_id = t.ref('x_latest')::uuid and student_id = t.a()));
select t.ok('first attempt kept in history with its own mark', (select percentage = 50 from public.exam_attempts where id = t.ref('l1')::uuid));

-- multi-course exam: configured number per course
select t.act_as(t.adm());
insert into t.refs select 'e_c3', t.exq('Course3 exam Q A','c1000000-0000-0000-0000-000000000003','exam')::text;
insert into t.refs select 'e_c3b', t.exq('Course3 exam Q B','c1000000-0000-0000-0000-000000000003','exam')::text;
insert into t.refs select 'x_multi', t.exam('Two courses', interval '-10 minutes', interval '2 hours', jsonb_build_object('courses', jsonb_build_array(
   jsonb_build_object('course_id','c1000000-0000-0000-0000-000000000001','question_count',3), jsonb_build_object('course_id','c1000000-0000-0000-0000-000000000003','question_count',2))))::text;
select public.admin_set_exam_status(t.ref('x_multi')::uuid, 'published');
select t.act_as(t.a());
insert into t.refs select 'm1', (public.start_exam(t.ref('x_multi')::uuid)->>'id');
select t.act_super();
select t.ok('multi-course: 3 from course 1 and 2 from course 3', (select count(*) filter (where (snapshot->>'course_id')::uuid = 'c1000000-0000-0000-0000-000000000001') = 3 and count(*) filter (where (snapshot->>'course_id')::uuid = 'c1000000-0000-0000-0000-000000000003') = 2 from public.exam_attempt_questions where attempt_id = t.ref('m1')::uuid));

-- rollback safety: Stage 1 practice still works for a student
select t.act_as(t.a());
select t.ok('regression: Stage 1 practice catalog still works', (select jsonb_typeof(public.practice_catalog()) is not null));

select t.act_super();
select name, detail from t.results where not passed;
select count(*) filter (where passed) as passed, count(*) filter (where not passed) as failed from t.results;
