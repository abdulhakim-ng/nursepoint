# Apply the Phase 3 database changes to YOUR Supabase project

Do this in the project **NURSEPOINT ACADEMY** (never in another project). The three files only ADD tables, functions and policies. They do not change or delete anything from Phase 2, so students and admins can keep using the site while you apply them.

Cost: nothing extra. Courses, enrollments and cover pictures fit in the Free plan (check the current storage and database limits on supabase.com/pricing; cover pictures are shrunk to roughly 50-150 KB each by the website).

## Steps (SQL Editor > New query > paste > Run, one file at a time, in this order)
1. `supabase/migrations/0006_courses_tables.sql`  - creates `courses` and `course_enrollments`.
2. `supabase/migrations/0007_courses_rls_functions.sql` - turns on Row Level Security and creates the secure functions.
3. `supabase/migrations/0008_course_cover_storage.sql` - creates the `course-covers` picture bucket (public read, admin-only write, 1 MB, images only).

Each must end with "Success". If Supabase warns about "destructive operations" (because of `revoke`), choose **Run this query**: nothing is deleted. If a file fails, stop and send a screenshot; do not run the next one.

## Check
Run `supabase/tests/verify_live_project_phase3.sql`, query by query, and compare with the EXPECTED lines. Then follow `docs/LIVE_TEST_CHECKLIST_PHASE3.md`.

## Publishing the website changes
The new pages (`admin-courses.html`, `admin-enrollments.html`, `my-courses.html`, `course.html`) and the updated dashboards are in the delivered ZIP / the `phase-3-courses` branch of your GitHub repository. Merge the branch into `main` only AFTER the three migrations above succeeded, so the live site and the database match.
