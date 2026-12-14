# Phase 2 - Features and Authentication Report

## Completed (built and tested as described in TEST_REPORT.md)
- Separate-project Supabase connection layer (publishable key only), 5 SQL migrations, RLS.
- Departments table seeded with exactly 3 departments; registration stores the chosen department.
- Student registration, email-verification flow, login, logout, forgot/reset password.
- Protected student dashboard with real name, email, department, institution, level, status; editable phone/name/institution/level.
- Coming-soon cards (no fake data): Books, Lecture Notes, Study Guides, Past Questions, CBT Practice, Notifications, Reading History.
- Separate admin login (backend-enforced), first-admin bootstrap, admin overview with real counts, student list with search, department/status filters, profile view, activate/deactivate.
- Mobile layout checks at 360/390/430/768/1024/1440 px.

## Authentication implementation
PKCE flow via supabase-js; session persisted by the library; guards call `auth.getUser()` (server-validated); admin status from `rpc('is_admin')`; deactivation sets the DB status and bans the auth user; redirects after login limited to `dashboard.html`.

## Not completed / not verified
- Live Supabase verification (yours to run, checklist provided).
- Custom SMTP, CAPTCHA, vendored supabase-js with SRI (recommended pre-launch).
- Adding further admins through the UI (done manually in SQL by design).
- Everything in Phase 3 (not started).

## Future cost notes
Phase 2 needs no paid service. Possible later costs: custom SMTP beyond a provider's free tier, Supabase paid plan (no auto-pause, higher limits), custom domain. None were implemented without your approval.
