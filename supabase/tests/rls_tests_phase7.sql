-- NursePoint Academy - Phase 7 - lecture notes and study guides DB tests (local PostgreSQL + stub; NOT Supabase).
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

create function t.a()   returns uuid language sql immutable as $$ select 'a0000000-0000-0000-0000-00000000000a'::uuid $$;
create function t.b()   returns uuid language sql immutable as $$ select 'b0000000-0000-0000-0000-00000000000b'::uuid $$;
create function t.f()   returns uuid language sql immutable as $$ select 'f0000000-0000-0000-0000-00000000000f'::uuid $$;
create function t.adm() returns uuid language sql immutable as $$ select 'd0000000-0000-0000-0000-0000000000ad'::uuid $$;
create function t.bid(n int) returns uuid language sql immutable as $$ select ('30000000-0000-0000-0000-00000000000' || n)::uuid $$;

select t.act_super();
-- seed (as owner). A=general-nursing, B=midwifery. 1 book, 2 GN free note, 3 GN paid note (read 500, dl 800), 4 MW free note,
-- 5 shared (all depts) free note, 6 GN draft note, 7 GN free guide (online only), 8 GN paid guide (online only), 9 GN guide + PDF
insert into public.books (id, title, author, kind, department_id, applies_to_all, status, read_enabled, read_price, download_enabled, download_price, pdf_size_bytes)
select v.id::uuid, v.title, 'Lecturer', v.kind, case when v.allx then null else (select id from public.departments where slug = v.dept) end,
       v.allx, 'draft', v.re, v.rp, v.de, v.dp, v.pdf
from (values
 ('30000000-0000-0000-0000-000000000001','Anatomy Book','book','general-nursing',false,true,500,true,900,1000),
 ('30000000-0000-0000-0000-000000000002','GN Free Note','lecture_note','general-nursing',false,true,0,true,0,1000),
 ('30000000-0000-0000-0000-000000000003','GN Paid Note','lecture_note','general-nursing',false,true,500,true,800,1000),
 ('30000000-0000-0000-0000-000000000004','MW Free Note','lecture_note','midwifery',false,true,0,true,0,1000),
 ('30000000-0000-0000-0000-000000000005','Shared Note','lecture_note','',true,true,0,false,0,1000),
 ('30000000-0000-0000-0000-000000000006','GN Draft Note','lecture_note','general-nursing',false,true,0,true,0,1000),
 ('30000000-0000-0000-0000-000000000007','GN Free Guide','study_guide','general-nursing',false,true,0,false,0,null),
 ('30000000-0000-0000-0000-000000000008','GN Paid Guide','study_guide','general-nursing',false,true,300,false,0,null),
 ('30000000-0000-0000-0000-000000000009','GN Guide With PDF','study_guide','general-nursing',false,true,0,true,0,1000)
) as v(id,title,kind,dept,allx,re,rp,de,dp,pdf);
insert into public.study_guide_content (book_id, learning_objectives, summary_notes) values
 (t.bid(7),'Objectives A','Summary A'),(t.bid(8),'Objectives B','Summary B'),(t.bid(9),'Objectives C','Summary C');
update public.books set status = 'published' where id <> t.bid(6);

select t.ok('migration: existing books default to kind book', (select kind from public.books where id=t.bid(1))='book');
select t.ok('guide without PDF can be published (online-only)', (select status from public.books where id=t.bid(7))='published');
select t.ok('3 departments unchanged', (select count(*) from public.departments)=3);
select t.ok('RLS enabled on new tables', (select bool_and(relrowsecurity) from pg_class where relname in ('study_guide_content','resource_bookmarks') and relnamespace='public'::regnamespace));

-- ===== constraints / triggers (as owner) =====
select t.expect_error('invalid kind rejected', $$insert into public.books (title,author,kind,applies_to_all) values ('X1','Y','video',true)$$, '23514');
select t.expect_error('kind cannot change after creation', $$update public.books set kind='lecture_note' where id=t.bid(1)$$, '55000');
select t.expect_error('note without PDF cannot be published', $$update public.books set pdf_size_bytes=null where id=t.bid(2)$$, '23514');
select t.expect_error('guide with no content cannot be published', $$insert into public.books (title,author,kind,applies_to_all,status,read_enabled) values ('No Content Guide','Y','study_guide',true,'published',true)$$, '23514');
select t.expect_error('guide without PDF cannot offer download', $$update public.books set download_enabled=true, download_price=0 where id=t.bid(7)$$, '23514');
select t.expect_error('content only allowed for study guides', $$insert into public.study_guide_content (book_id) values (t.bid(2))$$, '23514');
select t.ok('published guide with PDF may offer download', (select download_enabled from public.books where id=t.bid(9)));

-- ===== anon =====
select t.act_anon();
select t.expect_error('anon cannot read guide content', 'select * from public.study_guide_content', '42501');
select t.expect_error('anon cannot read bookmarks', 'select * from public.resource_bookmarks', '42501');
select t.expect_error('anon cannot toggle bookmark', format('select public.toggle_resource_bookmark(%L)', t.bid(2)), '42501');
select t.expect_error('anon cannot record guide view', format('select public.record_guide_view(%L)', t.bid(7)), '42501');
select t.expect_error('anon cannot read resource stats', $$select public.admin_resource_stats('lecture_note')$$, '42501');

-- ===== student A (general nursing, active) =====
select t.act_as(t.a());
select t.ok('A sees GN notes+shared, not MW note nor draft', (select count(*)=2 from public.books where kind='lecture_note' and id in (t.bid(2),t.bid(3),t.bid(4),t.bid(5),t.bid(6)) and id <> t.bid(3)) );
select t.ok('A cannot see MW note', (select count(*)=0 from public.books where id=t.bid(4)));
select t.ok('A cannot see draft note', (select count(*)=0 from public.books where id=t.bid(6)));
select t.ok('A sees shared (all departments) note', (select count(*)=1 from public.books where id=t.bid(5)));
select t.ok('A can read content of free guide', (select count(*)=1 from public.study_guide_content where book_id=t.bid(7)));
select t.ok('A cannot read content of PAID guide without payment', (select count(*)=0 from public.study_guide_content where book_id=t.bid(8)));
select t.ok('free note: read_online allowed', public.book_access_allowed(t.bid(2),'read_online'));
select t.ok('free note: download allowed (download enabled, price 0)', public.book_access_allowed(t.bid(2),'download'));
select t.ok('shared note: read allowed, download NOT (disabled)', public.book_access_allowed(t.bid(5),'read_online') and not public.book_access_allowed(t.bid(5),'download'));
select t.ok('paid note: read denied without payment', not public.book_access_allowed(t.bid(3),'read_online'));
select t.ok('paid note: download denied without payment', not public.book_access_allowed(t.bid(3),'download'));
select t.ok('MW note denied to GN student', not public.book_access_allowed(t.bid(4),'read_online'));
select t.expect_error('student cannot insert a note', $$insert into public.books (title,author,kind,applies_to_all) values ('Hack','H','lecture_note',true)$$, '42501');
select t.expect_error('student cannot set kind', $$update public.books set kind='book' where id=t.bid(2)$$, '42501');
select t.ok('student cannot update topic (0 rows)', t.affected($$update public.books set topic='x' where id=t.bid(2)$$)=0);
select t.expect_error('student cannot insert guide content', format('insert into public.study_guide_content (book_id) values (%L)', t.bid(9)), '42501');
select t.ok('student cannot edit guide content (0 rows)', t.affected($$update public.study_guide_content set summary_notes='hacked'$$)=0);
select t.ok('student cannot delete guide content (0 rows)', t.affected($$delete from public.study_guide_content$$)=0);
select t.expect_error('student cannot write bookmarks directly', format('insert into public.resource_bookmarks (student_id, book_id) values (%L,%L)', t.a(), t.bid(2)), '42501');
select t.expect_error('student cannot call resource stats', $$select public.admin_resource_stats('lecture_note')$$, '42501');

-- bookmarks
select t.ok('bookmark added', public.toggle_resource_bookmark(t.bid(2)));
select t.ok('bookmark visible to owner', (select count(*)=1 from public.resource_bookmarks));
select t.ok('bookmark of shared guide', public.toggle_resource_bookmark(t.bid(7)));
select t.ok('bookmark toggled off', not public.toggle_resource_bookmark(t.bid(2)));
select t.ok('one bookmark left', (select count(*)=1 from public.resource_bookmarks));
select t.expect_error('cannot bookmark other department note', format('select public.toggle_resource_bookmark(%L)', t.bid(4)), '42501');
select t.expect_error('cannot bookmark draft', format('select public.toggle_resource_bookmark(%L)', t.bid(6)), '42501');

-- recently viewed
select public.record_guide_view(t.bid(7));
select t.ok('view in reading_history', (select count(*)=1 from public.reading_history where book_id=t.bid(7)));
select t.expect_error('paid guide view without payment denied', format('select public.record_guide_view(%L)', t.bid(8)), '42501');
select t.expect_error('MW note view denied', format('select public.record_guide_view(%L)', t.bid(4)), '42501');

-- ===== student B (midwifery) =====
select t.act_as(t.b());
select t.ok('B cannot see A bookmark', (select count(*)=0 from public.resource_bookmarks));
select t.ok('B sees MW note and shared only', (select count(*)=2 from public.books where kind='lecture_note'));
select t.ok('B cannot read GN guide content', (select count(*)=0 from public.study_guide_content));
select t.ok('B cannot unbookmark A bookmark (no-op, adds own for shared)', public.toggle_resource_bookmark(t.bid(5)));
select t.act_as(t.a());
select t.ok('A bookmark unaffected by B', (select count(*)=1 from public.resource_bookmarks where book_id=t.bid(7)));

-- ===== deactivated student =====
select t.act_as(t.f());
select t.ok('deactivated student has no guide access', not public.book_access_allowed(t.bid(7),'read_online'));
select t.expect_error('deactivated cannot bookmark', format('select public.toggle_resource_bookmark(%L)', t.bid(2)), '42501');

-- ===== payment entitlement integration: verified paid Read Online access grants guide, never download =====
select t.act_super();
insert into public.book_access (student_id, book_id, access_type, source) values (t.a(), t.bid(8), 'read_online', 'admin_grant'), (t.a(), t.bid(3), 'read_online', 'admin_grant');
select t.act_as(t.a());
select t.ok('with read access: paid guide content readable', (select count(*)=1 from public.study_guide_content where book_id=t.bid(8)));
select t.ok('with read access: paid note read allowed', public.book_access_allowed(t.bid(3),'read_online'));
select t.ok('Read Online does NOT grant Download', not public.book_access_allowed(t.bid(3),'download'));
select public.record_guide_view(t.bid(8));
select t.ok('paid guide view now recorded', (select count(*)=1 from public.reading_history where book_id=t.bid(8)));
select t.act_super();
update public.book_access set status='revoked' where book_id=t.bid(8);
select t.act_as(t.a());
select t.ok('revoked access removes guide content', (select count(*)=0 from public.study_guide_content where book_id=t.bid(8)));

-- ===== admin =====
select t.act_as(t.adm());
select t.ok('admin sees draft note', (select count(*)=1 from public.books where id=t.bid(6)));
select t.ok('admin reads all guide content', (select count(*)=3 from public.study_guide_content));
select t.ok('admin edits guide content', t.affected(format('update public.study_guide_content set summary_notes=%L where book_id=%L','Edited', t.bid(7)))=1);
select t.ok('admin sets topic + kind on insert', t.affected($$insert into public.books (title,author,kind,topic,applies_to_all) values ('Admin Note','Dr X','lecture_note','Cardiac',true)$$)=1);
select t.ok('admin stats notes', (public.admin_resource_stats('lecture_note')->>'total')::int=6 and (public.admin_resource_stats('lecture_note')->>'published')::int=4);
select t.ok('admin_book_stats counts only books', (public.admin_book_stats()->>'total')::int=1);
select t.ok('admin stats guides', (public.admin_resource_stats('study_guide')->>'total')::int=3);
select t.ok('admin can unpublish', t.affected(format('update public.books set status=%L where id=%L','draft', t.bid(2)))=1);
select t.act_as(t.a());
select t.ok('unpublished note disappears for student', (select count(*)=0 from public.books where id=t.bid(2)));
select t.ok('unpublished note denies access', not public.book_access_allowed(t.bid(2),'read_online'));
select t.act_as(t.adm());
select t.act_super();

-- ===== results =====
select 'TOTAL', count(*) filter (where passed), count(*) filter (where not passed) from t.results;
select n, name, detail from t.results where not passed order by n;
