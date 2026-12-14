-- NursePoint Academy - Phase 2 - database and RLS tests (run on a local PostgreSQL with local_supabase_stub.sql).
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

\i ../migrations/0001_departments.sql
\i ../migrations/0002_profiles_admins.sql
\i ../migrations/0003_functions_triggers.sql
\i ../migrations/0004_rls_policies.sql
\i ../migrations/0005_admin_rpc_bootstrap.sql

-- ---------- fixtures: created as the database owner, the way Supabase Auth creates users ----------
select t.act_super();
insert into auth.users (id, email, email_confirmed_at, raw_user_meta_data) values
 ('a0000000-0000-0000-0000-00000000000a','a@test.local', now(), '{"full_name":"Student Alpha","phone":"08011112222","institution":"Test College","department":"general-nursing","level_of_study":"year-1"}'),
 ('b0000000-0000-0000-0000-00000000000b','b@test.local', now(), '{"full_name":"Student Bravo","phone":"08033334444","institution":"Other College","department":"midwifery","level_of_study":"year-2"}'),
 ('d0000000-0000-0000-0000-0000000000ad','admin@test.local', now(), '{}'),
 ('e0000000-0000-0000-0000-0000000000e1','unconfirmed@test.local', null, '{}');

-- 1. departments seed
select t.ok('departments: exactly three seeded', (select count(*) from public.departments) = 3);
select t.ok('departments: slugs are general-nursing, community-nursing, midwifery',
  (select string_agg(slug, ',' order by slug) from public.departments) = 'community-nursing,general-nursing,midwifery');

-- 2. sign-up trigger
select t.ok('signup: valid sign-up creates a profile with matching department',
  (select d.slug from public.profiles p join public.departments d on d.id = p.department_id where p.id = 'a0000000-0000-0000-0000-00000000000a') = 'general-nursing');
select t.ok('signup: profile defaults to account_status active',
  (select account_status from public.profiles where id = 'a0000000-0000-0000-0000-00000000000a') = 'active');
select t.ok('signup: profile email copied from auth user',
  (select email from public.profiles where id = 'a0000000-0000-0000-0000-00000000000a') = 'a@test.local');
select t.ok('signup: account without student metadata gets no student profile',
  (select count(*) from public.profiles where id = 'd0000000-0000-0000-0000-0000000000ad') = 0);
select t.expect_error('signup: invalid/tampered department is rejected',
  $q$insert into auth.users(email, raw_user_meta_data) values ('x1@test.local','{"full_name":"Bad Dept","phone":"08011112222","institution":"X College","department":"hacking","level_of_study":"year-1"}')$q$, '22023');
select t.expect_error('signup: missing department is rejected',
  $q$insert into auth.users(email, raw_user_meta_data) values ('x2@test.local','{"full_name":"No Dept","phone":"08011112222","institution":"X College","level_of_study":"year-1"}')$q$, '22023');
select t.expect_error('signup: department given as a UUID instead of a slug is rejected',
  $q$insert into auth.users(email, raw_user_meta_data) select 'x3@test.local', jsonb_build_object('full_name','Uuid Dept','phone','08011112222','institution','X College','department', id::text,'level_of_study','year-1') from public.departments limit 1$q$, '22023');
select t.expect_error('signup: invalid level_of_study is rejected',
  $q$insert into auth.users(email, raw_user_meta_data) values ('x4@test.local','{"full_name":"Bad Level","phone":"08011112222","institution":"X College","department":"midwifery","level_of_study":"god"}')$q$, '23514');
select t.expect_error('signup: invalid phone is rejected',
  $q$insert into auth.users(email, raw_user_meta_data) values ('x5@test.local','{"full_name":"Bad Phone","phone":"abc","institution":"X College","department":"midwifery","level_of_study":"year-1"}')$q$, '23514');
select t.expect_error('signup: missing full name is rejected',
  $q$insert into auth.users(email, raw_user_meta_data) values ('x6@test.local','{"phone":"08011112222","institution":"X College","department":"midwifery","level_of_study":"year-1"}')$q$, '23502');
select t.expect_error('signup: duplicate auth email is rejected',
  $q$insert into auth.users(email, raw_user_meta_data) values ('a@test.local','{}')$q$, '23505');
select t.expect_error('profiles: duplicate email (case-insensitive) is rejected at database level',
  $q$insert into public.profiles(id,full_name,email,phone,institution,department_id,level_of_study)
     select gen_random_uuid(),'Dup Mail','A@TEST.LOCAL','08011112222','X College', id,'year-1' from public.departments limit 1$q$);
insert into auth.users (id, email, email_confirmed_at, raw_user_meta_data) values
 ('c0000000-0000-0000-0000-00000000000c','c@test.local', now(),
  '{"full_name":"Student Charlie","phone":"08055556666","institution":"Test College","department":"community-nursing","level_of_study":"year-3","role":"admin","is_admin":true,"account_status":"deactivated","app_metadata":{"role":"admin"}}');
select t.ok('signup: privilege-related metadata (role/is_admin/account_status) is ignored',
  (select account_status from public.profiles where id = 'c0000000-0000-0000-0000-00000000000c') = 'active'
  and not exists (select 1 from public.admins where id = 'c0000000-0000-0000-0000-00000000000c'));

-- 3. anonymous visitor
select t.act_anon();
select t.ok('anon: can read active departments', (select count(*) from public.departments) = 3);
select t.expect_error('anon: cannot read profiles', 'select * from public.profiles', '42501');
select t.expect_error('anon: cannot read admins', 'select * from public.admins', '42501');
select t.expect_error('anon: cannot insert department', $q$insert into public.departments(name,slug) values ('Fake','fake')$q$, '42501');
select t.expect_error('anon: cannot call is_admin()', 'select public.is_admin()', '42501');
select t.expect_error('anon: cannot call admin_set_student_status()',
  $q$select public.admin_set_student_status('a0000000-0000-0000-0000-00000000000a','deactivated')$q$, '42501');

-- 4. student A
select t.act_as('a0000000-0000-0000-0000-00000000000a');
select t.ok('student: can read their own profile', (select count(*) from public.profiles where id = auth.uid()) = 1);
select t.ok('student: cannot see any other student profile', (select count(*) from public.profiles) = 1);
select t.ok('student: reading another student by id returns nothing',
  (select count(*) from public.profiles where id = 'b0000000-0000-0000-0000-00000000000b') = 0);
select t.ok('student: can update own phone',
  t.affected($q$update public.profiles set phone = '08099998888' where id = auth.uid()$q$) = 1);
select t.ok('student: can update own full name, institution and level',
  t.affected($q$update public.profiles set full_name='Alpha Renamed', institution='New College', level_of_study='year-2' where id = auth.uid()$q$) = 1);
select t.expect_error('student: cannot change own account_status', $q$update public.profiles set account_status='active' where id = auth.uid()$q$, '42501');
select t.expect_error('student: cannot change own department', $q$update public.profiles set department_id = (select id from public.departments where slug='midwifery') where id = auth.uid()$q$, '42501');
select t.expect_error('student: cannot change own email', $q$update public.profiles set email='evil@test.local' where id = auth.uid()$q$, '42501');
select t.expect_error('student: cannot change own id', $q$update public.profiles set id = gen_random_uuid() where id = auth.uid()$q$, '42501');
select t.expect_error('student: cannot change created_at/updated_at', $q$update public.profiles set updated_at = now() where id = auth.uid()$q$, '42501');
select t.ok('student: cannot update another student (0 rows)',
  t.affected($q$update public.profiles set phone = '08000000000' where id = 'b0000000-0000-0000-0000-00000000000b'$q$) = 0);
select t.expect_error('student: cannot insert a profile', $q$insert into public.profiles(id,full_name,email,phone,institution,department_id,level_of_study) select gen_random_uuid(),'Ghost User','g@test.local','08011112222','X College',id,'year-1' from public.departments limit 1$q$, '42501');
select t.expect_error('student: cannot delete a profile', $q$delete from public.profiles where id = auth.uid()$q$, '42501');
select t.ok('student: sees no admin rows', (select count(*) from public.admins) = 0);
select t.expect_error('student: cannot make themselves admin (insert)', $q$insert into public.admins(id,full_name,email) values (auth.uid(),'Self Admin','a@test.local')$q$, '42501');
select t.expect_error('student: cannot edit admins (update)', $q$update public.admins set is_active = true$q$, '42501');
select t.expect_error('student: cannot delete admins', $q$delete from public.admins$q$, '42501');
select t.ok('student: is_admin() is false', public.is_admin() = false);
select t.expect_error('student: cannot insert department', $q$insert into public.departments(name,slug) values ('Fake','fake')$q$, '42501');
select t.ok('student: cannot update departments (0 rows)', t.affected($q$update public.departments set description='hacked'$q$) = 0);
select t.ok('student: cannot delete departments (0 rows)', t.affected($q$delete from public.departments$q$) = 0);
select t.expect_error('student: cannot call admin_set_student_status()',
  $q$select public.admin_set_student_status('b0000000-0000-0000-0000-00000000000b','deactivated')$q$, '42501');
select t.expect_error('student: cannot use the private schema / bootstrap function',
  $q$select private.bootstrap_first_admin('a@test.local')$q$, '42501');

-- 5. bootstrap of the first admin (owner only)
select t.act_super();
select t.expect_error('bootstrap: refuses an unconfirmed account', $q$select private.bootstrap_first_admin('unconfirmed@test.local')$q$);
select t.expect_error('bootstrap: refuses an unknown email', $q$select private.bootstrap_first_admin('nobody@test.local')$q$);
select private.bootstrap_first_admin('admin@test.local');
select t.ok('bootstrap: first admin created', (select count(*) from public.admins where email = 'admin@test.local' and is_active) = 1);
select t.expect_error('bootstrap: second call is refused while an admin exists', $q$select private.bootstrap_first_admin('a@test.local')$q$);

-- 6. admin
select t.act_as('d0000000-0000-0000-0000-0000000000ad');
select t.ok('admin: is_admin() is true', public.is_admin());
select t.ok('admin: can read all profiles', (select count(*) from public.profiles) = 3);
select t.ok('admin: can filter students by department',
  (select count(*) from public.profiles p join public.departments d on d.id = p.department_id where d.slug = 'midwifery') = 1);
select t.ok('admin: can read admins table', (select count(*) from public.admins) = 1);
select t.expect_error('admin: cannot write admins through the API', $q$insert into public.admins(id,full_name,email) values ('a0000000-0000-0000-0000-00000000000a','X Admin','a@test.local')$q$, '42501');
select t.expect_error('admin: cannot UPDATE profile status directly (must use RPC)', $q$update public.profiles set account_status='deactivated' where id='a0000000-0000-0000-0000-00000000000a'$q$, '42501');
select t.ok('admin: deactivate student via RPC',
  (select (public.admin_set_student_status('a0000000-0000-0000-0000-00000000000a','deactivated')).account_status) = 'deactivated');
select t.expect_error('admin: RPC rejects an invalid status', $q$select public.admin_set_student_status('a0000000-0000-0000-0000-00000000000a','superuser')$q$, '22023');
select t.expect_error('admin: RPC rejects an unknown student', $q$select public.admin_set_student_status(gen_random_uuid(),'active')$q$, 'P0002');
select t.expect_error('admin: RPC refuses to change an admin account', $q$select public.admin_set_student_status('d0000000-0000-0000-0000-0000000000ad','deactivated')$q$, '42501');
select t.ok('admin: can edit a department description',
  t.affected($q$update public.departments set description = 'Updated by admin' where slug = 'midwifery'$q$) = 1);
select t.expect_error('admin: cannot change a department slug', $q$update public.departments set slug = 'midwives' where slug = 'midwifery'$q$, '42501');

-- 7. deactivated student
select t.act_super();
select t.ok('deactivation: auth ban is set so the student cannot log in or refresh tokens',
  (select banned_until > now() + interval '10 years' from auth.users where id = 'a0000000-0000-0000-0000-00000000000a'));
select t.act_as('a0000000-0000-0000-0000-00000000000a');
select t.ok('deactivated student: can still read own profile (to see the status)', (select account_status from public.profiles where id = auth.uid()) = 'deactivated');
select t.ok('deactivated student: cannot update own profile (0 rows)',
  t.affected($q$update public.profiles set phone='08077776666' where id = auth.uid()$q$) = 0);
select t.ok('deactivated student: is_active_student() is false', public.is_active_student() = false);
select t.act_as('d0000000-0000-0000-0000-0000000000ad');
select t.ok('admin: reactivate student via RPC',
  (select (public.admin_set_student_status('a0000000-0000-0000-0000-00000000000a','active')).account_status) = 'active');
select t.act_super();
select t.ok('reactivation: auth ban is cleared', (select banned_until is null from auth.users where id = 'a0000000-0000-0000-0000-00000000000a'));
select t.act_as('a0000000-0000-0000-0000-00000000000a');
select t.ok('reactivated student: is_active_student() is true', public.is_active_student());
select t.ok('reactivated student: can update own profile again', t.affected($q$update public.profiles set phone='08077776666' where id = auth.uid()$q$) = 1);

-- 8. email sync and deactivated admin
select t.act_super();
update auth.users set email = 'a.new@test.local' where id = 'a0000000-0000-0000-0000-00000000000a';
select t.ok('email change in auth is synced to profiles.email', (select email from public.profiles where id = 'a0000000-0000-0000-0000-00000000000a') = 'a.new@test.local');
update public.admins set is_active = false where email = 'admin@test.local';
select t.act_as('d0000000-0000-0000-0000-0000000000ad');
select t.ok('deactivated admin: is_admin() is false', public.is_admin() = false);
select t.ok('deactivated admin: can no longer read other students', (select count(*) from public.profiles) = 0);
select t.expect_error('deactivated admin: RPC refused', $q$select public.admin_set_student_status('b0000000-0000-0000-0000-00000000000b','deactivated')$q$, '42501');
select t.ok('deactivated admin: cannot edit departments (0 rows)', t.affected($q$update public.departments set description='x'$q$) = 0);

-- 9. grant audit (what the API roles can do, independent of RLS)
select t.act_super();
select t.ok('audit: anon table privileges are exactly departments:SELECT',
  (select coalesce(string_agg(table_name || ':' || privilege_type, ',' order by table_name, privilege_type), '')
   from information_schema.table_privileges where grantee = 'anon' and table_schema = 'public') = 'departments:SELECT');
select t.ok('audit: authenticated table privileges are exactly the intended set',
  (select string_agg(table_name || ':' || privilege_type, ',' order by table_name, privilege_type)
   from information_schema.table_privileges where grantee = 'authenticated' and table_schema = 'public')
  = 'admins:SELECT,departments:DELETE,departments:INSERT,departments:SELECT,departments:UPDATE,profiles:SELECT');
select t.ok('audit: authenticated may UPDATE only four profile columns',
  (select string_agg(column_name, ',' order by column_name) from information_schema.column_privileges
   where grantee = 'authenticated' and table_schema = 'public' and table_name = 'profiles' and privilege_type = 'UPDATE')
  = 'full_name,institution,level_of_study,phone');
select t.ok('audit: RLS enabled on all three tables',
  (select count(*) from pg_tables where schemaname = 'public' and rowsecurity) = 3);
select t.ok('audit: anon/authenticated have no access to the private schema',
  not has_schema_privilege('anon','private','usage') and not has_schema_privilege('authenticated','private','usage'));
select t.ok('audit: anon cannot execute is_admin / admin_set_student_status',
  not has_function_privilege('anon','public.is_admin()','execute')
  and not has_function_privilege('anon','public.admin_set_student_status(uuid,text)','execute'));

-- ---------- report ----------
select t.act_super();
\echo
\echo ===== RESULTS =====
select case when passed then 'PASS' else 'FAIL' end as result, name, case when passed then '' else detail end as detail from t.results order by n;
\echo
select count(*) filter (where passed) as passed, count(*) filter (where not passed) as failed, count(*) as total from t.results;
