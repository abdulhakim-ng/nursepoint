# Phase 2 Test Report

## UPDATE 2026-12-15: live Supabase verification (project "NURSEPOINT ACADEMY")
After the owner created a separate Supabase project and ran migrations 0001-0005:
- **Checked by Claude through the Supabase connector (read-only queries):** 3 tables with RLS on; exactly 3 departments; 10 policies as listed in SECURITY_REPORT.md; functions executable only by `authenticated`; `anon`/`authenticated` have no `private` schema usage; student UPDATE limited to 4 columns; both auth.users triggers present. After a real registration: the profile row was created correctly (department, level, status) and the account was confirmed. First admin created with `private.bootstrap_first_admin`.
- **Run by the owner on the published site (https://abdulhakim-ng.github.io/nursepoint/), results reported by the owner (not independently observed by Claude):** registration, email confirmation, login, dashboard data and profile edit, logout/protected route, admin login and overview, deactivate and reactivate a student, plus the five remaining checks (password reset, wrong password, duplicate registration, student blocked from admin pages, phone check).
- **Still not done:** custom SMTP, CAPTCHA, vendoring supabase-js with SRI, load testing.
The sections below are the original pre-deployment tests (local PostgreSQL + mock frontend).

## Original note (before live project existed)
At that time no real Supabase project was reachable, so sections A-B below used a local PostgreSQL stub and a mock client.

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
