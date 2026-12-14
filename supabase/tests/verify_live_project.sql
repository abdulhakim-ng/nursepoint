-- NursePoint Academy - READ-ONLY checks to run in the SQL Editor of YOUR REAL Supabase project after applying the migrations.
-- Nothing here changes data. Compare each result with the "EXPECTED" line.

-- 1. EXPECTED: three rows (admins, departments, profiles), rowsecurity = true for all
select tablename, rowsecurity from pg_tables where schemaname = 'public' order by tablename;

-- 2. EXPECTED: 3 departments: community-nursing, general-nursing, midwifery
select slug, name, is_active from public.departments order by slug;

-- 3. EXPECTED (anon): only departments / SELECT.   EXPECTED (authenticated): admins SELECT; departments DELETE, INSERT, SELECT, UPDATE; profiles SELECT
select grantee, table_name, string_agg(privilege_type, ', ' order by privilege_type) as privileges
from information_schema.table_privileges
where table_schema = 'public' and grantee in ('anon', 'authenticated')
group by grantee, table_name order by grantee, table_name;

-- 4. EXPECTED: authenticated may UPDATE exactly: full_name, institution, level_of_study, phone (on profiles)
select column_name from information_schema.column_privileges
where table_schema = 'public' and table_name = 'profiles' and grantee = 'authenticated' and privilege_type = 'UPDATE' order by 1;

-- 5. EXPECTED: policies listed in docs/SECURITY_REPORT.md (departments x5, profiles x3, admins x2) and no others
select tablename, policyname, cmd, roles from pg_policies where schemaname = 'public' order by tablename, policyname;

-- 6. EXPECTED: no row has anon in the grantee list; is_admin / is_active_student / admin_set_student_status only for authenticated (and postgres/service_role)
select routine_name, string_agg(distinct grantee, ', ') as grantees
from information_schema.routine_privileges
where routine_schema = 'public' and routine_name in ('is_admin', 'is_active_student', 'admin_set_student_status')
group by routine_name order by routine_name;

-- 7. EXPECTED: false, false (website users cannot use the private schema)
select has_schema_privilege('anon', 'private', 'usage') as anon_private, has_schema_privilege('authenticated', 'private', 'usage') as auth_private;

-- 8. EXPECTED: on_auth_user_created and on_auth_user_email_changed exist
select tgname from pg_trigger where tgrelid = 'auth.users'::regclass and not tgisinternal order by 1;

-- 9. After creating your first admin: EXPECTED exactly 1 active admin (your own email)
select email, is_active from public.admins;
