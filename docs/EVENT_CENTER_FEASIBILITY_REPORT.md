# NURSEPOINT ACADEMY - Event Center: repository inspection and technical feasibility / cost report

Branch: `event-center-report` (documentation only). Nothing is implemented. No migration written, nothing applied to the live database, nothing deployed, no paid service touched. Live database was only READ (size and counts).

## 1. What I inspected (read-only)

| Area | Finding | Reuse for Event Center |
|---|---|---|
| Auth / roles | `profiles` (students), `admins`; `public.is_admin()`, `public.is_active_student()`; all admin writes go through SECURITY DEFINER functions with `not_authorized` checks | Same pattern for every event function |
| CBT results | `exam_results (exam_id, student_id, score, percentage, passed, attempts_count, ...)`; release is time-based (`private.exam_released`, migration 0022) | Winner collection reads this table server-side, only for released exams |
| CBT certificates | `certificates` (+ audit, verification log), `certificate_no`, `verification_token`, snapshot of name/exam/score, `verify_certificate()`, pages `my-certificates`, `verify-certificate`, `certificate-render.js`, `qr.js` | NOT modified. Reuse only the rendering/QR helpers (read-only reuse) |
| Hall of Fame | `hall_of_fame_profiles`, per-exam top-N, display-name modes, hidden flag | Reuse its display-name/privacy rules for awardee names |
| Books / notes / guides | One `books` table with `kind` (book, lecture_note, study_guide); entitlement = `book_access` row (student, book, read_online/download, `source`, status); `admin_grant_book_access` already does idempotent upsert | Award of book/note/guide = same `book_access` row with `source = 'event_award'`. No new storage or reader |
| CBT practice | `practice_settings`; practice is open to every active student, there is NO per-student access table | See open question Q1 ("Free CBT access") |
| Storage | Private buckets for books/certificates/PDFs | Not needed for chat; event certificates can be rendered on demand (no stored file) |
| Realtime | Not used anywhere. `supabase_realtime` publication has 0 tables | Realtime will be introduced fresh, only for event chat/live awards |
| Hosting | Static GitHub Pages + Supabase (Free) | No server to run a chat; Supabase must carry it |
| DB size now | 17 MB of 500 MB | Plenty of room |
| Tests | 10 mock-browser suites + 10 local-DB suites + function tests | Event Center gets its own suites; existing ones are the regression baseline |

## 2. Recommended architecture

Everything new lives in its own tables with the prefix `event_`, in a new numbered migration series (0023+), additive only. No existing table, function, policy or page is changed except adding one link to the admin dashboard and one to the student dashboard.

Tables (proposed):
- `events` (title, description, starts_at, status scheduled/live/ended/cancelled, chat_enabled, host, visibility flags for history)
- `event_registrations`, `event_attendance` (check_in/check_out timestamps, one open row per student)
- `event_awards` (event, student, kind book/note/guide/cbt/recognition/certificate, reason, status draft/published, source exam + criteria snapshot, unique per event+student+kind+item, `published_at/by`)
- `event_winner_runs` (criteria used: top-N / threshold / tie rule, who ran it, when) and `event_winner_candidates` (candidate list for admin review/confirm)
- `event_certificates` (own table, own number prefix e.g. `NPE-`, own verification token, snapshot of name/exam/position/event/date, status, issued/approved by) - completely separate from `certificates`
- `event_messages` (chat, soft-delete by moderator), `event_chat_mutes`
- `event_feedback`, `event_audit_log`

Access model (the same defence-in-depth already used): students have no direct write access to any `event_` table; reads are through RLS or SECURITY DEFINER functions that return only what the student may see. Admin screens call admin-only functions. Draft awards are never returned to students. Certificates are returned only to their owner (`my_event_certificates()`); the public sees only "X received a certificate" from the published award row, never the certificate itself.

Entitlements are granted only when an award is PUBLISHED (not at draft time), by a server function, idempotently (unique constraint + `on conflict do nothing`), so double clicks and retries cannot duplicate.

Admin UI: one page `admin-event-center.html` with tabs (Overview, Events, Chat, Participants, Awards, Certificates, History, Feedback); student side: `events.html` (list), `event-room.html` (live room: chat + published awards), `my-event-certificates.html`. Mobile-first, same CSS tokens.

## 3. Live text chat and Supabase Realtime

Two workable delivery methods:
1. Postgres Changes on `event_messages`. Simple, but Supabase checks RLS separately for every subscriber on every insert; this is the known scaling weak point.
2. **Recommended: Broadcast triggered from the database** on a *private* channel per event (`event:<id>`), with RLS on `realtime.messages` so only registered participants may join. A student sends a message by calling an RPC (`event_send_message`) that validates (event is live, chat enabled, user registered, not muted, length limit, rate limit e.g. 1 message / 2 s), stores it, and the trigger broadcasts it. Moderator deletion broadcasts a "removed" event. Clients are never allowed to broadcast directly, so unauthorised users cannot inject messages. History is fetched with a normal query on joining/reconnecting.

Online participants: Presence on the same channel. Presence is limited (see below), so the "online now" count is a convenience; the authoritative attendance record is the database (check-in/check-out rows), not Presence.

Chat works independently: if Realtime is down or the quota is hit, chat degrades to refresh/polling (e.g. every 5-10 s) while awards, attendance, certificates and history keep working.

## 4. Free Plan limits that matter (from Supabase documentation, checked today)

| Limit (Free) | Value | Meaning for you |
|---|---|---|
| Concurrent Realtime connections | 200 | Hard ceiling: at most about 200 people connected at the same moment (site-wide). Normal browsing uses no Realtime connection today, so almost all 200 are available to an event |
| Realtime messages / second | 100 | Fine for a text event; the per-student send limit protects it |
| Realtime messages / month | 2,000,000 | Each chat message counts once in, plus once per receiving client |
| Channel joins / second | 100 | Reconnection storms (everyone joining at start time) are spread by a small random delay in the client |
| Presence messages / second | 20 | Presence kept minimal (join/leave only) |
| Broadcast payload | 256 KB | Chat messages are tiny |
| Database | 500 MB (now 17 MB) | |
| Egress | 5 GB / month | Text only: negligible |
| File storage | 1 GB | Not used by chat; award PDFs already exist in books storage |
| Inactivity | Free projects are paused after 1 week without activity | **Existing risk, not new**: if the project is paused, the whole site (including events) stops until restored. Before an event the admin must make sure the project is awake (any visit does it) |

Worked examples (message counting: 1 sent + one delivery per connected participant):
- Event with 100 participants, 200 chat messages: about 20,000 Realtime messages = 1% of the monthly quota.
- Event with 190 participants, 1,000 messages: about 190,000 = about 9.5%.
- Four such large events in a month: still under 40%. The monthly message quota is not the problem; the **200 simultaneous connections** is the real limit.
- Over the limit: extra users get a connection error, supabase-js retries; the project can be suspended only if it "far exceeds" limits repeatedly. Mitigation: the event room opens a Realtime connection only for registered participants of a live event; above a configurable cap (default 150, leaving headroom) additional users see the awards/announcements via polling and can read chat but not be live. Admin sees the live connection count.

## 5. Expected database and storage usage (estimates)

| Data | Per event (150 participants) | Per year (20 events) |
|---|---|---|
| Chat (about 300 B/message, 500 messages) | about 0.15 MB | about 3 MB |
| Attendance / registrations | about 0.05 MB | about 1 MB |
| Awards and candidates (about 60 rows) | about 0.05 MB | about 1 MB |
| Event certificates (about 30, text snapshot, no stored PDF) | about 0.03 MB | about 0.6 MB |
| Feedback | about 0.05 MB | about 1 MB |
| Audit log | about 0.02 MB | about 0.4 MB |
| **Total** | **under 0.5 MB** | **under 10 MB** |

No new storage bucket is required. Certificates are rendered in the browser from the stored snapshot (same approach as the CBT certificates), so storage use is zero.

## 6. Possible recurring costs

- **Built entirely on the current Free plan: 0 per month.** No new service, no external provider, no API key, no subscription.
- Costs would start only if you outgrow Free: Pro plan from 25 USD/month (500 concurrent connections, 5 million messages included, 8 GB database, 250 GB egress, daily backups), then overage rates (Realtime peak connections 10 USD per 1,000 above quota; messages 2.50 USD per extra million). This is a decision for you only; I will not upgrade or enable billing.
- Not needed and excluded: Agora, LiveKit, any audio/video/recording service.

## 7. Awards, winner collection and certificates (design summary)

- Draft awards: stored with status `draft`; no policy lets a student select them. Host screen lists drafts; "Publish award" calls `admin_publish_event_award` which, in one transaction, sets published, writes the entitlement (book/note/guide -> `book_access`; recognition -> no entitlement; certificate -> approved `event_certificates` row), writes audit, and broadcasts the announcement. Re-publishing is a no-op.
- Winner collection: admin picks an exam (must be released), criteria (top 1/2/3, top N, minimum percentage). Ties: all students with an equal score receive the same position (competition ranking, e.g. 1, 1, 3), ordered by percentage then earlier submission only for display; tie-handling rule is recorded in the run. Candidates are shown for review; admin confirms; nothing is created until confirmation; criteria, actor and time are stored in `event_winner_runs` and the audit log.
- Privacy of scores: participants see only published awardee name (display name rules from Hall of Fame), exam name, position, score/percentage if the admin chose to show it, and reason. Nobody else's results are exposed; the full `exam_results` table is never read by participants.
- Event certificates: auto-drafted from confirmed winners with the name from the profile; admin can correct the name (audit-logged, snapshot updated before approval); "Approve & Publish" issues number and token; the owner downloads from their dashboard; the public QR verify page returns only valid/invalid plus name, event and position (same data minimisation as the existing verification). CBT certificate tables, numbers, verify page and QR remain untouched.

## 8. Recording - recommendation

Do not build video/audio recording (excluded by you). For a text-only event a recording adds no information beyond what can be kept for free: the published awards, announcements, attendance, certificates and, optionally, a moderated chat transcript. Recommended alternative ("event record"): at event end, the admin chooses what becomes visible in History (details, awards, attendance summary as a number, approved announcements). The chat transcript is kept for administrators only, with a retention period you choose (e.g. 90 days), and is shown to students only if the admin explicitly publishes it, with deleted messages excluded. Participants are told on the join screen that chat is stored and moderated (this is the consent notice). No storage or bandwidth cost.

## 9. Security and privacy implications

- Every `event_` table has RLS enabled; students get no direct INSERT/UPDATE/DELETE; admin functions check `is_admin()`; functions revoked from anon/public.
- Chat: sender identity comes from `auth.uid()`, never from the client; display name from the profile (first name plus initial option, or the Hall of Fame display name); length limit, rate limit, mute, moderator delete (soft delete, kept for audit).
- Private Realtime channels with RLS so non-participants cannot even listen.
- Duplicate protection by unique constraints and idempotent functions; award history is append-only (revoking marks status, never deletes).
- Event certificates are owner-only through RLS and function checks; public sees only the award announcement.
- Audit log for: event create/edit/cancel/start/end, chat enable/disable, message removal, mute, winner run, candidate confirmation, award create/publish/revoke, certificate approve/name correction/revoke, history visibility changes, feedback reads.
- Attendance and feedback contain student identity: visible to admins; students see only their own. Feedback summary to admins is aggregated; text comments shown to admins only.
- Secrets: nothing new. Only the publishable key is used in the browser (already the case).

## 10. Proposed stages (after your approval)

1. E1 - Events: tables, admin create/edit/cancel/start/end, status, student list, history shell. Tests + RLS tests.
2. E2 - Participants and attendance: registration, check-in/out, online (Presence), admin attendance review.
3. E3 - Awards: draft/publish, entitlements (book/note/guide), recognition, duplicate prevention, live awards feed.
4. E4 - Winner collection: criteria, tie rule, review/confirm, audit.
5. E5 - Event certificates: draft, name correction, approve and publish, owner-only access, QR verification.
6. E6 - Live chat: private Broadcast channel, send RPC, moderation, enable/disable, polling fallback; load test with simulated clients against local stack.
7. E7 - Feedback, history visibility controls, final regression of all existing suites.

Each stage: local DB suite + mock-browser suite + full regression, committed on a branch (`event-center`), reported to you, with no merge, deploy or live migration until you approve in writing.

## 11. Decisions I need from you

- **Q1 - Free CBT access:** today CBT practice is open to all active students, so there is nothing to "unlock". Options: (a) the award gives a bonus entitlement such as extra practice attempts or access to a chosen practice set for that student (needs a small new table, no change to CBT rules for others); (b) record it only as a recognition without a technical entitlement; (c) exclude this award type. I recommend (a) with a time-limited grant.
- **Q2 - Who may join an event:** all active students, or only registered/invited ones, or by programme/level? (Recommended: registration open to all active students, with optional programme/level filter.)
- **Q3 - Participant cap** for live chat (recommended default 150 because of the 200-connection Free limit).
- **Q4 - Chat transcript retention** (recommended 90 days, admin-only unless published).
- **Q5 - Show scores in public awards?** Position and exam name always; score/percentage optional per award (recommended: off by default).
- **Q6 - Who counts as host/admin:** all admins or a nominated host per event.

## 12. Limits and honest caveats

- Realtime behaviour at 150-200 simultaneous users cannot be proven on your live project without a live test; I will test with simulated clients locally and, only with your approval, a controlled live test.
- The Free plan has no automatic backups and projects pause after a week of inactivity; this is the same for the rest of the platform.
- Pricing and limits above are taken from Supabase's published documentation as of today and can change.

STATUS: awaiting your review. No implementation will start until you approve this report.
