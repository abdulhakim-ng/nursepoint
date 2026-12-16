-- NursePoint Academy Phase 3 - READ-ONLY checks for YOUR real Supabase project (change nothing). Compare with EXPECTED.
-- 1. EXPECTED: 5 rows (admins, course_enrollments, courses, departments, profiles), rowsecurity = true for all
select tablename, rowsecurity from pg_tables where schemaname = 'public' order by tablename;
-- 2. EXPECTED: anon has NO row for courses / course_enrollments; authenticated: courses DELETE,SELECT (INSERT/UPDATE are column-level); course_enrollments SELECT only
select grantee, table_name, string_agg(privilege_type, ', ' order by privilege_type) as privileges
from information_schema.table_privileges where table_schema = 'public' and table_name in ('courses', 'course_enrollments') and grantee in ('anon', 'authenticated')
group by grantee, table_name order by grantee, table_name;
-- 3. EXPECTED: exactly these 12 columns writable by website users on courses (no id, created_by, created_at, updated_at, published_at)
select column_name from information_schema.column_privileges
where table_schema = 'public' and table_name = 'courses' and grantee = 'authenticated' and privilege_type = 'UPDATE' order by 1;
-- 4. EXPECTED policies: courses x5 (select_student, select_admin, insert_admin, update_admin, delete_admin); course_enrollments x2 (select_own, select_admin)
select tablename, policyname, cmd from pg_policies where schemaname = 'public' and tablename in ('courses', 'course_enrollments') order by 1, 2;
-- 5. EXPECTED: only authenticated (and postgres) may run the five new functions; NO anon
select routine_name, string_agg(distinct grantee, ', ') as grantees from information_schema.routine_privileges
where routine_schema = 'public' and routine_name in ('enroll_in_course', 'cancel_my_enrollment', 'admin_set_enrollment_status', 'admin_course_stats', 'my_department_id')
group by routine_name order by routine_name;
-- 6. EXPECTED: bucket course-covers, public = true, file_size_limit 1048576, mime types jpeg/png/webp
select id, public, file_size_limit, allowed_mime_types from storage.buckets where id = 'course-covers';
-- 7. EXPECTED: 4 storage policies named course_covers_*_admin
select policyname, cmd from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname like 'course_covers%' order by 1;
-- 8. EXPECTED: still exactly 3 departments
select count(*) as departments from public.departments;
