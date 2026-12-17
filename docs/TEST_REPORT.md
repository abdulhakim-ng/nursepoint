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

---
# Phase 4 tests (2026-12-16) - READ THIS BEFORE TRUSTING ANY NUMBER

**Real Supabase: NOT tested for Phase 4.** Migrations 0009-0011 have not been applied to your live project by this test run. Use `docs/LIVE_TEST_CHECKLIST_PHASE4.md` and `supabase/tests/verify_live_project_phase4.sql`.

## A. Local database tests: real PostgreSQL 16 + test-only imitation of Supabase auth/storage (NOT Supabase)
`supabase/tests/run_local_db_tests.sh` now runs three suites (output in `docs/test-results-database-local-postgres.txt`):
- Phase 2 regression: **79 passed, 0 failed.** Phase 3: **95 passed, 0 failed.**
- `rls_tests_phase4.sql` (migrations 0001-0011): **106 passed, 0 failed.** Covers: anon denied; student visibility by department/ALL/draft; students cannot insert/change/delete books or prices, fake purchases, fake access, or call admin/payment functions; free vs paid per product; Read Online and Download entitlements independent (download does not give read, read does not give download); product not offered; revoked, expired and wrong-department entitlements; deactivated student; private PDF objects readable only through the matching entitlement (read.pdf vs download.pdf); students cannot upload/delete files; other students' purchases/access/history invisible; the service-role payment hook (idempotent, amount and product checks, not executable by signed-in users); admin insert/edit/publish/unpublish/feature/delete rules; ISBN, price, year and cover-path constraints; publish needs a PDF.

## B. Frontend tests: headless Chrome + MOCKED supabase-js (NOT Supabase)
- `tests/run_mock_tests_phase4.py`: **126 passed, 0 failed** (`docs/test-results-mock-frontend-phase4.txt`). Covers admin add/edit/replace PDF and cover/publish/unpublish/feature/delete/search/filters/manual access, all file-type and size refusals, bookstore search and filters, prices and "Free"/"Not available" display, details page, download link request, access separation (including direct storage calls), the reader (page buttons, zoom, resume, progress saved, signed link only for read.pdf), My Books, dashboards, home page, login return, and layout at 360/390/430/768/1024/1440 px with no horizontal scrolling and no small tap targets on phones.
- Regression: Phase 2 mock suite **64/64**, Phase 3 mock suite **86/86**.
- The PDF reader was tested with a STAND-IN for PDF.js (a stub that records which page was drawn). Real PDF.js rendering of a real PDF was NOT tested here because this environment cannot download PDF.js. Please check the reader on your phone (checklist items 14-15).

## C. Phase 1 regression
30 pages, no broken links, no JavaScript errors. The Phase 1 demonstration (sample) books were intentionally removed.

## D. Not tested
Real Supabase for Phase 4 (migrations, storage, RLS, signed links), real PDF.js rendering, large-file uploads on a real network, real phones, payments (not built).

## Payments phase (Phase 5)
Local PostgreSQL suite 168/168; Edge Function handlers vs local PostgreSQL + FAKE Paystack 79/79; mock-frontend 79/79 (Phase 2-4 mock suites 64/86/126, all passing). Real Supabase, Paystack Test Mode and Live Mode: NOT performed. Details: `PHASE5_REPORT.md`.
