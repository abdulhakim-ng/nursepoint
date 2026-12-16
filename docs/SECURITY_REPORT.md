# NursePoint Academy - Phase 2 Security Report

## Rules followed
- Only the Project URL and the *publishable* key may appear in `assets/js/supabase-config.js` (empty until you fill it). The code refuses `sb_secret_...` keys and JWTs with role `service_role`.
- No admin password exists anywhere in the source. The first admin is made by you, in the SQL Editor, from an account you registered yourself.
- Nothing connects to, or reuses, the ILMI & LAW HUB database. A separate Supabase project is required.

## Tables
| Table | Purpose |
|---|---|
| `public.departments` | The 3 departments (General Nursing, Community Nursing, Midwifery), seeded exactly. |
| `public.profiles` | One row per student: full_name, email, phone, institution, department_id, level_of_study, account_status, timestamps. |
| `public.admins` | Administrators. Cannot be written from the website at all. |
| `auth.users` | Supabase-managed accounts (passwords, email confirmation). |

## RLS policies (all in 0004_rls_policies.sql; RLS enabled on all 3 tables, everything revoked first)
| Table | Policy | Who / what |
|---|---|---|
| departments | departments_read_active | anyone: SELECT active rows |
| departments | departments_read_all_admin | admins: SELECT all |
| departments | departments_insert_admin / _update_admin / _delete_admin | admins only |
| profiles | profiles_select_own | a student reads only their own row |
| profiles | profiles_select_admin | admins read all |
| profiles | profiles_update_own_active | an ACTIVE student updates own row; column grant limits this to full_name, phone, institution, level_of_study |
| admins | admins_select_own | an admin reads own row |
| admins | admins_select_all_admin | admins read all |
No INSERT/DELETE policy on profiles (rows are created only by the signup trigger) and no write policy on admins.

## Privilege-escalation review
- **Self-promotion to admin:** impossible from the website: no write grant or policy on `admins`; `is_admin()` reads the table, not user metadata. Signup metadata keys such as `role`, `is_admin`, `account_status` are ignored by the trigger (tested).
- **Changing own status/department/email:** blocked by column-level UPDATE grants (tested).
- **Tampered department at signup:** unknown/inactive slug raises an error and no account profile is created (tested).
- **Admin RPC `admin_set_student_status`:** SECURITY DEFINER, `search_path = ''`, checks `is_admin()` inside, refuses admin targets, sets `banned_until` so deactivated users cannot even sign in.
- **Deactivated admin / student:** loses access immediately (tested).
- **Bug found and fixed during review:** Supabase's default privileges grant EXECUTE on new functions to `anon` explicitly, so `revoke ... from public` was not enough: anonymous visitors could call `is_admin()` and the status RPC. Fixed with `revoke all ... from public, anon, authenticated` then a grant to `authenticated` only; retested (79/79). Run `verify_live_project.sql` query 6 on the real project to confirm the same on your side.
- **Private schema:** `private.*` functions are not reachable by website roles.

## Known trade-offs / residual risks
1. **Account enumeration:** registration tells a visitor when an email already exists (better usability). Password reset uses a neutral message. Mitigation: CAPTCHA + rate limits (see setup guide). Say if you prefer the stricter behaviour.
2. **supabase-js from a CDN:** version is pinned but has no Subresource-Integrity hash. Vendoring the file with an SRI hash is recommended before launch.
3. **Client-side guards are convenience only.** The real protection is RLS/RPC in the database.
4. **Email limits:** built-in Supabase email is for testing only; set custom SMTP before launch.
5. **Not tested against a real Supabase project** (see TEST_REPORT.md).

---
# Phase 3 additions (courses and enrollments)

## New tables
| Table | Purpose |
|---|---|
| `public.courses` | Course catalogue. `department_id` is set for one department; `applies_to_all = true` (with no department) for all departments. Status: draft / published / archived. |
| `public.course_enrollments` | One row per student per course (unique), status pending / active / completed / cancelled. |
| `storage.objects` (bucket `course-covers`) | Cover pictures. Public read, admin-only write, 1 MB, JPEG/PNG/WebP only. |

## RLS and grants (migrations 0006-0008; all default Supabase grants removed first)
| Object | Rule |
|---|---|
| courses (anon) | no access at all |
| courses SELECT (student) | `courses_select_student`: only an ACTIVE student, only `published`, only own department or `applies_to_all` |
| courses SELECT/INSERT/UPDATE/DELETE | `courses_*_admin`: administrators only |
| courses columns | website users can write only 12 columns; `id`, `created_by`, `created_at`, `updated_at`, `published_at` are set by the database (trigger) and cannot be written |
| course_enrollments | SELECT own rows (`enrollments_select_own`) or all rows for admins; NO insert/update/delete grants for anyone from the website |
| `enroll_in_course` | SECURITY DEFINER; checks logged in, active student, published course, enrollment open, department matches or all-departments, no duplicate (a cancelled row is re-opened, not duplicated) |
| `cancel_my_enrollment` | only the caller's own pending/active enrollment |
| `admin_set_enrollment_status`, `admin_course_stats` | administrators only (checked inside the function) |
| storage `course-covers` | insert/update/delete/select policies require `public.is_admin()` |
All functions: `set search_path = ''`, EXECUTE revoked from `public, anon, authenticated`, then granted to `authenticated` only (the Phase 2 bug lesson applied from the start).

## Privilege-escalation review (Phase 3)
- Students cannot create, edit, publish, delete or archive courses (RLS + column grants; tested: 0 rows affected / error 42501).
- Students cannot enroll in unpublished, archived, other-department or closed courses, cannot insert/update/delete enrollment rows directly, cannot cancel another student's enrollment, cannot complete their own enrollment, cannot reach admin functions (all tested).
- Department cannot be changed through enrollment (enrollment functions never write `profiles`; Phase 2 column grants still block `department_id`).
- Nobody can make themselves an administrator (no write path to `admins`).
- A deactivated student sees no courses and cannot enroll.
- A course with enrollments cannot be deleted (ON DELETE RESTRICT); archive it instead. Deleting a student's auth account removes their enrollments (CASCADE).
- Cover paths are validated (no `..`, no folders outside the bucket pattern, image extensions only).

## Known trade-offs (Phase 3)
1. **Cover images are public.** Anyone who knows the long random file name can open a cover picture, even of an unpublished course. The course list itself stays protected, so students are never given the file name of an unpublished course. Covers are not confidential. If you later want private covers we would switch to signed URLs (still free).
2. Archived courses keep reserving their course code.
3. If an admin moves a course to another department, existing enrollments stay (history is kept).
4. The student course list loads up to 500 courses and searches in the browser, which is fine for a department catalogue; very large catalogues would need server-side paging.
5. Real-Supabase behaviour (storage policies on a real project, email, CDN) is unverified until you run `docs/LIVE_TEST_CHECKLIST_PHASE3.md`.
