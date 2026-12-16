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
\i ../migrations/0009_books_tables.sql
\i ../migrations/0010_books_rls_functions.sql
\i ../migrations/0011_book_storage.sql

select t.act_super();
insert into auth.users (id, email, email_confirmed_at, raw_user_meta_data) values
 ('a0000000-0000-0000-0000-00000000000a','a@test.local', now(), '{"full_name":"Student Alpha","phone":"08011112222","institution":"Test College","department":"general-nursing","level_of_study":"year-1"}'),
 ('b0000000-0000-0000-0000-00000000000b','b@test.local', now(), '{"full_name":"Student Bravo","phone":"08033334444","institution":"Other College","department":"midwifery","level_of_study":"year-2"}'),
 ('c0000000-0000-0000-0000-00000000000c','c@test.local', now(), '{"full_name":"Student Charlie","phone":"08055556666","institution":"Third College","department":"community-nursing","level_of_study":"year-3"}'),
 ('f0000000-0000-0000-0000-00000000000f','f@test.local', now(), '{"full_name":"Student Frozen","phone":"08077778888","institution":"Third College","department":"general-nursing","level_of_study":"year-3"}'),
 ('d0000000-0000-0000-0000-0000000000ad','admin@test.local', now(), '{}');
insert into public.admins (id, full_name, email) values ('d0000000-0000-0000-0000-0000000000ad','Admin One','admin@test.local');
update public.profiles set account_status = 'deactivated' where email = 'f@test.local';

-- books (inserted as owner): id, title, dept, all?, status, read_en, read_price, dl_en, dl_price, featured
insert into public.books (id, title, author, department_id, applies_to_all, status, read_enabled, read_price, download_enabled, download_price, pdf_size_bytes, featured)
select v.id::uuid, v.title, 'Test Author', case when v.allx then null else (select id from public.departments where slug = v.dept) end, v.allx, v.st, v.re, v.rp, v.de, v.dp, 1000, v.ft
from (values
 ('20000000-0000-0000-0000-000000000001','GN paid both','general-nursing',false,'published',true,500,true,1000,true),
 ('20000000-0000-0000-0000-000000000002','All free read, paid dl','',true,'published',true,0,true,700,false),
 ('20000000-0000-0000-0000-000000000003','MW paid both','midwifery',false,'published',true,700,true,700,false),
 ('20000000-0000-0000-0000-000000000004','GN draft','general-nursing',false,'draft',true,500,true,500,false),
 ('20000000-0000-0000-0000-000000000005','GN read only','general-nursing',false,'published',true,300,false,0,false),
 ('20000000-0000-0000-0000-000000000006','GN download only','general-nursing',false,'published',false,0,true,400,false),
 ('20000000-0000-0000-0000-000000000007','GN fully free','general-nursing',false,'published',true,0,true,0,false)
) as v(id,title,dept,allx,st,re,rp,de,dp,ft);
insert into storage.objects (bucket_id, name)
select 'book-files', id || '/' || f from (select unnest(array['20000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000003','20000000-0000-0000-0000-000000000004','20000000-0000-0000-0000-000000000005','20000000-0000-0000-0000-000000000006','20000000-0000-0000-0000-000000000007']) id) x, unnest(array['read.pdf','download.pdf']) f;

-- ===== structure =====
select t.ok('books/purchases/access/history have RLS enabled',
  (select bool_and(relrowsecurity) from pg_class where oid in ('public.books'::regclass,'public.book_purchases'::regclass,'public.book_access'::regclass,'public.reading_history'::regclass)));
select t.ok('private PDF bucket is not public', (select not public from storage.buckets where id='book-files'));
select t.ok('PDF bucket only allows application/pdf, 25 MB', (select allowed_mime_types = array['application/pdf'] and file_size_limit = 26214400 from storage.buckets where id='book-files'));
select t.ok('cover bucket public, image types only', (select public and 'application/pdf' <> all(allowed_mime_types) from storage.buckets where id='book-covers'));
select t.ok('still exactly 3 departments', (select count(*) = 3 from public.departments));

-- ===== anon =====
select t.act_anon();
select t.expect_error('anon cannot read books', 'select * from public.books', '42501');
select t.expect_error('anon cannot read purchases', 'select * from public.book_purchases', '42501');
select t.expect_error('anon cannot read access', 'select * from public.book_access', '42501');
select t.expect_error('anon cannot run book_access_allowed', $$select public.book_access_allowed('20000000-0000-0000-0000-000000000007','read_online')$$, '42501');
select t.expect_error('anon cannot run fulfil_book_purchase', $$select public.fulfil_book_purchase('a0000000-0000-0000-0000-00000000000a','20000000-0000-0000-0000-000000000001','read_online',500,'REF-ANON')$$, '42501');
select t.ok('anon cannot see private PDF objects', (select count(*) = 0 from storage.objects where bucket_id='book-files'));

-- ===== student A (general nursing) visibility =====
select t.act_as('a0000000-0000-0000-0000-00000000000a');
select t.ok('A sees published books of own department + ALL DEPARTMENTS only',
  (select array_agg(title order by title) = array['All free read, paid dl','GN download only','GN fully free','GN paid both','GN read only'] from public.books));
select t.ok('A does not see draft book', (select count(*) = 0 from public.books where title = 'GN draft'));
select t.ok('A does not see midwifery book', (select count(*) = 0 from public.books where title = 'MW paid both'));
-- ===== student cannot write =====
select t.expect_error('student cannot insert a book', $$insert into public.books (title, author, applies_to_all) values ('Hack','Hacker',true)$$, '42501');
select t.ok('student cannot change a price (0 rows)', t.affected($$update public.books set read_price = 0 where id = '20000000-0000-0000-0000-000000000001'$$) = 0);
select t.ok('student cannot delete a book (0 rows)', t.affected($$delete from public.books where id = '20000000-0000-0000-0000-000000000001'$$) = 0);
select t.expect_error('student cannot insert fake purchase', $$insert into public.book_purchases (student_id, book_id, purchase_type, amount, payment_status) values ('a0000000-0000-0000-0000-00000000000a','20000000-0000-0000-0000-000000000001','download',0,'paid')$$, '42501');
select t.expect_error('student cannot insert fake access', $$insert into public.book_access (student_id, book_id, access_type, source) values ('a0000000-0000-0000-0000-00000000000a','20000000-0000-0000-0000-000000000001','download','purchase')$$, '42501');
select t.expect_error('student cannot update access', $$update public.book_access set status = 'active'$$, '42501');
select t.expect_error('student cannot run admin_grant_book_access', $$select public.admin_grant_book_access('20000000-0000-0000-0000-000000000001','a@test.local','download')$$, '42501');
select t.expect_error('student cannot run fulfil_book_purchase', $$select public.fulfil_book_purchase('a0000000-0000-0000-0000-00000000000a','20000000-0000-0000-0000-000000000001','download',1000,'REF-STUDENT')$$, '42501');
select t.expect_error('student cannot run admin_book_stats', $$select public.admin_book_stats()$$, '42501');
select t.expect_error('student cannot write reading_history directly', $$insert into public.reading_history (student_id, book_id) values ('a0000000-0000-0000-0000-00000000000a','20000000-0000-0000-0000-000000000007')$$, '42501');

-- ===== access decisions for A: paid book with no entitlement =====
select t.ok('A: paid read denied without entitlement', not public.book_access_allowed('20000000-0000-0000-0000-000000000001','read_online'));
select t.ok('A: paid download denied without entitlement', not public.book_access_allowed('20000000-0000-0000-0000-000000000001','download'));
select t.ok('A: ALL-dept free READ allowed', public.book_access_allowed('20000000-0000-0000-0000-000000000002','read_online'));
select t.ok('A: ALL-dept paid DOWNLOAD denied (prices independent)', not public.book_access_allowed('20000000-0000-0000-0000-000000000002','download'));
select t.ok('A: fully free book read + download allowed', public.book_access_allowed('20000000-0000-0000-0000-000000000007','read_online') and public.book_access_allowed('20000000-0000-0000-0000-000000000007','download'));
select t.ok('A: read-only book download denied (not offered)', not public.book_access_allowed('20000000-0000-0000-0000-000000000005','download'));
select t.ok('A: download-only book read denied (not offered)', not public.book_access_allowed('20000000-0000-0000-0000-000000000006','read_online'));
select t.ok('A: other-department book denied', not public.book_access_allowed('20000000-0000-0000-0000-000000000003','read_online'));
select t.ok('A: draft book denied', not public.book_access_allowed('20000000-0000-0000-0000-000000000004','read_online'));
select t.ok('A: invalid mode denied', not public.book_access_allowed('20000000-0000-0000-0000-000000000007','anything'));
-- storage objects as A: only free products
select t.ok('A can fetch free read PDF object', (select count(*) = 1 from storage.objects where bucket_id='book-files' and name = '20000000-0000-0000-0000-000000000002/read.pdf'));
select t.ok('A cannot fetch paid download PDF object', (select count(*) = 0 from storage.objects where bucket_id='book-files' and name = '20000000-0000-0000-0000-000000000002/download.pdf'));
select t.ok('A cannot fetch paid read PDF object', (select count(*) = 0 from storage.objects where bucket_id='book-files' and name = '20000000-0000-0000-0000-000000000001/read.pdf'));
select t.ok('A sees exactly the allowed PDF objects (free ones)', (select count(*) = 3 from storage.objects where bucket_id='book-files'));
select t.expect_error('A cannot upload a PDF', $$insert into storage.objects (bucket_id, name) values ('book-files','20000000-0000-0000-0000-000000000001/read.pdf')$$, '42501');
select t.ok('A cannot delete a PDF (0 rows)', t.affected($$delete from storage.objects where bucket_id='book-files'$$) = 0);
select t.expect_error('A cannot upload a cover', $$insert into storage.objects (bucket_id, name) values ('book-covers','x/y.jpg')$$, '42501');
select t.expect_error('A cannot save progress without paid read access', $$select public.save_reading_progress('20000000-0000-0000-0000-000000000001', 3, 100)$$, '42501');
select t.ok('A saves progress on free read book', (select last_page = 4 from public.save_reading_progress('20000000-0000-0000-0000-000000000002', 4, 120)));
select t.expect_error('invalid page rejected', $$select public.save_reading_progress('20000000-0000-0000-0000-000000000002', 0, 120)$$, '22023');

-- ===== admin grants download only to A =====
select t.act_as('d0000000-0000-0000-0000-0000000000ad');
select t.ok('admin sees all 7 books incl draft', (select count(*) = 7 from public.books));
select t.ok('admin grant DOWNLOAD to A', (select status = 'active' and access_type = 'download' and source = 'admin_grant' from public.admin_grant_book_access('20000000-0000-0000-0000-000000000001','A@Test.Local','download')));
select t.expect_error('admin grant: unknown student', $$select public.admin_grant_book_access('20000000-0000-0000-0000-000000000001','nobody@test.local','download')$$, 'P0002');
select t.expect_error('admin grant: invalid type', $$select public.admin_grant_book_access('20000000-0000-0000-0000-000000000001','a@test.local','steal')$$, '22023');

select t.act_as('a0000000-0000-0000-0000-00000000000a');
select t.ok('A: DOWNLOAD entitlement works', public.book_access_allowed('20000000-0000-0000-0000-000000000001','download'));
select t.ok('A: download does NOT grant READ ONLINE', not public.book_access_allowed('20000000-0000-0000-0000-000000000001','read_online'));
select t.ok('A can fetch download.pdf object', (select count(*) = 1 from storage.objects where bucket_id='book-files' and name = '20000000-0000-0000-0000-000000000001/download.pdf'));
select t.ok('A (download-only entitlement) cannot fetch read.pdf object', (select count(*) = 0 from storage.objects where bucket_id='book-files' and name = '20000000-0000-0000-0000-000000000001/read.pdf'));
select t.ok('A sees own access row', (select count(*) = 1 from public.book_access));

-- ===== admin grants READ only to B; read-only user cannot reach download.pdf =====
select t.act_as('d0000000-0000-0000-0000-0000000000ad');
select t.ok('admin grant READ to C on GN book (other department)', (select status = 'active' from public.admin_grant_book_access('20000000-0000-0000-0000-000000000001','c@test.local','read_online')));
select t.act_as('c0000000-0000-0000-0000-00000000000c');
select t.ok('C (community) still denied: wrong department even with entitlement row', not public.book_access_allowed('20000000-0000-0000-0000-000000000001','read_online'));
select t.ok('C cannot fetch GN read.pdf', (select count(*) = 0 from storage.objects where bucket_id='book-files' and name like '20000000-0000-0000-0000-000000000001/%'));

select t.act_as('d0000000-0000-0000-0000-0000000000ad');
select t.ok('admin grant READ to A', (select status = 'active' from public.admin_grant_book_access('20000000-0000-0000-0000-000000000005','a@test.local','read_online')));
select t.act_as('a0000000-0000-0000-0000-00000000000a');
select t.ok('A read-only book: read allowed', public.book_access_allowed('20000000-0000-0000-0000-000000000005','read_online'));
select t.ok('A read-only entitlement: download denied', not public.book_access_allowed('20000000-0000-0000-0000-000000000005','download'));
select t.ok('A read-only: cannot fetch download.pdf object', (select count(*) = 0 from storage.objects where bucket_id='book-files' and name = '20000000-0000-0000-0000-000000000005/download.pdf'));
select t.ok('A read-only: can fetch read.pdf object', (select count(*) = 1 from storage.objects where bucket_id='book-files' and name = '20000000-0000-0000-0000-000000000005/read.pdf'));

-- ===== revoke, expiry =====
select t.act_as('d0000000-0000-0000-0000-0000000000ad');
select t.ok('admin revokes A download on book 1', (select status = 'revoked' from public.admin_revoke_book_access('20000000-0000-0000-0000-000000000001','a@test.local','download')));
select t.expect_error('revoke non-existing -> error', $$select public.admin_revoke_book_access('20000000-0000-0000-0000-000000000001','b@test.local','download')$$, 'P0002');
select t.act_as('a0000000-0000-0000-0000-00000000000a');
select t.ok('A: revoked entitlement no longer works', not public.book_access_allowed('20000000-0000-0000-0000-000000000001','download'));
select t.act_as('d0000000-0000-0000-0000-0000000000ad');
select t.ok('admin grants READ with past expiry', (select expires_at < now() from public.admin_grant_book_access('20000000-0000-0000-0000-000000000001','a@test.local','read_online', now() - interval '1 day')));
select t.act_as('a0000000-0000-0000-0000-00000000000a');
select t.ok('A: expired entitlement does not work', not public.book_access_allowed('20000000-0000-0000-0000-000000000001','read_online'));

-- ===== deactivated student =====
select t.act_as('d0000000-0000-0000-0000-0000000000ad');
select t.ok('admin grant to deactivated student F', (select status = 'active' from public.admin_grant_book_access('20000000-0000-0000-0000-000000000001','f@test.local','download')));
select t.act_as('f0000000-0000-0000-0000-00000000000f');
select t.ok('deactivated student sees no books', (select count(*) = 0 from public.books));
select t.ok('deactivated student denied even with entitlement', not public.book_access_allowed('20000000-0000-0000-0000-000000000001','download'));

-- ===== other students cannot see purchases/access/history of others =====
select t.act_super();
select public.fulfil_book_purchase('b0000000-0000-0000-0000-00000000000b','20000000-0000-0000-0000-000000000003','download',700,'REF-B-1');
select t.act_as('a0000000-0000-0000-0000-00000000000a');
select t.ok('A cannot see B purchases', (select count(*) = 0 from public.book_purchases));
select t.ok('A sees only own access rows', (select count(*) > 0 and bool_and(student_id = 'a0000000-0000-0000-0000-00000000000a') from public.book_access));
select t.ok('A sees only own reading history', (select count(*) = 1 and bool_and(student_id = 'a0000000-0000-0000-0000-00000000000a') from public.reading_history));
select t.act_as('b0000000-0000-0000-0000-00000000000b');
select t.ok('B sees own purchase', (select count(*) = 1 and bool_and(amount = 700 and payment_status = 'paid' and purchase_type = 'download') from public.book_purchases));
select t.ok('B has DOWNLOAD entitlement via verified payment function', public.book_access_allowed('20000000-0000-0000-0000-000000000003','download'));
select t.ok('B has NO read entitlement from a download purchase', not public.book_access_allowed('20000000-0000-0000-0000-000000000003','read_online'));
select t.ok('B sees no reading history of A', (select count(*) = 0 from public.reading_history));

-- ===== payments hook (service role) =====
select t.act_super();
grant usage on schema t to service_role; grant select on t.results to service_role;
set role service_role;
select t.ok('service role: idempotent by reference', (select count(*) = 1 from (select public.fulfil_book_purchase('b0000000-0000-0000-0000-00000000000b','20000000-0000-0000-0000-000000000003','download',700,'REF-B-1')) x) and (select count(*) = 1 from public.book_purchases where transaction_reference = 'REF-B-1'));
select t.expect_error('service role: amount below price rejected', $$select public.fulfil_book_purchase('b0000000-0000-0000-0000-00000000000b','20000000-0000-0000-0000-000000000003','read_online',100,'REF-B-2')$$, '22023');
select t.expect_error('service role: product not offered rejected', $$select public.fulfil_book_purchase('b0000000-0000-0000-0000-00000000000b','20000000-0000-0000-0000-000000000005','download',100,'REF-B-3')$$, '55000');
select t.expect_error('service role: draft book rejected', $$select public.fulfil_book_purchase('b0000000-0000-0000-0000-00000000000b','20000000-0000-0000-0000-000000000004','read_online',500,'REF-B-4')$$, 'P0002');
reset role;

-- ===== admin management of books =====
select t.act_as('d0000000-0000-0000-0000-0000000000ad');
select t.ok('admin inserts a book (trims, normalises ISBN, sets creator)',
  t.scalar($$with x as (insert into public.books (title, author, applies_to_all, isbn) values ('  New Book  ', 'Dr A', true, '978-1-234-56789-7') returning *) select title = 'New Book' and isbn = '9781234567897' and created_by = 'd0000000-0000-0000-0000-0000000000ad' from x$$));
select t.expect_error('duplicate ISBN rejected', $$insert into public.books (title, author, applies_to_all, isbn) values ('Dup','Dr B',true,'9781234567897')$$, '23505');
select t.expect_error('bad ISBN rejected', $$insert into public.books (title, author, applies_to_all, isbn) values ('BadIsbn','Dr B',true,'12345')$$, '23514');
select t.expect_error('department scope check', $$insert into public.books (title, author, applies_to_all) values ('NoDept','Dr B',false)$$, '23514');
select t.expect_error('negative price rejected', $$insert into public.books (title, author, applies_to_all, read_price) values ('NegPrice','Dr B',true,-1)$$, '23514');
select t.expect_error('cannot publish without PDF', $$insert into public.books (title, author, applies_to_all, status) values ('NoPdfPublished','Dr B',true,'published')$$, '23514');
select t.expect_error('cannot publish with nothing enabled', $$insert into public.books (title, author, applies_to_all, status, pdf_size_bytes, read_enabled, download_enabled) values ('NothingOn','Dr B',true,'published',10,false,false)$$, '23514');
select t.expect_error('cover path traversal rejected', $$insert into public.books (title, author, applies_to_all, cover_image_path) values ('Evil','Dr B',true,'../x.jpg')$$, '23514');
select t.ok('admin edits prices independently', t.scalar($$with x as (update public.books set read_price = 500, download_price = 1000 where title = 'New Book' returning *) select read_price = 500 and download_price = 1000 from x$$));
select t.ok('admin sets Read 700 / Download 700 (equal) independently', t.scalar($$with x as (update public.books set read_price = 700, download_price = 700 where title = 'New Book' returning *) select read_price = 700 and download_price = 700 from x$$));
select t.ok('admin publishes after PDF uploaded + sets published_at', t.scalar($$with x as (update public.books set pdf_size_bytes = 5000, status = 'published' where title = 'New Book' returning *) select status = 'published' and published_at is not null and pdf_updated_at is not null from x$$));
select t.ok('admin unpublishes', t.scalar($$with x as (update public.books set status = 'draft' where title = 'New Book' returning *) select status = 'draft' from x$$));
select t.ok('admin marks featured', t.scalar($$with x as (update public.books set featured = true where title = 'New Book' returning *) select featured from x$$));
select t.expect_error('admin cannot set created_by (column grant)', $$update public.books set created_by = null where title = 'New Book'$$, '42501');
select t.expect_error('admin cannot delete a book that has purchases', $$delete from public.books where id = '20000000-0000-0000-0000-000000000003'$$, '23503');
select t.ok('admin deletes a book with no purchases/access', t.affected($$delete from public.books where title = 'New Book'$$) = 1);
select t.ok('admin sees purchases', (select count(*) >= 1 from public.book_purchases));
select t.ok('admin_book_stats real numbers', (select (s->>'total')::int = 7 and (s->>'published')::int = 6 and (s->>'unpublished')::int = 1 and (s->>'paid_purchases')::int = 1 from (select public.admin_book_stats() s) q));
select t.ok('admin may upload PDF object', (select t.affected($$insert into storage.objects (bucket_id, name) values ('book-files','20000000-0000-0000-0000-000000000009/read.pdf')$$) = 1));
select t.ok('admin may read every PDF object', (select count(*) >= 15 from storage.objects where bucket_id='book-files'));
select t.ok('malformed PDF path denied to a student', (select not public.can_access_book_file('../etc/passwd')));
select t.act_as('a0000000-0000-0000-0000-00000000000a');
select t.ok('student: odd file name never matches', not public.can_access_book_file('20000000-0000-0000-0000-000000000007/read.pdf.exe') and not public.can_access_book_file('20000000-0000-0000-0000-000000000007/../read.pdf'));

-- ===== privilege audit =====
select t.act_super();
select t.ok('anon has no table privileges on the 4 new tables',
  (select count(*) = 0 from information_schema.table_privileges where grantee = 'anon' and table_schema = 'public' and table_name in ('books','book_purchases','book_access','reading_history')));
select t.ok('authenticated has only SELECT on purchases/access/history',
  (select count(*) = 0 from information_schema.table_privileges where grantee = 'authenticated' and table_name in ('book_purchases','book_access','reading_history') and privilege_type <> 'SELECT'));
select t.ok('fulfil_book_purchase executable by service_role only',
  has_function_privilege('service_role','public.fulfil_book_purchase(uuid,uuid,text,numeric,text,text)','execute')
  and not has_function_privilege('authenticated','public.fulfil_book_purchase(uuid,uuid,text,numeric,text,text)','execute')
  and not has_function_privilege('anon','public.fulfil_book_purchase(uuid,uuid,text,numeric,text,text)','execute'));
select t.ok('new functions not executable by anon',
  (select bool_and(not has_function_privilege('anon', p.oid, 'execute')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('book_access_allowed','can_access_book_file','save_reading_progress','admin_grant_book_access','admin_revoke_book_access','admin_book_stats','fulfil_book_purchase')));

reset role;
select n, case when passed then 'PASS' else 'FAIL' end as result, name, detail from t.results order by n;
select count(*) filter (where passed) as passed, count(*) filter (where not passed) as failed, count(*) as total from t.results;
