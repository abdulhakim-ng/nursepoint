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
