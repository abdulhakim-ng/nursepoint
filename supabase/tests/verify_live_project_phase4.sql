-- NursePoint Academy - Phase 4 - READ-ONLY audit queries. Safe to run in the Supabase SQL Editor of the NURSEPOINT ACADEMY project after applying 0009-0011.
-- Every query only reads. Expected results are in the comments.
select relname, relrowsecurity as rls_on from pg_class where oid in ('public.books'::regclass,'public.book_purchases'::regclass,'public.book_access'::regclass,'public.reading_history'::regclass);  -- 4 rows, all true
select tablename, count(*) as policies from pg_policies where schemaname = 'public' and tablename in ('books','book_purchases','book_access','reading_history') group by 1 order by 1;  -- books 5, book_purchases 2, book_access 2, reading_history 1
select id, public, file_size_limit, allowed_mime_types from storage.buckets where id in ('book-files','book-covers');  -- book-files: public=false, 26214400, {application/pdf}; book-covers: public=true, 1048576
select policyname from pg_policies where schemaname = 'storage' and (policyname like 'book_files%' or policyname like 'book_covers%') order by 1;  -- 8 rows
select p.proname, has_function_privilege('anon', p.oid, 'execute') as anon_can_run, has_function_privilege('authenticated', p.oid, 'execute') as signed_in_can_run, has_function_privilege('service_role', p.oid, 'execute') as service_role_can_run
from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('book_access_allowed','can_access_book_file','save_reading_progress','admin_grant_book_access','admin_revoke_book_access','admin_book_stats','fulfil_book_purchase') order by 1;
-- anon_can_run must be false everywhere; fulfil_book_purchase: signed_in_can_run = false, service_role_can_run = true
select grantee, table_name, privilege_type from information_schema.table_privileges where table_schema = 'public' and table_name in ('book_purchases','book_access','reading_history') and grantee in ('anon','authenticated') order by 2,1;  -- authenticated: SELECT only; no anon rows
select count(*) as departments from public.departments;  -- still 3
