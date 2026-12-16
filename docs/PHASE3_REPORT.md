# Phase 3 - Department and Courses Management System

## What was built (all on top of Phase 2; nothing removed)
- **Database:** `courses` and `course_enrollments` (migrations 0006-0008, numbered, existing migrations untouched), RLS on both tables, secure functions for enrollment, cover-picture bucket.
- **Admin:** `admin-courses.html` (add, edit, publish/unpublish, archive, delete safely, department or all departments, level, duration, description, objectives, status, cover upload, enrollment open/closed, approval required, search and filters), `admin-enrollments.html` (view enrolled students, approve, complete, deactivate, re-activate, search/filter), admin dashboard statistics (total/published/unpublished/archived courses, courses by department, enrollment counts), a section menu.
- **Student:** `my-courses.html` (available courses, my enrolled courses, search by title/code, department filter, enroll), `course.html` (details, objectives, enrollment status, enroll/cancel), dashboard section with real figures and progress status.
- **Departments:** still exactly three (General Nursing, Community Nursing, Midwifery); courses reference the existing `departments` table.
- All statistics come from database queries; no sample or fake course data is shipped.

## Design decisions to review
- Course status: Draft (= unpublished), Published, Archived.
- Enrollment is instant ("Active") unless the course has "needs approval" ticked, then it starts as "Pending" until an admin approves.
- Students can cancel their own enrollment and re-enroll; only admins can mark Completed.
- Courses with enrollments cannot be deleted; archive them.

## New files
admin-courses.html, admin-enrollments.html, my-courses.html, course.html; assets/js/courses-common.js, admin-courses.js, admin-enrollments.js, my-courses.js, course.js; supabase/migrations/0006_courses_tables.sql, 0007_courses_rls_functions.sql, 0008_course_cover_storage.sql; supabase/tests/rls_tests_phase3.sql, verify_live_project_phase3.sql; tests/run_mock_tests_phase3.py; docs/APPLY_PHASE3_MIGRATIONS.md, LIVE_TEST_CHECKLIST_PHASE3.md, PHASE3_REPORT.md, test-results-mock-frontend-phase3.txt.

## Modified files
admin-dashboard.html, dashboard.html, assets/css/styles.css, assets/js/admin.js, assets/js/dashboard.js, supabase/tests/local_supabase_stub.sql, supabase/tests/run_local_db_tests.sh, tests/mock-supabase.js, tests/run_mock_tests.py, docs/SECURITY_REPORT.md, docs/TEST_REPORT.md, docs/test-results-*.txt, README.md.

## Not done / not verified
- Live Supabase verification of Phase 3 (yours to run).
- Lecture notes, books, past questions, CBT and payments belong to later phases (not started). Phase 4 has not been started.
- Recommended before public launch (from Phase 2, still open): custom SMTP, CAPTCHA, vendoring supabase-js with SRI.

## Cost
No paid service introduced. Storage for cover pictures is included in the Supabase Free plan (check current limits); pictures are shrunk in the browser to keep usage small.
