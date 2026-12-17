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

---
# Phase 4 - Books and bookstore: database security report

## New tables (migration 0009) and who can do what (migration 0010)
| Table | Students | Admins | anon (logged out) |
|---|---|---|---|
| `books` | read published books of own department or ALL departments | read all, insert, update (listed columns only), delete | nothing |
| `book_purchases` | read OWN rows only | read all | nothing |
| `book_access` | read OWN rows only | read all | nothing |
| `reading_history` | read OWN rows only | nothing | nothing |
Nobody can INSERT/UPDATE/DELETE the last three tables from the browser: they have SELECT only. Every change goes through a function.

## Separate Read Online and Download
Two independent products per book: `read_enabled`/`read_price` and `download_enabled`/`download_price`. `book_access` has one row per student, per book, per product. `public.book_access_allowed(book, mode)` is the single decision: admin, or an active student of the right department, book published, product enabled, and the product is free (price 0) or the student has an active, unexpired entitlement for THAT product. A Read Online entitlement never grants Download and the reverse.

## PDFs (migration 0011)
- Bucket `book-files` is PRIVATE (no public URL). Two copies per book: `<book_id>/read.pdf` and `<book_id>/download.pdf`, so the two products can be authorised separately by the storage policy `book_files_select` (calls `can_access_book_file`, which parses the file name strictly and asks `book_access_allowed`).
- Only admins can upload, replace or delete. Only `application/pdf`, 25 MB maximum; the admin page also checks the `%PDF-` file signature.
- Students receive only short-lived signed links (reader: 5 minutes for read.pdf; download: 60 seconds for download.pdf).
- Covers are in a PUBLIC bucket `book-covers` (admin-only writes). Trade-off: anyone who knows a cover's random file name can view that picture. Covers are not secret.

## Payments hook (nothing is simulated)
`fulfil_book_purchase(...)` creates a paid purchase record and the entitlement. It is executable by `service_role` ONLY (not anon, not signed-in users), checks the book is published, the product is offered, the amount is not below the price, and is idempotent by transaction reference. No page in Phase 4 calls it. The Payments phase will call it from a server (Edge Function) after the payment provider has verified a payment. The service-role key must live only in that server's secrets, never in the website files.
`admin_grant_book_access` / `admin_revoke_book_access` let an admin grant or revoke a product manually (recorded as `source = admin_grant`, not a payment).

## Privilege escalation review
Students cannot: change prices, add/edit/delete books, create or alter purchases or entitlements, call admin or payment functions, upload to or delete from either bucket, read another student's purchases/access/history, or fetch a file of a book that is unpublished, belongs to another department, has no entitlement, or has an expired/revoked entitlement. All of this is covered by `supabase/tests/rls_tests_phase4.sql`. Functions are `SECURITY DEFINER` with `search_path = ''`; execute rights are revoked from `public`, `anon` and `authenticated` and granted back only where needed.

## Honest limits
1. A reader that shows a PDF in the browser must receive the reading file, so a determined person with Read Online access could still save or screenshot what they see. What the system guarantees is that Read Online access never gives the Download file, a download link, or any other book's file. This cannot be made absolute for any online reader.
2. A student who loses access (price raised from free to paid, revoked) loses new file requests at once, but a signed link already issued works until it expires (60 seconds to 5 minutes).
3. PDF.js is loaded from the jsDelivr CDN without an integrity hash (as is supabase-js already). A later hardening step is to host both files in the repository with pinned hashes.
4. Books and covers are visible to signed-in users only; the public home page shows a log-in prompt instead of books.

## Payments phase (Phase 5)
Secret key only in Edge Function secrets; server-side price/fee; verification with Paystack before access; signed idempotent webhook; students cannot write purchases; live key refused until approved; Read Online never grants download. See `PHASE5_REPORT.md` section 4.
