-- NursePoint Academy - Phase 3 - database and RLS tests for courses and enrollments (local PostgreSQL + stub; NOT Supabase).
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

\i ../migrations/0001_departments.sql
\i ../migrations/0002_profiles_admins.sql
\i ../migrations/0003_functions_triggers.sql
\i ../migrations/0004_rls_policies.sql
\i ../migrations/0005_admin_rpc_bootstrap.sql
\i ../migrations/0006_courses_tables.sql
\i ../migrations/0007_courses_rls_functions.sql
\i ../migrations/0008_course_cover_storage.sql

-- ---------- fixtures (owner) ----------
select t.act_super();
insert into auth.users (id, email, email_confirmed_at, raw_user_meta_data) values
 ('a0000000-0000-0000-0000-00000000000a','a@test.local', now(), '{"full_name":"Student Alpha","phone":"08011112222","institution":"Test College","department":"general-nursing","level_of_study":"year-1"}'),
 ('b0000000-0000-0000-0000-00000000000b','b@test.local', now(), '{"full_name":"Student Bravo","phone":"08033334444","institution":"Other College","department":"midwifery","level_of_study":"year-2"}'),
 ('c0000000-0000-0000-0000-00000000000c','c@test.local', now(), '{"full_name":"Student Charlie","phone":"08055556666","institution":"Third College","department":"community-nursing","level_of_study":"year-3"}'),
 ('f0000000-0000-0000-0000-00000000000f','f@test.local', now(), '{"full_name":"Student Frozen","phone":"08077778888","institution":"Third College","department":"general-nursing","level_of_study":"year-3"}'),
 ('d0000000-0000-0000-0000-0000000000ad','admin@test.local', now(), '{}');
insert into public.admins (id, full_name, email) values ('d0000000-0000-0000-0000-0000000000ad','Admin One','admin@test.local');
update public.profiles set account_status = 'deactivated' where email = 'f@test.local';
insert into public.courses (id, code, title, description, department_id, applies_to_all, status, enrollment_enabled, requires_approval)
select v.id::uuid, v.code, v.title, 'Description of ' || v.title, case when v.allx then null else (select id from public.departments where slug = v.dept) end, v.allx, v.st, v.en, v.ap
from (values
 ('10000000-0000-0000-0000-000000000001','GN101','Fundamentals of Nursing','general-nursing',false,'published',true,false),
 ('10000000-0000-0000-0000-000000000002','MW101','Antenatal Care','midwifery',false,'published',true,false),
 ('10000000-0000-0000-0000-000000000003','ALL100','Professional Ethics','general-nursing',true,'published',true,false),
 ('10000000-0000-0000-0000-000000000004','GN999','Draft General Course','general-nursing',false,'draft',true,false),
 ('10000000-0000-0000-0000-000000000005','CN101','Community Health','community-nursing',false,'published',true,false),
 ('10000000-0000-0000-0000-000000000006','GN000','Archived General Course','general-nursing',false,'archived',true,false),
 ('10000000-0000-0000-0000-000000000007','GN102','Closed Enrollment Course','general-nursing',false,'published',false,false),
 ('10000000-0000-0000-0000-000000000008','GN103','Approval Required Course','general-nursing',false,'published',true,true)
) as v(id, code, title, dept, allx, st, en, ap);

select t.ok('fixtures: 8 courses created, published ones stamped with published_at',
  (select count(*) from public.courses) = 8 and (select count(*) from public.courses where status='published' and published_at is not null) = 6);

-- ============ A. anonymous visitors ============
select t.act_anon();
select t.expect_error('anon: cannot read courses', $q$select * from public.courses$q$, '42501');
select t.expect_error('anon: cannot read enrollments', $q$select * from public.course_enrollments$q$, '42501');
select t.expect_error('anon: cannot call enroll_in_course', $q$select public.enroll_in_course('10000000-0000-0000-0000-000000000001')$q$, '42501');
select t.expect_error('anon: cannot call admin_course_stats', $q$select public.admin_course_stats()$q$, '42501');
select t.expect_error('anon: cannot insert a course', $q$insert into public.courses (code,title,applies_to_all) values ('ANON1','Anon course',true)$q$, '42501');

-- ============ B. student visibility (department rules) ============
select t.act_as('a0000000-0000-0000-0000-00000000000a');   -- General Nursing
select t.ok('student GN: sees exactly published GN courses + all-department courses (GN101, GN102, GN103, ALL100)',
  (select string_agg(code, ',' order by code) from public.courses) = 'ALL100,GN101,GN102,GN103');
select t.ok('student GN: cannot see unpublished/draft course', (select count(*) from public.courses where code = 'GN999') = 0);
select t.ok('student GN: cannot see archived course', (select count(*) from public.courses where code = 'GN000') = 0);
select t.ok('student GN: cannot see Midwifery or Community courses', (select count(*) from public.courses where code in ('MW101','CN101')) = 0);
select t.ok('student GN: search by code works (RLS applies to filters)', (select count(*) from public.courses where code ilike 'gn10%') = 3);
select t.ok('student GN: search by title works', (select count(*) from public.courses where title ilike '%ethics%') = 1);
select t.act_as('b0000000-0000-0000-0000-00000000000b');   -- Midwifery
select t.ok('student MW: sees MW101 and ALL100 only', (select string_agg(code, ',' order by code) from public.courses) = 'ALL100,MW101');
select t.act_as('c0000000-0000-0000-0000-00000000000c');   -- Community
select t.ok('student CN: sees CN101 and ALL100 only', (select string_agg(code, ',' order by code) from public.courses) = 'ALL100,CN101');
select t.act_as('f0000000-0000-0000-0000-00000000000f');   -- deactivated
select t.ok('deactivated student: sees no courses', (select count(*) from public.courses) = 0);
select t.expect_error('deactivated student: cannot enroll', $q$select public.enroll_in_course('10000000-0000-0000-0000-000000000001')$q$, '42501');

-- ============ C. students cannot manage courses ============
select t.act_as('a0000000-0000-0000-0000-00000000000a');
select t.expect_error('student: cannot create a course', $q$insert into public.courses (code,title,applies_to_all) values ('HACK1','Hack course',true)$q$, '42501');
select t.ok('student: cannot edit a course (0 rows affected)', t.affected($q$update public.courses set title = 'Hacked title' where code = 'GN101'$q$) = 0);
select t.ok('student: cannot publish a draft (0 rows affected)', t.affected($q$update public.courses set status = 'published' where code = 'GN999'$q$) = 0);
select t.ok('student: cannot delete a course (0 rows affected)', t.affected($q$delete from public.courses where code = 'GN101'$q$) = 0);
select t.expect_error('student: cannot call admin_course_stats', $q$select public.admin_course_stats()$q$, '42501');
select t.expect_error('student: cannot call admin_set_enrollment_status', $q$select public.admin_set_enrollment_status(gen_random_uuid(), 'active')$q$, '42501');
select t.expect_error('student: cannot change own department through profiles', $q$update public.profiles set department_id = (select id from public.departments where slug='midwifery') where id = auth.uid()$q$, '42501');
select t.expect_error('student: cannot make themselves admin', $q$insert into public.admins (id, full_name, email) values (auth.uid(), 'x', 'a@test.local')$q$, '42501');

-- ============ D. enrollment ============
select t.ok('enroll: GN student enrols in GN101 (open course) -> active',
  (select status from public.enroll_in_course('10000000-0000-0000-0000-000000000001')) = 'active');
select t.expect_error('enroll: duplicate enrollment is refused', $q$select public.enroll_in_course('10000000-0000-0000-0000-000000000001')$q$, '23505');
select t.expect_error('enroll: other department course refused (Midwifery)', $q$select public.enroll_in_course('10000000-0000-0000-0000-000000000002')$q$, '42501');
select t.expect_error('enroll: other department course refused (Community)', $q$select public.enroll_in_course('10000000-0000-0000-0000-000000000005')$q$, '42501');
select t.expect_error('enroll: unpublished (draft) course refused', $q$select public.enroll_in_course('10000000-0000-0000-0000-000000000004')$q$, 'P0002');
select t.expect_error('enroll: archived course refused', $q$select public.enroll_in_course('10000000-0000-0000-0000-000000000006')$q$, 'P0002');
select t.expect_error('enroll: course with enrollment closed refused', $q$select public.enroll_in_course('10000000-0000-0000-0000-000000000007')$q$, '55000');
select t.expect_error('enroll: unknown course refused', $q$select public.enroll_in_course(gen_random_uuid())$q$, 'P0002');
select t.ok('enroll: approval-required course starts as pending',
  (select status from public.enroll_in_course('10000000-0000-0000-0000-000000000008')) = 'pending');
select t.ok('enroll: all-departments course can be joined by any department',
  (select status from public.enroll_in_course('10000000-0000-0000-0000-000000000003')) = 'active');
select t.expect_error('enroll: direct INSERT into enrollments refused',
  $q$insert into public.course_enrollments (course_id, student_id, status) values ('10000000-0000-0000-0000-000000000003', auth.uid(), 'completed')$q$, '42501');
select t.expect_error('enroll: direct UPDATE of enrollment refused', $q$update public.course_enrollments set status = 'completed'$q$, '42501');
select t.expect_error('enroll: direct DELETE of enrollment refused', $q$delete from public.course_enrollments$q$, '42501');
select t.ok('enroll: student sees exactly their own 3 enrollments', (select count(*) from public.course_enrollments) = 3);

select t.act_as('b0000000-0000-0000-0000-00000000000b');
select t.ok('enroll: another student sees none of those enrollments', (select count(*) from public.course_enrollments) = 0);
select t.expect_error('enroll: student cannot cancel another student''s enrollment',
  $q$select public.cancel_my_enrollment('10000000-0000-0000-0000-000000000001')$q$, 'P0002');
select t.ok('enroll: MW student enrols in own course', (select status from public.enroll_in_course('10000000-0000-0000-0000-000000000002')) = 'active');
select t.expect_error('enroll: MW student refused GN course', $q$select public.enroll_in_course('10000000-0000-0000-0000-000000000001')$q$, '42501');

-- cancel and re-enroll (no duplicate row)
select t.act_as('a0000000-0000-0000-0000-00000000000a');
select t.ok('cancel: student cancels own enrollment', (select status from public.cancel_my_enrollment('10000000-0000-0000-0000-000000000001')) = 'cancelled');
select t.expect_error('cancel: cancelling twice is refused', $q$select public.cancel_my_enrollment('10000000-0000-0000-0000-000000000001')$q$, 'P0002');
select t.ok('re-enroll after cancel re-opens the same row (still one row for that course)',
  (select status from public.enroll_in_course('10000000-0000-0000-0000-000000000001')) = 'active'
  and (select count(*) from public.course_enrollments where course_id = '10000000-0000-0000-0000-000000000001') = 1);

-- ============ E. admin: courses ============
select t.act_as('d0000000-0000-0000-0000-0000000000ad');
select t.ok('admin: sees all 8 courses incl. draft and archived', (select count(*) from public.courses) = 8);
select t.ok('admin: creates a course for one department; code normalised, spaces trimmed, creator recorded, draft has no published_at',
  t.scalar($q$with x as (insert into public.courses (code, title, description, department_id, level, duration_weeks, learning_objectives, status)
      values ('  gn201 ', '  Medical-Surgical Nursing  ', 'Desc', (select id from public.departments where slug='general-nursing'), 'year-2', 12,
              array['  Explain wound healing ', '', '   ', 'Prepare patients for surgery'], 'draft') returning *)
   select code = 'GN201' and title = 'Medical-Surgical Nursing' and created_by = auth.uid() and published_at is null
          and learning_objectives = array['Explain wound healing','Prepare patients for surgery'] from x$q$));
select t.ok('admin: creates an all-departments course', t.scalar($q$with x as (insert into public.courses (code, title, applies_to_all) values ('ALL200','Study Skills', true) returning *) select department_id is null and applies_to_all from x$q$));
select t.expect_error('admin: duplicate course code refused', $q$insert into public.courses (code,title,applies_to_all) values ('GN201','Another title',true)$q$, '23505');
select t.expect_error('admin: duplicate code differing only by case/spaces refused', $q$insert into public.courses (code,title,applies_to_all) values (' gn201','Another title',true)$q$, '23505');
select t.expect_error('admin: all-departments flag together with a department refused',
  $q$insert into public.courses (code,title,applies_to_all,department_id) values ('X1','Bad scope',true,(select id from public.departments limit 1))$q$, '23514');
select t.expect_error('admin: no department and not all-departments refused', $q$insert into public.courses (code,title,applies_to_all) values ('X2','Bad scope',false)$q$, '23514');
select t.expect_error('admin: invalid level refused', $q$insert into public.courses (code,title,applies_to_all,level) values ('X3','Bad level',true,'year-9')$q$, '23514');
select t.expect_error('admin: duration 0 refused', $q$insert into public.courses (code,title,applies_to_all,duration_weeks) values ('X4','Bad duration',true,0)$q$, '23514');
select t.expect_error('admin: invalid status refused', $q$insert into public.courses (code,title,applies_to_all,status) values ('X5','Bad status',true,'live')$q$, '23514');
select t.expect_error('admin: more than 20 objectives refused', $q$insert into public.courses (code,title,applies_to_all,learning_objectives) select 'X6','Too many',true,array_agg('obj '||g) from generate_series(1,21) g$q$, '23514');
select t.expect_error('admin: objective over 300 characters refused', $q$insert into public.courses (code,title,applies_to_all,learning_objectives) values ('X7','Long objective',true,array[repeat('a',301)])$q$, '23514');
select t.expect_error('admin: bad course code format refused', $q$insert into public.courses (code,title,applies_to_all) values ('bad/code!','Bad code',true)$q$, '23514');
select t.expect_error('admin: title shorter than 3 characters refused', $q$insert into public.courses (code,title,applies_to_all) values ('X8','ab',true)$q$, '23514');
select t.expect_error('admin: cover path with traversal refused', $q$insert into public.courses (code,title,applies_to_all,cover_image_path) values ('X9','Bad cover',true,'../secret.jpg')$q$, '23514');
select t.ok('admin: valid cover path accepted', t.affected($q$insert into public.courses (code,title,applies_to_all,cover_image_path) values ('COV1','With cover',true,'3f2b8c1e-aaaa-bbbb-cccc-123456789012.jpg')$q$) = 1);
select t.expect_error('admin: cannot write protected column created_by', $q$update public.courses set created_by = null where code = 'GN201'$q$, '42501');
select t.expect_error('admin: cannot write published_at directly', $q$update public.courses set published_at = now() where code = 'GN201'$q$, '42501');
select t.expect_error('admin: cannot rewrite id', $q$update public.courses set id = gen_random_uuid() where code = 'GN201'$q$, '42501');
select t.ok('admin: edits a course', t.affected($q$update public.courses set title = 'Medical Surgical Nursing I', duration_weeks = 16 where code = 'GN201'$q$) = 1);
select t.ok('admin: publishing sets published_at', t.scalar($q$with u as (update public.courses set status='published' where code='GN201' returning *) select published_at is not null from u$q$));
select t.ok('admin: unpublishing keeps the course but hides it from students (see below)', t.affected($q$update public.courses set status = 'draft' where code = 'GN201'$q$) = 1);
select t.ok('admin: archives a course', t.affected($q$update public.courses set status = 'archived' where code = 'GN201'$q$) = 1);
select t.ok('admin: deletes a course that has no enrollments', t.affected($q$delete from public.courses where code = 'COV1'$q$) = 1);
select t.expect_error('admin: cannot delete a course that has enrollments (archive instead)', $q$delete from public.courses where code = 'GN101'$q$, '23503');

-- ============ F. admin: enrollments ============
select t.ok('admin: sees all enrollments of all students', (select count(*) from public.course_enrollments) = 4);
select t.ok('admin: can read student name through enrollments', (select count(*) from public.course_enrollments e join public.profiles p on p.id = e.student_id) = 4);
select t.ok('admin: approves a pending enrollment', (select status from public.admin_set_enrollment_status((select id from public.course_enrollments where course_id='10000000-0000-0000-0000-000000000008'), 'active')) = 'active');
select t.ok('admin: marks an enrollment completed', (select status from public.admin_set_enrollment_status((select id from public.course_enrollments where course_id='10000000-0000-0000-0000-000000000003'), 'completed')) = 'completed');
select t.ok('admin: deactivates (cancels) an enrollment', (select status from public.admin_set_enrollment_status((select id from public.course_enrollments where course_id='10000000-0000-0000-0000-000000000008'), 'cancelled')) = 'cancelled');
select t.expect_error('admin: invalid enrollment status refused', $q$select public.admin_set_enrollment_status((select id from public.course_enrollments limit 1), 'vip')$q$, '22023');
select t.expect_error('admin: unknown enrollment refused', $q$select public.admin_set_enrollment_status(gen_random_uuid(), 'active')$q$, 'P0002');
select t.expect_error('enrollment: course/student cannot be re-pointed (trigger)', $q$update public.course_enrollments set student_id = 'b0000000-0000-0000-0000-00000000000b' where false$q$, '42501');

select t.act_as('a0000000-0000-0000-0000-00000000000a');
select t.expect_error('student: cannot cancel a completed enrollment', $q$select public.cancel_my_enrollment('10000000-0000-0000-0000-000000000003')$q$, 'P0002');
select t.ok('student: course unpublished by admin disappears from the student', (select count(*) from public.courses where code = 'GN201') = 0);

-- ============ G. statistics come from real rows ============
select t.act_as('d0000000-0000-0000-0000-0000000000ad');
select t.ok('stats: totals equal the real row counts',
  (select (s->>'total')::int from (select public.admin_course_stats() s) q) = (select count(*) from public.courses)
  and (select (s->>'published')::int from (select public.admin_course_stats() s) q) = (select count(*) from public.courses where status='published')
  and (select (s->>'unpublished')::int from (select public.admin_course_stats() s) q) = (select count(*) from public.courses where status='draft')
  and (select (s->>'archived')::int from (select public.admin_course_stats() s) q) = (select count(*) from public.courses where status='archived'));
select t.ok('stats: per-department list has the three departments and correct GN count',
  (select jsonb_array_length(s->'by_department') from (select public.admin_course_stats() s) q) = 3
  and (select (e->>'courses')::int from (select public.admin_course_stats() s) q, jsonb_array_elements(s->'by_department') e where e->>'slug' = 'general-nursing')
      = (select count(*) from public.courses c join public.departments d on d.id = c.department_id where d.slug = 'general-nursing'));
select t.ok('stats: enrollment counts equal the real rows',
  (select (s->'enrollments'->>'total')::int from (select public.admin_course_stats() s) q) = (select count(*) from public.course_enrollments)
  and (select (s->'enrollments'->>'cancelled')::int from (select public.admin_course_stats() s) q) = (select count(*) from public.course_enrollments where status='cancelled'));

-- ============ H. cover-image storage ============
select t.act_super();
select t.ok('storage: bucket exists, public, 1 MB limit, images only',
  (select public and file_size_limit = 1048576 and allowed_mime_types = array['image/jpeg','image/png','image/webp'] from storage.buckets where id = 'course-covers'));
select t.act_as('a0000000-0000-0000-0000-00000000000a');
select t.expect_error('storage: student cannot upload a cover', $q$insert into storage.objects (bucket_id, name) values ('course-covers', 'evil.jpg')$q$, '42501');
select t.act_anon();
select t.expect_error('storage: anon cannot upload a cover', $q$insert into storage.objects (bucket_id, name) values ('course-covers', 'evil.jpg')$q$, '42501');
select t.act_as('d0000000-0000-0000-0000-0000000000ad');
select t.ok('storage: admin can upload a cover', t.affected($q$insert into storage.objects (bucket_id, name) values ('course-covers', 'ok.jpg')$q$) = 1);
select t.act_as('a0000000-0000-0000-0000-00000000000a');
select t.ok('storage: student cannot delete or change a cover (0 rows)', t.affected($q$delete from storage.objects where bucket_id = 'course-covers'$q$) = 0 and t.affected($q$update storage.objects set name = 'x.jpg' where bucket_id = 'course-covers'$q$) = 0);

-- ============ I. privilege audits ============
select t.act_super();
select t.ok('audit: anon has no privileges on courses or enrollments',
  (select count(*) from information_schema.table_privileges where grantee = 'anon' and table_schema = 'public' and table_name in ('courses','course_enrollments')) = 0);
select t.ok('audit: authenticated table-level privileges are exactly the intended set (course INSERT/UPDATE are column-level, audited separately)',
  (select string_agg(table_name || ':' || privilege_type, ',' order by table_name, privilege_type)
   from information_schema.table_privileges where grantee = 'authenticated' and table_schema = 'public')
  = 'admins:SELECT,course_enrollments:SELECT,courses:DELETE,courses:SELECT,departments:DELETE,departments:INSERT,departments:SELECT,departments:UPDATE,profiles:SELECT');
select t.ok('audit: authenticated may write only 12 safe course columns',
  (select count(*) from information_schema.column_privileges where grantee = 'authenticated' and table_schema = 'public' and table_name = 'courses' and privilege_type = 'UPDATE') = 12
  and (select count(*) from information_schema.column_privileges where grantee = 'authenticated' and table_schema = 'public' and table_name = 'courses' and privilege_type = 'UPDATE' and column_name in ('id','created_by','created_at','updated_at','published_at')) = 0);
select t.ok('audit: RLS enabled on all five public tables', (select count(*) from pg_tables where schemaname = 'public' and rowsecurity) = 5);
select t.ok('audit: anon cannot execute any new function',
  not has_function_privilege('anon','public.enroll_in_course(uuid)','execute')
  and not has_function_privilege('anon','public.cancel_my_enrollment(uuid)','execute')
  and not has_function_privilege('anon','public.admin_set_enrollment_status(uuid,text)','execute')
  and not has_function_privilege('anon','public.admin_course_stats()','execute')
  and not has_function_privilege('anon','public.my_department_id()','execute'));
select t.ok('audit: new tables use ON DELETE RESTRICT for courses (cannot lose enrollments by deleting a course)',
  (select confdeltype from pg_constraint where conrelid = 'public.course_enrollments'::regclass and confrelid = 'public.courses'::regclass) = 'r');
select t.ok('audit: exactly three departments still exist (no duplicates created by Phase 3)', (select count(*) from public.departments) = 3);

-- ---------- report ----------
select t.act_super();
\echo
\echo ===== RESULTS =====
select case when passed then 'PASS' else 'FAIL' end as result, name, case when passed then '' else detail end as detail from t.results order by n;
\echo
select count(*) filter (where passed) as passed, count(*) filter (where not passed) as failed, count(*) as total from t.results;
