# NURSEPOINT ACADEMY - Event Center Stages E2-E7: Final Report

Branch: `event-center` (local development only). **Nothing was merged to `main`, deployed, applied to the live Supabase project, or changed in production data/configuration.** No paid service was enabled. ILMI & LAW HUB was not touched. No e-mail was sent.

## 1. Summary of E2-E7

| Stage | What was built |
|---|---|
| E2 Participants & attendance | Registration/cancel, check-in/out, heartbeat (45 s; stale after 3 min), attendance records separate from live Presence counts, department/programme/level audience, cap (default 150, max 200) enforced in the database with a clear "room is full" notice, admin stats, participant list, add/remove/check-out, attendance summary written when an event ends. |
| E3 Awards | Private drafts; kinds Book / Lecture note / Study guide (reuse `book_access` with `source='admin_grant'`), CBT recognition (recognition only), Recognition, Certificate (created only by E5). Only the host publishes, only while the event is live. Grants only the named student; idempotent; revoke removes only what the award created. Name modes full/display/anonymous (Hall of Fame hidden = anonymous). Scores hidden unless the admin enables them per award. |
| E4 Winner collection | Released exams only; Top-N or minimum-percentage; competition ranking (1,1,3); admin must confirm/reject every candidate, confirm the list, then prepare drafts; criteria saved in the audit log; "result changed since collection" guard; students never see other students' results. |
| E5 Event certificates | Separate tables/numbers (`NPE-YYYY-XXXXXXXXXX`), 64-hex verification tokens, drafts, admin name correction, approval = publication, revoke. Students see only their own; public QR page `verify-event-certificate.html` returns limited data (name, number, event, achievement, dates, status). CBT certificate tables/workflows/QR untouched. |
| E6 Live text chat | Private Realtime channel `event:<id>` (database-authorised), server-side submission only, eligible + registered + checked-in only, admin ON/OFF, delete, mute/unmute, announcements, 500-character limit, 1 message / 2 s rate limit, history on join/reconnect, 7 s polling fallback (30 s safety poll while connected), 90-day retention, transcripts admin-only until approved. Text only: no audio/video/voice/recording. |
| E7 Feedback & history | Feedback (organisation rating required, chat/awards optional, suggestions), attendees only after the event ended, anonymous admin summary, event record for students once the admin publishes history (attendance numbers, announcements, awards, approved transcript). |

Frontend: student room (`event-room.js`) inside `event-details.html`; admin room `admin-event-room.html` (tabs Participants, Awards, Winners, Certificates, Chat, Feedback); `my-event-certificates.html`; `verify-event-certificate.html`. Design: reuses the E1 Navy/Gold/White system, mobile-first.

## 2. Files

Created: `assets/js/event-realtime.js`, `event-room.js`, `admin-event-room.js`, `event-certificate-render.js`, `my-event-certificates.js`, `verify-event-certificate.js`; `admin-event-room.html`, `my-event-certificates.html`, `verify-event-certificate.html`; tests `tests/pgbridge.py`, `tests/run_mock_tests_events_e2e7.py`, `supabase/tests/events_common.sql`, `pg_bridge_setup.sql`, `rls_tests_events_e2.sql`..`e7.sql`; screenshots in `docs/event-center-screenshots/`.
Modified: `assets/js/event-common.js` (messages), `event-details.js` (mounts the room), `admin-event-center.js` ("Open event room" link), `assets/css/event-center.css`, `events.html`, `event-details.html`, `event-history.html`, `admin-event-center.html` (icons/scripts/links), `tests/mock-supabase.js` (test-only: PostgreSQL bridge hook + mock Realtime channel), `tests/run_mock_tests_events.py` (two E1 expectations updated for the new room text), `supabase/tests/run_local_db_tests.sh`.
No existing payment, CBT, exam, result-release or certificate file was changed.

## 3. Migrations and rollbacks (all new, none applied live)

`0024_event_center_e2_participants` ... `0029_event_center_e7_feedback_history`, with `supabase/rollback/0024_rollback.sql` ... `0029_rollback.sql`. Each rollback was tested: removes only that stage's objects and leaves earlier functions byte-identical.

## 4. New objects

| Migration | Tables | Functions | Policies | Triggers |
|---|---|---|---|---|
| 0024 | event_registrations, event_attendance | 17 | 4 (2 admin SELECT + 2 guarded `realtime.messages`) | events_close_attendance |
| 0025 | event_awards | 12 | 1 | - |
| 0026 | event_winner_runs, event_winner_candidates | 7 | 2 | - |
| 0027 | event_certificates | 12 | 1 | - |
| 0028 | event_messages, event_chat_mutes, event_transcripts | 17 | 3 | - |
| 0029 | event_feedback | 6 | 1 | - |

All tables: RLS on, admin-only SELECT, no client write grants; every write goes through SECURITY DEFINER functions with `search_path=''` and server-side authorisation; audit rows for sensitive actions; indexes and foreign keys. Only `verify_event_certificate` is callable by anon.

## 5. Security / privacy test results (real SQL on local PostgreSQL with a Supabase-like stub)

All Event Center DB suites: 0 failures - E1 104, E2 76, E3 51, E4 38, E5 43, E6 63, E7 24. They cover RLS, grants, anon execute, search_path, cap under lock, eligibility, rate limit, mute, soft delete, no double award/certificate, no access without publication, privacy (no e-mail/phone/ids in student or public views), deactivated students excluded, rollback integrity, CBT tables unchanged.

## 6. Browser and mobile test results

`tests/run_mock_tests_events_e2e7.py`: **107/107 passed** (real Chromium, real pages; Supabase auth mocked; every event database call executed on a real local PostgreSQL). Covers registration, join, full room, audience restriction, admin room (six tabs), awards, winners, certificates (view, PDF download, QR page valid/invalid/revoked), ended-event record, transcript, feedback, access control (student sent away from admin pages), XSS-safe rendering. Layout checks at 360 px and 320 px (live room, certificates page, events page, all six admin tabs) and desktop: no horizontal overflow; room controls >= 44 px. Defects found and fixed during testing: 360 px overflow of the live room/admin chat form, an async null error when leaving the room. E1 browser suite: 53/53.

## 7. Realtime and chat test results

Tested: chat ON/OFF broadcast, send/receive, own-message style, deletion propagation, mute, announcements, polling fallback when Realtime is unavailable (delivers within ~8 s), channel error -> polling -> recovery, history on join, server rate limit, 500-character limit, non-joined student refused. Realtime was **simulated**: the database's own `realtime.send` output was captured from the local stub and replayed to pages through a mock channel. **Live Supabase Realtime (private-channel authorisation on `realtime.messages`, Presence) was not tested here** and must be verified after deployment. The 45 s heartbeat was verified at database level, not waited out in the browser.

## 8. Award and certificate tests

Draft invisible to students; publish grants access only to the named student; repeat publish creates no duplicates; revoke removes only award-created access (rows set to `revoked`); winners ranking with ties, deactivated student excluded, confirmation required before drafts, criteria in audit; certificate drafts invisible, name correction, approval, student sees own only, preview with QR and PDF download, public verification valid/invalid/revoked with no private data.

## 9. Regression results (all local)

Mock frontend suites: 64, 86, 126, 79 (payments), 57, 84, 84 (stage 1), 82 (stage 2), 83 (stage 3), 21 (release), 53 (E1). DB suites: 79, 95, 106, 168, 93, 68, 115, 155, 158, 152, 158, 39 plus all Event Center suites - 0 failures. Paystack function tests 79/79; e-mail function tests 49/49. Covers auth, dashboards, registration/profiles, departments/programmes/levels/courses, bookstore and access, Paystack (Test Mode), CBT practice, scheduled exams, results/release, CBT certificates/QR, Hall of Fame, existing e-mail functions.

## 10. Supabase Free Plan implications (no cost incurred; nothing enabled)

- Realtime: 200 concurrent connections project-wide (admins count too; the admin room uses polling, not Realtime). Default room cap 150, hard max 200 - a large event leaves little headroom for other users; keep the cap <= ~150.
- Realtime messages 2 M/month and 100 msgs/s: chat at 1 msg/2 s per student is within limits for one event at a time.
- Database 500 MB (live ~17 MB): chat text, attendance and feedback are small; 90-day retention job keeps chat bounded.
- Applying 0028 live adds ONE pg_cron job (`event-chat-retention`, daily 03:17) if pg_cron exists, and adds policies on the managed `realtime.messages` table (guarded; skipped when absent). Both need your explicit approval before deployment.
- Project pauses after a week of inactivity on Free; polling fallback adds API requests (about 1 per 7 s per student in the room only if Realtime fails).
- No paid feature is required. No voice/video/recording was built.

## 11. Remaining limitations / unresolved

- Live Realtime and Presence behaviour untested (see section 7). Recommended: a short supervised test after deployment.
- Browser tests used a mocked auth client; real Supabase Auth/session behaviour is unchanged from earlier phases.
- Email Edge Functions remain inactive (Brevo IP blocking unresolved); the Event Center sends no e-mail.
- Certificate PDF/preview is generated in the browser (same approach as CBT certificates).
- Admin chat/participants use 4-10 s polling by design.
- Test records from earlier stages were left in place.

## 12. Git

Branch `event-center`. Commits since E1 (6252ebb): `c4b89d5` (database layer E2-E7), `2a96d20` (frontend), `f5ad045` (browser tests and fixes), plus the final report commit. Not merged, not deployed, no live migration.

**Awaiting your separate written approval before any merge, production migration or deployment.**
