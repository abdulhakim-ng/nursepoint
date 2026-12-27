# Event Center - Stage E1 completion report (branch `event-center`, LOCAL ONLY)

Not merged, not deployed, no live migration, no production data touched, no paid service. E2-E7 NOT started.

## Implemented
Events foundation: create, edit, cancel, start, end; Scheduled / Live / Ended / Cancelled; primary host nomination; restriction by department / programme / level (default all active students); configurable participant limit (default 150, maximum 200) and chat retention (default 90 days) stored for later stages; event history foundation (admin publishes an approved record, students see only published records); activity log; premium design system; admin Event Center page and student Events, Event Details (with live-event layout) and Event History pages. TEXT ONLY: nothing about audio, video, voice or recording exists.

## Database (migration 0023, rollback in `supabase/rollback/0023_rollback.sql`)
New only: tables `events`, `event_audit_log`; private helpers `event_audit`, `event_eligible`, `event_json`; functions `admin_save_event`, `admin_set_event_host`, `admin_start_event`, `admin_end_event`, `admin_cancel_event`, `admin_set_event_history`, `admin_events`, `admin_event_overview`, `admin_event_hosts`, `admin_event_audit`, `my_events`, `my_event`, `event_history`. No existing object changed (proved by a before/after catalogue comparison in the test).

## Files
Created: migrations/0023_event_center_e1.sql, rollback/0023_rollback.sql, tests/rls_tests_events.sql, tests/run_mock_tests_events.py, assets/css/event-center.css, assets/js/{event-common,admin-event-center,events,event-details,event-history}.js, admin-event-center.html, events.html, event-details.html, event-history.html, docs/EVENT_CENTER_DESIGN_SYSTEM.md, docs/EVENT_CENTER_E1_REPORT.md (+ the feasibility report).
Modified: 26 existing pages (ONLY the navigation line: an "Event Center" link in admin pages, an "Events" link in student pages; verified by diff, 1 line each), tests/mock-supabase.js (Event Center mock added), supabase/tests/run_local_db_tests.sh (new suite registered).
Untouched: CBT, exams, result release, certificates, Hall of Fame, payments/Paystack, books/book_access, Edge Functions, secrets, ILMI & LAW HUB.

## Test results (local; PostgreSQL on this machine and a MOCKED Supabase, not live)
- New DB/RLS suite: 104/104 (students cannot create/edit/start/end/cancel or write tables directly; anon blocked; deactivated student blocked; restrictions by department/programme/level; hidden events look identical to missing ones; lifecycle rules; host rules; history visibility; audit; no existing object changed; rollback clean).
- New browser suite: 53/53 (admin and student, desktop, 360 px phone: no horizontal scroll, 44 px tap targets, XSS-safe titles, access control, live layout, history publish/hide, activity log).
- Regression: mock suites 64, 86, 126, 79, 57, 84, 21, 84, 82, 83 all pass; DB suites 79, 95, 106, 168, 93, 155, 158, 152, 158, 39 all pass; Paystack function tests 79/79; e-mail function tests 49/49. 0 failures.

## Known limits / remaining
- No real-browser test on a physical Android device and no live Supabase test (not allowed yet); mobile checks used a 360 px emulated viewport.
- Registration/attendance, participant count, announcements, chat, awards, certificates, feedback are later stages; the live layout says so in plain words.
- Student pages refresh every 30 s (no Realtime until E6).
- Any administrator may nominate the host (the platform has a single admin role).
- Screenshots were reviewed locally (not committed).
