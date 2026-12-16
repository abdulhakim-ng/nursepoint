# Phase 2 Test Report

## IMPORTANT: what was and was NOT tested
**NO test was run against a real Supabase project.** The development environment has no network access to Supabase, so none could be created. Real Supabase behaviour (email delivery, confirmation/reset links, redirect URLs, CDN loading of supabase-js, hosted Auth rules) is **UNVERIFIED** until you run `docs/LIVE_TEST_CHECKLIST.md`.

## A. Database / RLS tests: REAL PostgreSQL 16, STUBBED Supabase auth
Script: `supabase/tests/run_local_db_tests.sh` (output: `docs/test-results-database-local-postgres.txt`). The five real migrations run on a temporary local PostgreSQL; only the `auth` schema, roles and default grants are imitated by `local_supabase_stub.sql`.
**Result: 79 passed, 0 failed.** Covers: seed data; signup trigger (valid, invalid and tampered department, metadata privilege injection ignored); anon/student/admin permissions; column-level update limits; admin RPC; deactivate/reactivate incl. banned_until; deactivated student and admin; first-admin bootstrap rules; grant/RLS/private-schema audits.

## B. Frontend tests: headless Chrome (Playwright) with a MOCK supabase-js
Script: `tests/run_mock_tests.py` with `tests/mock-supabase.js` (output: `docs/test-results-mock-frontend.txt`). The mock imitates the Supabase API in memory, so these tests prove the page logic, not Supabase itself.
**Result: 63 passed, 0 failed.** Covers: register (incl. duplicate, validation, tampered department), login (unconfirmed + resend, wrong password, success, safe `next`), dashboard real data, session reload, profile edit, protected routes, logout, password reset (neutral message, weak password, expired link), admin login/overview/list/search/filter/view/activate/deactivate, student refused at admin pages, deactivated users refused, missing-config behaviour, secret-key refusal, no secrets in files, no JS errors, no horizontal overflow or tiny tap targets at 360/390/430/768/1024/1440 px on all auth/dashboard pages.

## C. Phase 1 regression
22 pages, no broken links, Midwifery in every menu, dropdown keyboard use, no JS errors, no overflow. Only exception: the book Read/Download buttons are deliberately 36 px (your request for smaller buttons).

## D. Not tested
Real Supabase project; real emails; real devices (only emulated viewports); load/performance; CAPTCHA.


---
# Phase 3 tests (2026-12-15) - READ THIS BEFORE TRUSTING ANY NUMBER

**Real Supabase: NOT tested for Phase 3.** The three Phase 3 migrations have not been applied to your live project, so no live test could be run. Use `docs/LIVE_TEST_CHECKLIST_PHASE3.md`.

## A. Local database tests: real PostgreSQL 16 + test-only imitation of Supabase auth/storage (NOT Supabase)
`supabase/tests/run_local_db_tests.sh` runs two suites on a throwaway local cluster (output: `docs/test-results-database-local-postgres.txt`):
- `rls_tests.sql` (Phase 2 regression, migrations 0001-0005): **79 passed, 0 failed.**
- `rls_tests_phase3.sql` (migrations 0001-0008): **95 passed, 0 failed.** Covers: department visibility rules for GN/MW/CN students and a deactivated student; anon denied everywhere; students cannot create/edit/publish/delete courses; admin creates/edits/publishes/unpublishes/archives/deletes; duplicate codes (any case/spaces), department-scope, level, duration, status, objectives, code, title, cover-path constraints; protected columns; enrollment (success, duplicate, other department, draft, archived, closed, approval-required, all-departments, direct insert/update/delete refused, re-enroll after cancel without duplicate row, cannot cancel others, cannot cancel completed); admin approve/complete/cancel/re-activate, invalid status; course with enrollments cannot be deleted; statistics equal real rows; storage bucket settings and admin-only upload; privilege audits.

## B. Frontend tests: headless Chrome + MOCKED supabase-js (`tests/mock-supabase.js`; NOT Supabase)
- `tests/run_mock_tests.py` (Phase 2 regression): **64 passed, 0 failed.**
- `tests/run_mock_tests_phase3.py`: **86 passed, 0 failed** (`docs/test-results-mock-frontend-phase3.txt`). Covers every item of the Phase 3 test list: admin course create/edit/publish/unpublish/archive/delete, department assignment (one and all), cover upload/removal, search and filters (admin and student), student visibility per department, enrollment, duplicate prevention, cancel and re-enroll, approval flow, unauthorised and cross-department rejection, page guards, dashboard figures, admin enrollment management, and layout at 360/390/430/768/1024/1440 px (no horizontal scrolling, no tap targets under 36 px on phone widths, no JavaScript errors).
- A real bug was found by these tests and fixed: the department list in the course form showed every department twice.
- The Phase 2 config test was updated: the shipped `supabase-config.js` now holds your real URL and publishable key, so the "not connected" behaviour is tested with an empty settings file instead; a new check confirms the shipped file holds only an `sb_publishable_` key.

## C. Phase 1 regression
26 pages, no broken links, no overflow, no JavaScript errors, Midwifery in all menus, keyboard dropdown works.

## D. Not tested
Real Supabase for Phase 3 (migrations, storage, RLS), real emails, real phones (emulated viewports only), CAPTCHA, load.

## Phase 3 - live results (owner-reported, 2026-12-16)
Migrations 0006-0008 were applied to the NURSEPOINT ACADEMY Supabase project and verified read-only (RLS on both tables, 7 table policies, 4 storage policies, `course-covers` bucket, no anon access, no direct client writes to `course_enrollments`).
The owner then ran the live checklist (`LIVE_TEST_CHECKLIST_PHASE3.md`) on the deployed site and reported that everything worked correctly (course create/publish/unpublish, enrollment open/closed, approval on/off). These live results were run by the owner and are reported by them; they were not run by Claude.
