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

-- ===== admin: question bank =====
select t.act_as(t.adm());
insert into t.refs select 'q1', public.admin_save_question(t.mcq('Q one','c1000000-0000-0000-0000-000000000001','published','easy'))::text;
insert into t.refs select 'q2', public.admin_save_question(t.mcq('Q two','c1000000-0000-0000-0000-000000000001','published','medium'))::text;
insert into t.refs select 'q3', public.admin_save_question(t.mcq('Q three','c1000000-0000-0000-0000-000000000001','published','hard'))::text;
insert into t.refs select 'qdraft', public.admin_save_question(t.mcq('Q draft','c1000000-0000-0000-0000-000000000001','draft'))::text;
insert into t.refs select 'qarch', public.admin_save_question(t.mcq('Q archived','c1000000-0000-0000-0000-000000000001','archived'))::text;
insert into t.refs select 'qhnd', public.admin_save_question(t.mcq('Q hnd only','c1000000-0000-0000-0000-000000000001','published','medium', jsonb_build_object('programme_id', t.ref('prog_hnd'), 'department_id', t.ref('dept_a'))))::text;
insert into t.refs select 'qs2', public.admin_save_question(t.mcq('Q sem2 only','c1000000-0000-0000-0000-000000000001','published','medium', jsonb_build_object('programme_id', t.ref('prog_nd'), 'academic_level_id', t.ref('lvl1'), 'semester_id', t.ref('sem2'))))::text;
insert into t.refs select 'qoth', public.admin_save_question(t.mcq('Q other dept course','c1000000-0000-0000-0000-000000000002','published'))::text;
insert into t.refs select 'qs2c', public.admin_save_question(t.mcq('Q sem2 course','c1000000-0000-0000-0000-000000000003','published'))::text;
insert into t.refs select 'qtf', public.admin_save_question(jsonb_build_object('question_type','true_false','question_text','The heart has four chambers','explanation','Yes','difficulty','easy','course_id','c1000000-0000-0000-0000-000000000001','status','published',
   'options', jsonb_build_array(jsonb_build_object('label','True','is_correct',false), jsonb_build_object('label','Right','is_correct',true))))::text;
select t.ok('admin created questions', (select count(*) = 10 from public.questions));
select t.ok('options saved (4 for mcq)', (select count(*) = 4 from public.question_options where question_id = t.ref('q1')::uuid));
select t.expect_error('mcq with no correct option rejected', $$select public.admin_save_question(jsonb_set(t.mcq('Bad zero','c1000000-0000-0000-0000-000000000001','draft'),'{options}','[{"label":"a","is_correct":false},{"label":"b","is_correct":false}]'))$$, '22023');
select t.expect_error('mcq with two correct options rejected', $$select public.admin_save_question(jsonb_set(t.mcq('Bad two','c1000000-0000-0000-0000-000000000001','draft'),'{options}','[{"label":"a","is_correct":true},{"label":"b","is_correct":true}]'))$$, '22023');
select t.expect_error('mcq with one option rejected', $$select public.admin_save_question(jsonb_set(t.mcq('Bad one','c1000000-0000-0000-0000-000000000001','draft'),'{options}','[{"label":"a","is_correct":true}]'))$$, '22023');
select t.expect_error('mcq with 7 options rejected', $$select public.admin_save_question(jsonb_set(t.mcq('Bad seven','c1000000-0000-0000-0000-000000000001','draft'),'{options}','[{"label":"1","is_correct":true},{"label":"2"},{"label":"3"},{"label":"4"},{"label":"5"},{"label":"6"},{"label":"7"}]'))$$, '22023');
select t.expect_error('empty option label rejected', $$select public.admin_save_question(jsonb_set(t.mcq('Bad label','c1000000-0000-0000-0000-000000000001','draft'),'{options}','[{"label":" ","is_correct":true},{"label":"b"}]'))$$, '22023');
select t.expect_error('true/false needs exactly two options', $$select public.admin_save_question(t.mcq('Bad tf','c1000000-0000-0000-0000-000000000001','draft','easy','{"question_type":"true_false"}'))$$, '22023');
select t.expect_error('essay type not supported', $$select public.admin_save_question(t.mcq('Bad type','c1000000-0000-0000-0000-000000000001','draft','easy','{"question_type":"essay"}'))$$, '22023');
select t.expect_error('invalid difficulty rejected', $$select public.admin_save_question(t.mcq('Bad diff','c1000000-0000-0000-0000-000000000001','draft','impossible'))$$, '23514');
select t.expect_error('publishing without a course rejected', $$select public.admin_save_question(t.mcq('No course',null,'published'))$$, '23514');
select t.expect_error('question text too short rejected', $$select public.admin_save_question(t.mcq('abc','c1000000-0000-0000-0000-000000000001','draft'))$$, '23514');
select t.expect_error('level without programme rejected', format($$select public.admin_save_question(t.mcq('Chain bad','c1000000-0000-0000-0000-000000000001','draft','easy', jsonb_build_object('academic_level_id', %L)))$$, t.ref('lvl1')), '23514');
select t.expect_error('semester of a different level rejected', format($$select public.admin_save_question(t.mcq('Chain bad 2','c1000000-0000-0000-0000-000000000001','draft','easy', jsonb_build_object('department_id', %L, 'programme_id', %L, 'semester_id', %L)))$$, t.ref('dept_a'), t.ref('prog_nd'), t.ref('sem1')), '23514');
select t.ok('department defaults from the course', (select department_id = t.ref('dept_a')::uuid from public.questions where id = t.ref('q1')::uuid));
-- editing keeps option ids stable
insert into t.refs select 'opt_before', (select id::text from public.question_options where question_id = t.ref('q3')::uuid and label = 'Right');
select public.admin_save_question(jsonb_build_object('id', t.ref('q3'), 'question_type','mcq','question_text','Q three edited','explanation','e','difficulty','hard','course_id','c1000000-0000-0000-0000-000000000001','status','published',
  'options', jsonb_build_array(jsonb_build_object('id', t.ref('opt_before'), 'label','Right','is_correct',true), jsonb_build_object('label','New wrong','is_correct',false))));
select t.ok('edit keeps existing option id and replaces the removed ones', (select count(*) = 2 and bool_or(id = t.ref('opt_before')::uuid) from public.question_options where question_id = t.ref('q3')::uuid));
select t.ok('edit changed the text', (select question_text = 'Q three edited' from public.questions where id = t.ref('q3')::uuid));
select public.admin_save_question(jsonb_build_object('id', t.ref('q3'), 'question_type','mcq','question_text','Q three','explanation','Because Q three','difficulty','hard','course_id','c1000000-0000-0000-0000-000000000001','status','published',
  'options', jsonb_build_array(jsonb_build_object('id', t.ref('opt_before'), 'label','Right','is_correct',true), jsonb_build_object('label','Wrong 1','is_correct',false), jsonb_build_object('label','Wrong 2','is_correct',false))));
select t.ok('bulk publish a ready draft', public.admin_set_question_status(array[t.ref('qdraft')::uuid], 'published') = 1);
select t.ok('bulk unpublish', public.admin_set_question_status(array[t.ref('qdraft')::uuid], 'draft') = 1);
select t.expect_error('invalid status rejected', format($$select public.admin_set_question_status(array[%L::uuid],'deleted')$$, t.ref('qdraft')), '22023');
select t.ok('stats count questions', (public.admin_cbt_stats()->>'questions')::int = 10 and (public.admin_cbt_stats()->>'archived')::int = 1);
select t.ok('audit log records admin actions', (select count(*) >= 10 from public.cbt_audit_log));
select t.ok('global default settings exist (unlimited attempts)', (select count(*) = 1 and bool_and(max_attempts is null) from public.practice_settings where course_id is null));
select t.expect_error('invalid pass mark rejected', $$update public.practice_settings set pass_mark = 150 where course_id is null$$, '23514');
select t.expect_error('invalid duration rejected', $$update public.practice_settings set duration_minutes = 0 where course_id is null$$, '23514');
select t.expect_error('admin cannot insert another global settings row (policy)', $$insert into public.practice_settings (course_id) values (null)$$, '42501');
select t.ok('admin can insert course specific settings', t.affected($$insert into public.practice_settings (course_id, max_questions, duration_minutes, pass_mark) values ('c1000000-0000-0000-0000-000000000001', 4, 10, 50)$$) = 1);
select t.ok('settings changes are audited', (select count(*) >= 1 from public.cbt_audit_log where action = 'settings_saved'));

-- ===== anon =====
select t.act_anon();
select t.expect_error('anon cannot read questions', 'select * from public.questions', '42501');
select t.expect_error('anon cannot read options', 'select * from public.question_options', '42501');
select t.expect_error('anon cannot start practice', $$select public.start_practice('c1000000-0000-0000-0000-000000000001')$$, '42501');
select t.expect_error('anon cannot see the catalog', 'select public.practice_catalog()', '42501');
select t.expect_error('anon cannot save a question', $$select public.admin_save_question('{}')$$, '42501');

-- ===== student A =====
select t.act_as(t.a());
select t.ok('student cannot read the question bank directly', (select count(*) = 0 from public.questions));
select t.ok('student cannot read answer options directly', (select count(*) = 0 from public.question_options));
select t.ok('student cannot read practice settings directly', (select count(*) = 0 from public.practice_settings));
select t.ok('student cannot read audit log', (select count(*) = 0 from public.cbt_audit_log));
select t.ok('student cannot read raw attempt questions', (select count(*) = 0 from public.practice_attempt_questions));
select t.expect_error('student cannot insert questions', $$insert into public.questions (question_text, course_id) values ('hacked question','c1000000-0000-0000-0000-000000000001')$$, '42501');
select t.expect_error('student cannot insert options', format($$insert into public.question_options (question_id,label,is_correct) values (%L,'x',true)$$, t.ref('q1')), '42501');
select t.ok('student cannot edit settings (0 rows)', t.affected($$update public.practice_settings set pass_mark = 1$$) = 0);
select t.expect_error('student cannot insert settings', $$insert into public.practice_settings (course_id) values ('c1000000-0000-0000-0000-000000000001')$$, '42501');
select t.expect_error('student cannot create attempts directly', format($$insert into public.practice_attempts (student_id,course_id,duration_minutes,pass_mark,show_results,show_answers,show_explanations,deadline) values (%L,'c1000000-0000-0000-0000-000000000001',1,1,true,true,true,now()+interval '1 day')$$, t.a()), '42501');
select t.expect_error('student cannot write scores', $$update public.practice_attempts set score_pct = 100$$, '42501');
select t.expect_error('student cannot call admin_save_question', $$select public.admin_save_question('{}')$$, '42501');
select t.expect_error('student cannot change question status', format($$select public.admin_set_question_status(array[%L::uuid],'archived')$$, t.ref('q1')), '42501');
select t.expect_error('student cannot delete questions', format($$select public.admin_delete_question(%L)$$, t.ref('q1')), '42501');
select t.expect_error('student cannot read CBT stats', 'select public.admin_cbt_stats()', '42501');
insert into t.refs select 'catalog', public.practice_catalog()::text;
select t.ok('catalog lists only the eligible course', (select jsonb_array_length(t.ref('catalog')::jsonb) = 1 and t.ref('catalog')::jsonb->0->>'code' = 'NUR101'));
select t.ok('catalog counts only eligible published questions (q1,q2,q3,tf = 4)', (t.ref('catalog')::jsonb->0->>'question_count')::int = 4, t.ref('catalog'));
select t.ok('catalog difficulty counts', (t.ref('catalog')::jsonb->0->>'easy')::int = 2 and (t.ref('catalog')::jsonb->0->>'hard')::int = 1);
select t.expect_error('cannot practise a course of another department', $$select public.start_practice('c1000000-0000-0000-0000-000000000002')$$, '42501');
select t.expect_error('cannot practise a course of another semester', $$select public.start_practice('c1000000-0000-0000-0000-000000000003')$$, '42501');
insert into t.refs select 'att1', (public.start_practice('c1000000-0000-0000-0000-000000000001', 10)->>'id');
select t.ok('attempt serves only eligible questions (4: no draft/archived/hnd/sem2)', (select jsonb_array_length(public.get_practice_attempt(t.ref('att1')::uuid)->'questions') = 4));
select t.ok('settings cap applies (course max 4 questions)', (select (public.get_practice_attempt(t.ref('att1')::uuid)->>'question_count')::int = 4));
select t.ok('in-progress payload never contains answer keys or explanations', (select position('is_correct' in public.get_practice_attempt(t.ref('att1')::uuid)::text) = 0 and position('Because' in public.get_practice_attempt(t.ref('att1')::uuid)::text) = 0));
select t.act_super();
select t.ok('server deadline = start + configured duration', (select deadline - started_at = interval '10 minutes' from public.practice_attempts where id = t.ref('att1')::uuid));
select t.ok('attempt questions exclude q_draft/q_archived/q_hnd/q_sem2', (select count(*) = 0 from public.practice_attempt_questions where attempt_id = t.ref('att1')::uuid and question_id in (t.ref('qdraft')::uuid, t.ref('qarch')::uuid, t.ref('qhnd')::uuid, t.ref('qs2')::uuid, t.ref('qoth')::uuid)));
select t.act_as(t.a());
select t.ok('starting again resumes the same attempt', (public.start_practice('c1000000-0000-0000-0000-000000000001')->>'id') = t.ref('att1')::text);
select t.expect_error('unknown option rejected', format($$select public.save_practice_answer(%L, %L, gen_random_uuid())$$, t.ref('att1'), t.qid(t.ref('att1')::uuid,'Q one')), '22023');
select t.expect_error('question outside the attempt rejected', format($$select public.save_practice_answer(%L, %L, null)$$, t.ref('att1'), t.ref('qoth')), '22023');
select public.save_practice_answer(t.ref('att1')::uuid, t.qid(t.ref('att1')::uuid,'Q one'), t.opt(t.ref('att1')::uuid,'Q one',true), true);
select public.save_practice_answer(t.ref('att1')::uuid, t.qid(t.ref('att1')::uuid,'Q two'), t.opt(t.ref('att1')::uuid,'Q two',false), false);
select public.save_practice_answer(t.ref('att1')::uuid, t.qid(t.ref('att1')::uuid,'Q three'), t.opt(t.ref('att1')::uuid,'Q three',true), null);
select t.ok('answers are saved on the server and survive a reload', (select (q->>'selected_option_id') is not null from jsonb_array_elements(public.get_practice_attempt(t.ref('att1')::uuid)->'questions') q where q->>'text'='Q one'));
select t.ok('mark-for-review is saved', (select (q->>'marked')::boolean from jsonb_array_elements(public.get_practice_attempt(t.ref('att1')::uuid)->'questions') q where q->>'text'='Q one'));
select public.clear_practice_answer(t.ref('att1')::uuid, t.qid(t.ref('att1')::uuid,'Q three'));
select t.ok('an answer can be cleared', (select (q->>'selected_option_id') is null from jsonb_array_elements(public.get_practice_attempt(t.ref('att1')::uuid)->'questions') q where q->>'text'='Q three'));
select public.save_practice_answer(t.ref('att1')::uuid, t.qid(t.ref('att1')::uuid,'Q three'), t.opt(t.ref('att1')::uuid,'Q three',true), null);
-- another student cannot touch this attempt
select t.act_as(t.b());
select t.expect_error('other student cannot read the attempt', format($$select public.get_practice_attempt(%L)$$, t.ref('att1')), 'P0002');
select t.expect_error('other student cannot save answers', format($$select public.save_practice_answer(%L, %L, null, true)$$, t.ref('att1'), t.ref('q1')), 'P0002');
select t.expect_error('other student cannot submit', format($$select public.submit_practice(%L)$$, t.ref('att1')), 'P0002');
select t.expect_error('student in another department cannot start the course', $$select public.start_practice('c1000000-0000-0000-0000-000000000001')$$, '42501');
select t.ok('other student sees no attempts in history', jsonb_array_length(public.my_practice_history()) = 0);
select t.act_as(t.a());
-- submit: Q one right, Q two wrong, Q three right, TF unanswered => 2/4 = 50.00 = pass mark 50 -> passed
insert into t.refs select 'res1', public.submit_practice(t.ref('att1')::uuid)::text;
select t.ok('marking is correct (2 of 4 correct)', (t.ref('res1')::jsonb->>'correct')::int = 2 and (t.ref('res1')::jsonb->>'total')::int = 4 and (t.ref('res1')::jsonb->>'incorrect')::int = 2);
select t.ok('percentage and pass/fail computed on the server (50% passes a 50 pass mark)', (t.ref('res1')::jsonb->>'score_pct')::numeric = 50 and (t.ref('res1')::jsonb->>'passed')::boolean);
select t.ok('review with correct answers and explanations is available after submission', jsonb_array_length(t.ref('res1')::jsonb->'review') = 4 and position('Because' in t.ref('res1')) > 0 and position('is_correct' in t.ref('res1')) > 0);
select t.ok('unanswered question counts as incorrect', (select bool_or(r->>'is_correct' = 'false' and r->>'selected_option_id' is null) from jsonb_array_elements(t.ref('res1')::jsonb->'review') r));
select t.ok('cannot save answers after submission (closed flag)', (public.save_practice_answer(t.ref('att1')::uuid, t.ref('q1')::uuid, null, true)->>'closed')::boolean);
select t.ok('submitting twice is harmless and returns the same result', (public.submit_practice(t.ref('att1')::uuid)->>'score_pct')::numeric = 50);
select t.ok('history shows the attempt', jsonb_array_length(public.my_practice_history()) = 1);
-- unlimited attempts by default (global): course-specific row has max_attempts null too -> start several
insert into t.refs select 'att2', public.start_practice('c1000000-0000-0000-0000-000000000001', 2, null, null)->>'id';
select t.ok('requested count below the cap is honoured (2 questions)', (public.get_practice_attempt(t.ref('att2')::uuid)->>'question_count')::int = 2);
select public.submit_practice(t.ref('att2')::uuid);
select t.ok('second submit-and-restart works: unlimited attempts by default', public.start_practice('c1000000-0000-0000-0000-000000000001', 1) is not null);
select t.act_super();
update public.practice_attempts set status='submitted', submitted_at=now(), total=1, correct=0, score_pct=0, passed=false where status='in_progress';
select t.act_as(t.adm());
update public.practice_settings set max_attempts = 3, allow_difficulty_choice = false where course_id = 'c1000000-0000-0000-0000-000000000001';
select t.act_as(t.a());
-- 3 attempts used now -> limit reached
select t.expect_error('attempt limit set by admin is enforced', $$select public.start_practice('c1000000-0000-0000-0000-000000000001')$$, '55000');
select t.act_as(t.adm());
update public.practice_settings set max_attempts = null where course_id = 'c1000000-0000-0000-0000-000000000001';
select t.act_as(t.a());
insert into t.refs select 'att4', public.start_practice('c1000000-0000-0000-0000-000000000001', 4, 'easy', null)->>'id';
select t.ok('difficulty choice ignored when admin disabled it (all difficulties served)', (select count(distinct q->>'difficulty') > 1 from jsonb_array_elements(public.get_practice_attempt(t.ref('att4')::uuid)->'questions') q));
-- server-side expiry / automatic submission
select public.save_practice_answer(t.ref('att4')::uuid, t.qid(t.ref('att4')::uuid,'Q one'), t.opt(t.ref('att4')::uuid,'Q one',true), null);
select t.act_super();
update public.practice_attempts set deadline = now() - interval '1 minute' where id = t.ref('att4')::uuid;
select t.act_as(t.a());
select t.ok('answers after the server deadline are refused', (public.save_practice_answer(t.ref('att4')::uuid, t.ref('q1')::uuid, null, true)->>'closed')::boolean);
select t.act_super();
select t.ok('expired attempt was auto-submitted and marked with the saved answers', (select status = 'expired' and total = 4 and correct = 1 from public.practice_attempts where id = t.ref('att4')::uuid));
select t.act_as(t.a());
-- visibility settings: results hidden / answers hidden / disabled
select t.act_as(t.adm());
update public.practice_settings set show_results = false where course_id = 'c1000000-0000-0000-0000-000000000001';
select t.act_as(t.a());
insert into t.refs select 'att5', public.start_practice('c1000000-0000-0000-0000-000000000001', 1)->>'id';
insert into t.refs select 'res5', public.submit_practice(t.ref('att5')::uuid)::text;
select t.ok('hidden results: no marks, no answers returned', position('score_pct' in t.ref('res5')) = 0 and position('review' in t.ref('res5')) = 0 and (t.ref('res5')::jsonb->>'results_hidden')::boolean);
select t.ok('hidden results are also hidden in history', (select bool_and(r->'score_pct' = 'null'::jsonb or r->'score_pct' is null) from jsonb_array_elements(public.my_practice_history()) r where r->>'id' = t.ref('att5')));
select t.act_as(t.adm());
update public.practice_settings set show_results = true, show_answers = false where course_id = 'c1000000-0000-0000-0000-000000000001';
select t.act_as(t.a());
insert into t.refs select 'att6', public.start_practice('c1000000-0000-0000-0000-000000000001', 1)->>'id';
insert into t.refs select 'res6', public.submit_practice(t.ref('att6')::uuid)::text;
select t.ok('answers hidden: score shown but no review/answers', position('score_pct' in t.ref('res6')) > 0 and position('review' in t.ref('res6')) = 0 and position('Because' in t.ref('res6')) = 0);
select t.act_as(t.adm());
update public.practice_settings set show_answers = true, show_explanations = false where course_id = 'c1000000-0000-0000-0000-000000000001';
select t.act_as(t.a());
insert into t.refs select 'att7', public.start_practice('c1000000-0000-0000-0000-000000000001', 1)->>'id';
insert into t.refs select 'res7', public.submit_practice(t.ref('att7')::uuid)::text;
select t.ok('explanations hidden: review present without explanation text', position('review' in t.ref('res7')) > 0 and position('Because' in t.ref('res7')) = 0);
select t.act_as(t.adm());
update public.practice_settings set enabled = false where course_id = 'c1000000-0000-0000-0000-000000000001';
select t.act_as(t.a());
select t.expect_error('disabled practice cannot be started', $$select public.start_practice('c1000000-0000-0000-0000-000000000001')$$, '55000');
-- settings changes do not alter attempts already started (snapshot)
select t.act_super();
select t.ok('attempts keep a snapshot of the rules used', (select bool_and(pass_mark = 50 and duration_minutes > 0) from public.practice_attempts));
-- unpublished question is never served and archived one disappears from catalog counts
select t.act_as(t.adm());
select t.ok('admin archives a published question', public.admin_set_question_status(array[t.ref('q2')::uuid], 'archived') = 1);
update public.practice_settings set enabled = true where course_id = 'c1000000-0000-0000-0000-000000000001';
select t.act_as(t.a());
select t.ok('archived question disappears from the catalog count', (public.practice_catalog()->0->>'question_count')::int = 3);
-- deletion rules
select t.act_as(t.adm());
select t.expect_error('a question used in attempts cannot be deleted (archive instead)', format($$select public.admin_delete_question(%L)$$, t.ref('q1')), '23503');
select public.admin_delete_question(t.ref('qdraft')::uuid);
select t.ok('an unused question can be deleted (options cascade)', (select count(*) = 0 from public.questions where id = t.ref('qdraft')::uuid) and (select count(*) = 0 from public.question_options where question_id = t.ref('qdraft')::uuid));
select t.expect_error('deleting a course that has questions is blocked', $$delete from public.courses where id = 'c1000000-0000-0000-0000-000000000001'$$, '23503');

-- ===== HISTORICAL SNAPSHOT: later edits / archiving / option changes never alter past attempts ====================
select t.act_super();
update public.practice_attempts set status = 'submitted', total = 0, correct = 0, score_pct = 0, passed = false, submitted_at = now() where status = 'in_progress';
update public.practice_settings set enabled = true, max_questions = 50, max_attempts = null, allow_difficulty_choice = true, show_results = true, show_answers = true, show_explanations = true, pass_mark = 50 where course_id = 'c1000000-0000-0000-0000-000000000001';
update public.practice_settings set enabled = true, max_attempts = null, show_results = true, show_answers = true, show_explanations = true where course_id is null;
select t.act_as(t.adm());
insert into t.refs select 'snq1', public.admin_save_question(t.mcq('Snapshot question alpha','c1000000-0000-0000-0000-000000000001','published','easy'))::text;
insert into t.refs select 'snq2', public.admin_save_question(t.mcq('Snapshot question beta','c1000000-0000-0000-0000-000000000001','published','hard'))::text;
select t.act_as(t.a());
-- attempt S1 (will be submitted BEFORE any edit); topic filter so it contains only the two snapshot questions would not work (same topic), so use all eligible
insert into t.refs select 'S1', (public.start_practice('c1000000-0000-0000-0000-000000000001', 50)->>'id');
select t.act_super();
select t.ok('S1 stored a full snapshot for every question', (select count(*) > 0 and bool_and(snapshot ? 'question_text' and snapshot ? 'explanation' and snapshot ? 'difficulty' and snapshot ? 'topic' and jsonb_array_length(snapshot->'options') >= 2) from public.practice_attempt_questions where attempt_id = t.ref('S1')::uuid));
select t.act_as(t.a());
select t.act_super();
select t.ok('snapshot contains exactly one correct option per question', (select bool_and((select count(*) from jsonb_array_elements(snapshot->'options') o where (o->>'is_correct')::boolean) = 1) from public.practice_attempt_questions where attempt_id = t.ref('S1')::uuid));
select t.act_as(t.a());
-- answer alpha correctly, beta wrongly, leave the rest; submit
select public.save_practice_answer(t.ref('S1')::uuid, t.ref('snq1')::uuid, t.opt(t.ref('S1')::uuid, 'Snapshot question alpha', true));
select public.save_practice_answer(t.ref('S1')::uuid, t.ref('snq2')::uuid, t.opt(t.ref('S1')::uuid, 'Snapshot question beta', false));
insert into t.refs select 'S1res', public.submit_practice(t.ref('S1')::uuid)::text;
-- attempt S2 (open / in progress while the admin edits)
insert into t.refs select 'S2', (public.start_practice('c1000000-0000-0000-0000-000000000001', 50)->>'id');
insert into t.refs select 'S2view', (public.get_practice_attempt(t.ref('S2')::uuid)->'questions')::text;
select t.act_super();
insert into t.refs select 'S2right', (select o->>'id' from public.practice_attempt_questions pq, jsonb_array_elements(pq.snapshot->'options') o
  where pq.attempt_id = t.ref('S2')::uuid and pq.question_id = t.ref('snq1')::uuid and (o->>'is_correct')::boolean);
-- ADMIN EDITS EVERYTHING: text, explanation, difficulty, topic, all options (new labels, correct answer moved, old options deleted), then archives
select t.act_as(t.adm());
select public.admin_save_question(jsonb_build_object('id', t.ref('snq1'), 'question_type','mcq','question_text','EDITED alpha text','explanation','EDITED EXPLANATION','difficulty','hard','topic','EDITED TOPIC',
  'course_id','c1000000-0000-0000-0000-000000000001','status','published',
  'options', jsonb_build_array(jsonb_build_object('label','New A','is_correct',true), jsonb_build_object('label','New B','is_correct',false))));
select public.admin_save_question(jsonb_build_object('id', t.ref('snq2'), 'question_type','mcq','question_text','EDITED beta text','explanation','EDITED EXPLANATION','difficulty','easy','topic','EDITED TOPIC',
  'course_id','c1000000-0000-0000-0000-000000000001','status','published',
  'options', jsonb_build_array(jsonb_build_object('label','Other X','is_correct',false), jsonb_build_object('label','Other Y','is_correct',true))));
select t.ok('admin edit really changed the live question', (select question_text = 'EDITED alpha text' from public.questions where id = t.ref('snq1')::uuid) and not exists (select 1 from public.question_options where label = 'Right' and question_id = t.ref('snq1')::uuid));
select public.admin_set_question_status(array[t.ref('snq1')::uuid, t.ref('snq2')::uuid], 'archived');
select t.act_as(t.a());
-- S1 (submitted before the edit): review identical, score unchanged
select t.ok('S1 review is byte-for-byte unchanged after edit + archive', (public.get_practice_attempt(t.ref('S1')::uuid)->'review') = (t.ref('S1res')::jsonb->'review'));
select t.ok('S1 score and result unchanged', (public.get_practice_attempt(t.ref('S1')::uuid)->>'score_pct') = (t.ref('S1res')::jsonb->>'score_pct') and (public.get_practice_attempt(t.ref('S1')::uuid)->>'correct') = (t.ref('S1res')::jsonb->>'correct'));
select t.ok('S1 review still shows the ORIGINAL text, explanation and options', position('Snapshot question alpha' in public.get_practice_attempt(t.ref('S1')::uuid)::text) > 0 and position('EDITED' in public.get_practice_attempt(t.ref('S1')::uuid)::text) = 0 and position('Because Snapshot question alpha' in public.get_practice_attempt(t.ref('S1')::uuid)::text) > 0 and position('New A' in public.get_practice_attempt(t.ref('S1')::uuid)::text) = 0);
select t.ok('S1 still marks the originally correct option as correct', exists (select 1 from jsonb_array_elements(public.get_practice_attempt(t.ref('S1')::uuid)->'review') q, jsonb_array_elements(q->'options') o where q->>'text' = 'Snapshot question alpha' and o->>'label' = 'Right' and (o->>'is_correct')::boolean));
-- S2 (open during the edit): question view unchanged, original option ids still saveable, marking uses the snapshot
select t.ok('in-progress S2 shows the original questions after edit', (public.get_practice_attempt(t.ref('S2')::uuid)->'questions')::text = t.ref('S2view') and position('EDITED' in t.ref('S2view')) = 0);
select t.ok('in-progress view still hides correct answers', position('is_correct' in public.get_practice_attempt(t.ref('S2')::uuid)::text) = 0 and position('Because' in public.get_practice_attempt(t.ref('S2')::uuid)::text) = 0);
select t.ok('answering with an ORIGINAL option (since deleted from the live question) is accepted', (public.save_practice_answer(t.ref('S2')::uuid, t.ref('snq1')::uuid, t.ref('S2right')::uuid)->>'ok')::boolean);
insert into t.refs select 'S2res', public.submit_practice(t.ref('S2')::uuid)::text;
select t.ok('S2 is marked against the ORIGINAL correct answer', exists (select 1 from jsonb_array_elements(t.ref('S2res')::jsonb->'review') q where q->>'text' = 'Snapshot question alpha' and (q->>'is_correct')::boolean));
select t.ok('S2 review shows original explanation, not the edited one', position('EDITED' in t.ref('S2res')) = 0 and position('Because Snapshot question alpha' in t.ref('S2res')) > 0);
-- history list still fine
select t.ok('history still lists both attempts', (select count(*) from jsonb_array_elements(public.my_practice_history()) h where h->>'id' in (t.ref('S1'), t.ref('S2'))) = 2);
-- NEW attempts after the edit capture the NEW content; later edits again do not alter them
select t.act_as(t.adm());
insert into t.refs select 'snq3', public.admin_save_question(t.mcq('Brand new gamma','c1000000-0000-0000-0000-000000000001','published','medium'))::text;
select public.admin_set_question_status((select array_agg(id) from public.questions where course_id = 'c1000000-0000-0000-0000-000000000001' and id <> t.ref('snq3')::uuid and status = 'published'), 'archived');
select t.act_as(t.a());
insert into t.refs select 'S3', (public.start_practice('c1000000-0000-0000-0000-000000000001', 50)->>'id');
select t.act_super();
select t.ok('S3 holds only the new question with its snapshot', (select count(*) = 1 and bool_and(snapshot->>'question_text' = 'Brand new gamma' and snapshot->>'difficulty' = 'medium' and snapshot->>'topic' = 'Topic X') from public.practice_attempt_questions where attempt_id = t.ref('S3')::uuid));
select t.act_as(t.adm());
select public.admin_save_question(jsonb_build_object('id', t.ref('snq3'), 'question_type','mcq','question_text','Gamma rewritten','explanation','changed','difficulty','hard','topic','changed',
  'course_id','c1000000-0000-0000-0000-000000000001','status','published','options', jsonb_build_array(jsonb_build_object('label','p','is_correct',true), jsonb_build_object('label','q','is_correct',false))));
select t.act_as(t.a());
select t.ok('S3 unchanged after a later edit', position('Brand new gamma' in public.get_practice_attempt(t.ref('S3')::uuid)::text) > 0 and position('Gamma rewritten' in public.get_practice_attempt(t.ref('S3')::uuid)::text) = 0);
select t.act_super();
select t.ok('snapshot column is mandatory (cannot be null)', (select is_nullable = 'NO' from information_schema.columns where table_name = 'practice_attempt_questions' and column_name = 'snapshot'));
select t.act_as(t.a());
select t.ok('student still sees zero rows of attempt questions directly (snapshot answer key stays private)', (select count(*) from public.practice_attempt_questions) = 0 and (select count(*) from public.practice_attempts) = 0);
select t.act_super();
-- deactivated student
select t.act_as(t.f());
select t.expect_error('deactivated student cannot start practice', $$select public.start_practice('c1000000-0000-0000-0000-000000000001')$$, '42501');
select t.expect_error('deactivated student cannot see the catalog', 'select public.practice_catalog()', '42501');
-- regression: Phase 7 objects untouched
select t.act_super();
select t.ok('regression: books/kind columns still present', exists (select 1 from information_schema.columns where table_name='books' and column_name='kind'));

select 'TOTAL', count(*) filter (where passed), count(*) filter (where not passed) from t.results;
select n, name, detail from t.results where not passed order by n;
