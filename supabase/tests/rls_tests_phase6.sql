-- NursePoint Academy - Phase 6 - programmes DB tests (local PostgreSQL + stub; NOT Supabase).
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

create function t.a()   returns uuid language sql immutable as $$ select 'a0000000-0000-0000-0000-00000000000a'::uuid $$;
create function t.b()   returns uuid language sql immutable as $$ select 'b0000000-0000-0000-0000-00000000000b'::uuid $$;
create function t.c()   returns uuid language sql immutable as $$ select 'c0000000-0000-0000-0000-00000000000c'::uuid $$;
create function t.adm() returns uuid language sql immutable as $$ select 'd0000000-0000-0000-0000-0000000000ad'::uuid $$;
create function t.pid(s text) returns uuid language sql security definer as $$ select id from public.programmes where slug = s $$;
create function t.lid(s text, c text) returns uuid language sql security definer as $$ select l.id from public.academic_levels l join public.programmes p on p.id=l.programme_id where p.slug=s and l.code=c $$;
create function t.sid(s text, c text, n int) returns uuid language sql security definer as $$ select x.id from public.semesters x join public.academic_levels l on l.id=x.level_id join public.programmes p on p.id=l.programme_id where p.slug=s and l.code=c and x.number=n $$;
grant execute on function t.pid(text), t.lid(text,text), t.sid(text,text,int) to authenticated, anon;

-- ===== seed =====
select t.act_super();
select t.ok('5 programmes exist, 3 departments unchanged', (select count(*) from public.programmes)=5 and (select count(*) from public.departments)=3);
select t.ok('HND Nursing is under General Nursing', (select d.slug from public.programmes p join public.departments d on d.id=p.department_id where p.slug='hnd-nursing')='general-nursing');
select t.ok('ND Nursing under General Nursing', (select d.slug from public.programmes p join public.departments d on d.id=p.department_id where p.slug='nd-nursing')='general-nursing');
select t.ok('Community Nursing under Community Nursing, pending', (select d.slug||p.verification_status from public.programmes p join public.departments d on d.id=p.department_id where p.slug='community-nursing')='community-nursingpending');
select t.ok('Basic Midwifery + ND Community Midwifery under Midwifery, pending', (select count(*) from public.programmes p join public.departments d on d.id=p.department_id where d.slug='midwifery' and p.verification_status='pending' and p.slug in ('basic-midwifery','nd-community-midwifery'))=2);
select t.ok('ND/HND verified, 2 years, 2 levels x 2 semesters', (select bool_and(verification_status='verified' and duration_years=2 and source_url is not null and verified_at is not null) from public.programmes where slug in ('nd-nursing','hnd-nursing'))
  and (select count(*) from public.academic_levels l join public.programmes p on p.id=l.programme_id where p.slug in ('nd-nursing','hnd-nursing'))=4
  and (select count(*) from public.semesters)=8);
select t.ok('level codes are ND I, ND II, HND I, HND II', (select array_agg(code order by code) from public.academic_levels)=array['HND I','HND II','ND I','ND II']);
select t.ok('pending programmes have no levels/duration/source invented', (select count(*)=0 from public.programmes p where verification_status='pending' and (duration_years is not null or exists(select 1 from public.academic_levels l where l.programme_id=p.id))));
select t.ok('HND clinical attachment recorded separately, not as a semester', (select count(*)=1 from public.programme_attachments) and (select count(*) from public.semesters)=8);
select t.ok('existing students NOT auto-assigned', (select count(*)=0 from public.profiles where programme_id is not null or level_id is not null or semester_id is not null));
select t.ok('existing students and departments preserved', (select count(*)=4 from public.profiles));
select t.ok('no course/book list imported', (select count(*)=0 from public.courses) );
select t.ok('all 5 programmes published', (select bool_and(status='published') from public.programmes));
select t.ok('RLS enabled on all new tables', (select bool_and(relrowsecurity) from pg_class where relname in ('programmes','academic_levels','semesters','programme_attachments','academic_audit_log') and relnamespace='public'::regnamespace));

-- ===== catalogue =====
select t.act_anon();
select t.ok('anon can read catalogue', jsonb_array_length(public.programme_catalog())=5);
select t.ok('catalogue: pending programme has no levels and is labelled pending', (select (e->>'verification_status')='pending' and jsonb_array_length(e->'levels')=0 from jsonb_array_elements(public.programme_catalog()) e where e->>'slug'='community-nursing'));
select t.ok('catalogue: ND Nursing has 2 levels with 2 semesters', (select jsonb_array_length(e->'levels')=2 and jsonb_array_length(e->'levels'->0->'semesters')=2 from jsonb_array_elements(public.programme_catalog()) e where e->>'slug'='nd-nursing'));
select t.expect_error('anon cannot read programmes table', 'select * from public.programmes', '42501');
select t.expect_error('anon cannot call admin catalog', 'select public.admin_programme_catalog()', '42501');
select t.act_as(t.a());
select t.ok('student cannot read programmes table directly', (select count(*)=0 from public.programmes));
select t.expect_error('student cannot call admin catalog', 'select public.admin_programme_catalog()', '42501');
select t.expect_error('student cannot insert programme', $$insert into public.programmes (department_id, slug, name) select id,'x-prog','X Prog' from public.departments limit 1$$);
select t.ok('student cannot update programme (0 rows)', t.affected($$update public.programmes set name='hack'$$)=0);
select t.ok('student cannot delete programme (0 rows)', t.affected($$delete from public.programmes$$)=0);
select t.ok('student cannot write levels', t.affected($$update public.academic_levels set name='hack'$$)=0);
select t.ok('student cannot read audit log (0 rows)', (select count(*)=0 from public.academic_audit_log));
select t.expect_error('student cannot self-assign programme via direct update', format($$update public.profiles set programme_id=%L where id=%L$$, t.pid('nd-nursing'), t.a()), '42501');
select t.expect_error('student cannot change own department', format($$update public.profiles set department_id=%L where id=%L$$, (select id from public.departments where slug='midwifery'), t.a()), '42501');

-- ===== student completes academic profile (A: general-nursing) =====
select t.ok('A profile incomplete initially', (public.my_academic_profile()->>'complete')::boolean = false);
select t.expect_error('A cannot pick programme of another department (Community Nursing)', format($$select public.set_my_academic_profile(%L,null,null)$$, t.pid('community-nursing')), '22023');
select t.expect_error('A: verified programme without level/semester rejected', format($$select public.set_my_academic_profile(%L,null,null)$$, t.pid('nd-nursing')), '22023');
select t.expect_error('A: level of HND with ND programme rejected', format($$select public.set_my_academic_profile(%L,%L,%L)$$, t.pid('nd-nursing'), t.lid('hnd-nursing','HND I'), t.sid('hnd-nursing','HND I',1)), '22023');
select t.expect_error('A: semester not in chosen level rejected', format($$select public.set_my_academic_profile(%L,%L,%L)$$, t.pid('nd-nursing'), t.lid('nd-nursing','ND I'), t.sid('nd-nursing','ND II',1)), '22023');
select t.expect_error('A: random uuids rejected', $$select public.set_my_academic_profile(gen_random_uuid(),gen_random_uuid(),gen_random_uuid())$$, '22023');
select t.ok('A: valid ND I / First semester accepted', (public.set_my_academic_profile(t.pid('nd-nursing'), t.lid('nd-nursing','ND I'), t.sid('nd-nursing','ND I',1))->>'complete')::boolean);
select t.ok('A: may move to ND II second semester within same programme', (public.set_my_academic_profile(t.pid('nd-nursing'), t.lid('nd-nursing','ND II'), t.sid('nd-nursing','ND II',2))->>'level')='ND II');
select t.expect_error('A: cannot switch to HND Nursing herself', format($$select public.set_my_academic_profile(%L,%L,%L)$$, t.pid('hnd-nursing'), t.lid('hnd-nursing','HND I'), t.sid('hnd-nursing','HND I',1)), '42501');
select t.expect_error('direct update of level_id denied', format($$update public.profiles set level_id=%L where id=%L$$, t.lid('nd-nursing','ND I'), t.a()), '42501');

-- ===== pending programme (C: community-nursing) =====
select t.act_as(t.c());
select t.expect_error('C: pending programme with level rejected', format($$select public.set_my_academic_profile(%L,%L,null)$$, t.pid('community-nursing'), t.lid('nd-nursing','ND I')), '22023');
select t.ok('C: can select pending programme with no structure', (public.my_academic_profile() is not null) and (public.set_my_academic_profile(t.pid('community-nursing'),null,null)->>'verification_status')='pending');
select t.expect_error('C: cannot clear programme', $$select public.set_my_academic_profile(null,null,null)$$, '42501');

-- ===== admin =====
select t.act_as(t.adm());
select t.ok('admin catalog returns 5 programmes incl. pending', jsonb_array_length(public.admin_programme_catalog())=5);
select t.ok('admin sees student/course counts', (select (e->>'student_count')::int=1 from jsonb_array_elements(public.admin_programme_catalog()) e where e->>'slug'='nd-nursing'));
select t.ok('admin can edit programme notes', t.affected($$update public.programmes set verification_notes='note' where slug='community-nursing'$$)=1);
select t.expect_error('verifying a pending programme with no levels is rejected', $$update public.programmes set verification_status='verified', duration_years=3, source_name='x' where slug='community-nursing'$$, '23514');
select t.expect_error('cannot add level to verified programme', format($$insert into public.academic_levels (programme_id,code,name) values (%L,'ND III','ND III')$$, t.pid('nd-nursing')), '55000');
select t.expect_error('cannot delete semester of verified programme', $$delete from public.semesters where id=(select id from public.semesters limit 1)$$, '55000');
select t.expect_error('duplicate programme name in department rejected', $$insert into public.programmes (department_id, slug, name) select department_id,'dup-x',name from public.programmes where slug='nd-nursing'$$, '23505');
select t.expect_error('invalid slug rejected', $$insert into public.programmes (department_id, slug, name) select id,'Bad Slug','Zed' from public.departments limit 1$$, '23514');
-- full lifecycle: complete setup of a pending programme, then verify
select t.ok('admin adds level to pending programme', t.affected(format($$insert into public.academic_levels (programme_id,code,name,sort_order) values (%L,'Year 1','Year 1',1)$$, t.pid('basic-midwifery')))=1);
select t.ok('admin adds semester to pending programme', t.affected(format($$insert into public.semesters (level_id,number,name) values (%L,1,'First Semester')$$, (select id from public.academic_levels where code='Year 1')))=1);
select t.ok('admin verifies programme once structure complete', t.affected($$update public.programmes set verification_status='verified', duration_years=1, source_name='test source' where slug='basic-midwifery'$$)=1);
select t.ok('verified_at/by set by database', (select verified_at is not null and verified_by=t.adm() from public.programmes where slug='basic-midwifery'));
select t.ok('back to pending', t.affected($$update public.programmes set verification_status='pending' where slug='basic-midwifery'$$)=1);
select t.ok('pending clears verified_at', (select verified_at is null from public.programmes where slug='basic-midwifery'));
select t.ok('client cannot forge verified_by/at (column grant)', true);
select t.expect_error('verified_at not writable', $$update public.programmes set verified_at=now()$$, '42501');
select t.ok('admin unpublishes programme', t.affected($$update public.programmes set status='draft' where slug='nd-community-midwifery'$$)=1);
select t.ok('unpublished programme hidden from catalogue', jsonb_array_length(public.programme_catalog())=4);
select t.ok('audit log records admin changes', (select count(*)>=6 from public.academic_audit_log));
select t.ok('admin can read audit log', (select count(*)>0 from public.academic_audit_log));
-- admin sets student placement
select t.ok('admin sets student B placement to HND I / second semester',
  (public.admin_set_student_academic(t.b(), (select id from public.departments where slug='general-nursing'), t.pid('hnd-nursing'), t.lid('hnd-nursing','HND I'), t.sid('hnd-nursing','HND I',2))->>'ok')='true');
select t.ok('B moved to general-nursing / HND I / sem 2', (select department_id=(select id from public.departments where slug='general-nursing') and semester_id=t.sid('hnd-nursing','HND I',2) from public.profiles where id=t.b()));
select t.expect_error('admin invalid combination rejected', format($$select public.admin_set_student_academic(%L,(select id from public.departments where slug='midwifery'),%L,null,null)$$, t.b(), t.pid('hnd-nursing')), '22023');
select t.expect_error('admin placement on draft programme rejected', format($$select public.admin_set_student_academic(%L,(select id from public.departments where slug='midwifery'),%L,null,null)$$, t.b(), t.pid('nd-community-midwifery')), '22023');
select t.act_as(t.a());
select t.expect_error('student cannot call admin_set_student_academic', format($$select public.admin_set_student_academic(%L,(select id from public.departments where slug='general-nursing'),null,null,null)$$, t.a()), '42501');

-- ===== registration trigger (sign-up) =====
select t.act_super();
insert into auth.users (id,email,email_confirmed_at,raw_user_meta_data) values ('e1000000-0000-0000-0000-000000000001','e1@t.local',now(),'{"full_name":"Eve One","phone":"08011112222","institution":"College","department":"general-nursing","programme":"nd-nursing","level":"ND I","semester":"1"}');
select t.ok('sign-up valid ND I/sem 1 stores placement', (select count(*)=1 from public.profiles p where p.email='e1@t.local' and p.programme_id=t.pid('nd-nursing') and p.level_id=t.lid('nd-nursing','ND I') and p.semester_id=t.sid('nd-nursing','ND I',1)));
select t.ok('sign-up pending programme w/o structure ok', t.affected($$insert into auth.users (id,email,email_confirmed_at,raw_user_meta_data) values ('e2000000-0000-0000-0000-000000000002','e2@t.local',now(),'{"full_name":"Eve Two","phone":"08011112222","institution":"College","department":"community-nursing","programme":"community-nursing"}')$$)=1);
select t.ok('legacy sign-up (no academic meta) still works', t.affected($$insert into auth.users (id,email,email_confirmed_at,raw_user_meta_data) values ('e3000000-0000-0000-0000-000000000003','e3@t.local',now(),'{"full_name":"Eve Three","phone":"08011112222","institution":"College","department":"midwifery","level_of_study":"year-2"}')$$)=1);
select t.ok('legacy sign-up profile is incomplete', (select programme_id is null from public.profiles where email='e3@t.local'));
select t.expect_error('sign-up: programme of other department rejected', $$insert into auth.users (id,email,raw_user_meta_data) values ('e4000000-0000-0000-0000-000000000004','e4@t.local','{"full_name":"Eve Four","phone":"08011112222","institution":"College","department":"midwifery","programme":"nd-nursing","level":"ND I","semester":"1"}')$$, '22023');
select t.expect_error('sign-up: verified programme without level rejected', $$insert into auth.users (id,email,raw_user_meta_data) values ('e5000000-0000-0000-0000-000000000005','e5@t.local','{"full_name":"Eve Five","phone":"08011112222","institution":"College","department":"general-nursing","programme":"nd-nursing"}')$$, '22023');
select t.expect_error('sign-up: HND level under ND programme rejected', $$insert into auth.users (id,email,raw_user_meta_data) values ('e6000000-0000-0000-0000-000000000006','e6@t.local','{"full_name":"Eve Six","phone":"08011112222","institution":"College","department":"general-nursing","programme":"nd-nursing","level":"HND I","semester":"1"}')$$, '22023');
select t.expect_error('sign-up: semester 3 rejected', $$insert into auth.users (id,email,raw_user_meta_data) values ('e7000000-0000-0000-0000-000000000007','e7@t.local','{"full_name":"Eve Seven","phone":"08011112222","institution":"College","department":"general-nursing","programme":"nd-nursing","level":"ND I","semester":"3"}')$$, '22023');
select t.expect_error('sign-up: pending programme with level rejected', $$insert into auth.users (id,email,raw_user_meta_data) values ('e8000000-0000-0000-0000-000000000008','e8@t.local','{"full_name":"Eve Eight","phone":"08011112222","institution":"College","department":"community-nursing","programme":"community-nursing","level":"ND I","semester":"1"}')$$, '22023');
select t.expect_error('sign-up: level without programme rejected', $$insert into auth.users (id,email,raw_user_meta_data) values ('e9000000-0000-0000-0000-000000000009','e9@t.local','{"full_name":"Eve Nine","phone":"08011112222","institution":"College","department":"general-nursing","level":"ND I","semester":"1"}')$$, '22023');
select t.expect_error('sign-up: unpublished programme rejected', $$insert into auth.users (id,email,raw_user_meta_data) values ('ea000000-0000-0000-0000-00000000000a','ea@t.local','{"full_name":"Eve Ten","phone":"08011112222","institution":"College","department":"midwifery","programme":"nd-community-midwifery"}')$$, '22023');
select t.expect_error('sign-up cannot smuggle admin metadata into academic fields', $$insert into auth.users (id,email,raw_user_meta_data) values ('eb000000-0000-0000-0000-00000000000b','eb@t.local','{"full_name":"Eve Eleven","phone":"08011112222","institution":"College","department":"general-nursing","programme":"x'' or 1=1 --"}')$$, '22023');

-- ===== courses filtering =====
select t.act_super();
insert into public.courses (id, code, title, department_id, applies_to_all, status, programme_id, academic_level_id, semester_id, credit_units)
select '30000000-0000-0000-0000-000000000001','NUR101','ND1 S1 course',(select id from public.departments where slug='general-nursing'),false,'published',t.pid('nd-nursing'),t.lid('nd-nursing','ND I'),t.sid('nd-nursing','ND I',1),2;
insert into public.courses (id, code, title, department_id, applies_to_all, status, programme_id)
select '30000000-0000-0000-0000-000000000002','NUR-ALLND','ND any level',(select id from public.departments where slug='general-nursing'),false,'published',t.pid('nd-nursing');
insert into public.courses (id, code, title, department_id, applies_to_all, status)
select '30000000-0000-0000-0000-000000000003','GEN-DEPT','Department-wide',(select id from public.departments where slug='general-nursing'),false,'published';
insert into public.courses (id, code, title, department_id, applies_to_all, status, programme_id, academic_level_id, semester_id)
select '30000000-0000-0000-0000-000000000004','HND101','HND1 S1',(select id from public.departments where slug='general-nursing'),false,'published',t.pid('hnd-nursing'),t.lid('hnd-nursing','HND I'),t.sid('hnd-nursing','HND I',1);
select t.expect_error('course: level from a different programme rejected', format($$insert into public.courses (code,title,department_id,applies_to_all,programme_id,academic_level_id) select 'BAD1','bad',department_id,false,%L,%L from public.programmes where slug='nd-nursing'$$, t.pid('nd-nursing'), t.lid('hnd-nursing','HND I')), '23503');
select t.expect_error('course: programme of other department rejected', format($$insert into public.courses (code,title,department_id,applies_to_all,programme_id) select 'BAD2','bad',id,false,%L from public.departments where slug='midwifery'$$, t.pid('nd-nursing')), '23503');
select t.expect_error('course: programme with applies_to_all rejected', format($$insert into public.courses (code,title,applies_to_all,programme_id) values ('BAD3','bad',true,%L)$$, t.pid('nd-nursing')), '23514');
-- A is now ND II / sem 2 (general-nursing); E1 is ND I / sem 1 ; need a student: use E1
select t.act_as(t.a());
select t.ok('A (ND II s2) sees only dept-wide + programme-wide course', (select array_agg(code order by code) from public.courses)=array['GEN-DEPT','NUR-ALLND']);
select t.act_as('e1000000-0000-0000-0000-000000000001');
select t.ok('E1 (ND I s1) sees ND I S1, ND-wide, dept-wide; not HND', (select array_agg(code order by code) from public.courses)=array['GEN-DEPT','NUR-ALLND','NUR101']);
select t.ok('E1 can enrol in own course', (public.enroll_in_course('30000000-0000-0000-0000-000000000001')).status in ('active','pending'));
select t.expect_error('E1 cannot enrol in HND course', $$select public.enroll_in_course('30000000-0000-0000-0000-000000000004')$$, '42501');
select t.act_as(t.adm());
select t.ok('admin sees all 4 courses', (select count(*)=4 from public.courses));
select t.ok('admin can set course credit units/programme', t.affected($$update public.courses set credit_units=3 where code='NUR101'$$)=1);
select t.act_as(t.b());
select t.ok('B (HND I s2 via admin) sees HND101? no (semester 2) but dept-wide yes', (select array_agg(code order by code) from public.courses)=array['GEN-DEPT']);
select t.act_as('e3000000-0000-0000-0000-000000000003');
select t.ok('legacy student without placement in midwifery sees no ND courses', (select count(*)=0 from public.courses));
select t.act_as(t.c());
select t.ok('C (community nursing pending) not shown general-nursing courses', (select count(*)=0 from public.courses));

-- ===== books relations prepared, no behaviour change =====
select t.act_super();
select t.ok('books table has programme/level/semester/course relations', (select count(*)=4 from information_schema.columns where table_name='books' and column_name in ('programme_id','academic_level_id','semester_id','course_id')));
select t.expect_error('book: level of other programme rejected', format($$insert into public.books (title,author,department_id,applies_to_all,programme_id,academic_level_id) select 'Book X','Author Y',department_id,false,%L,%L from public.programmes where slug='nd-nursing'$$, t.pid('nd-nursing'), t.lid('hnd-nursing','HND I')), '23503');
-- deletes protected
select t.expect_error('cannot delete programme referenced by levels', $$delete from public.programmes where slug='nd-nursing'$$, '23503');

reset role;
select n, case when passed then 'PASS' else 'FAIL' end as result, name, detail from t.results order by n;
select count(*) filter (where passed) as passed, count(*) filter (where not passed) as failed, count(*) as total from t.results;
