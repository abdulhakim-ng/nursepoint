# NURSEPOINT ACADEMY - Master phase (CBT, exams, results, certificates, Hall of Fame, events, rewards, messaging, community, forum, notifications)
## Read-only inspection report and implementation plan - AWAITING APPROVAL

Nothing has been changed: no migration, no deployment, no merge, no code written. Live Supabase was only queried read-only.

## 1. Existing features (already built - will NOT be rebuilt)
| Area | Status |
|---|---|
| Public site, 3 departments, approved UI (navy / green / gold) | Done (Phase 1) |
| Registration, login, roles (`profiles`, `admins`, `is_admin()`, `is_active_student()`), student + admin dashboards | Done (Phase 2) |
| Courses and enrolments, department scoping | Done (Phase 3) |
| Books, bookstore, private PDF storage, Read Online / Download, entitlements (`book_access`), reader, reading history | Done (Phase 4) |
| Paystack (Test Mode): quote, intent, Edge Functions initialize/verify/webhook, payment events, audit log, refunds, payment settings | Done (Phase 5); Live Mode NOT enabled |
| Programmes, academic levels, semesters, student placement, course placement (`course_visible_to_me`) | Done (Phase 6); 2 programmes verified, 3 pending |
| Lecture Notes + Study Guides (`books.kind`), bookmarks, recently viewed ("My library") | Done (Phase 7), approved today |
Not existing yet: CBT, question bank, exams, results, certificates, Hall of Fame, events, rewards, messaging, groups, forum, notifications.

## 2. Existing database (live, read-only)
19 tables, all with RLS enabled: academic_audit_log, academic_levels, admins, book_access, book_purchases, books, course_enrollments, courses, departments, payment_audit_log, payment_events, payment_settings, profiles, programme_attachments, programmes, reading_history, refunds, resource_bookmarks, semesters, study_guide_content. ~40 public functions (admin_*, payment_*, book_access_allowed, can_access_book_file, my_academic_profile, course_visible_to_me, toggle_resource_bookmark ...). Storage: `course-covers` (public, 1 MB), `book-covers` (public, 1 MB), `book-files` (private, 25 MB). 3 Edge Functions (Paystack). Extensions: pgcrypto, uuid-ossp, supabase_vault, pg_stat_statements. DB size 13 MB. Live data: 2 profiles, 1 course, 2 books, 3 departments.

## 3. Existing RLS pattern (to be reused everywhere)
Deny by default; admin = `is_admin()`; students limited to own rows (`auth.uid()`) and own department/programme; privileged writes only through SECURITY DEFINER functions with `set search_path = ''`, EXECUTE revoked from anon/public; column-level GRANTs; BEFORE triggers for integrity; audit-log tables for admin actions; private storage with a policy function per bucket.

## 4. What reuses existing architecture
| New feature | Reuses |
|---|---|
| Eligibility by department/programme/level/semester/course | `my_academic_profile`, `course_visible_to_me`, programmes/levels/semesters |
| Rewards (free books/notes/guides) | `book_access` + `book_access_allowed` (new source value `reward`, with expiry; no payment rows, prices untouched, purchases untouched) |
| Paid certificates (if wanted) | Paystack Edge Functions + payment tables (needs generalising from `book_id` to a product reference - see challenges) |
| Admin audit | existing audit-log pattern |
| Dashboards / nav / forms / mock + DB test harnesses | existing generator, JS helpers, test suites |
| Attachments (messages/groups) | private storage pattern from `book-files` |

## 5. Proposed new tables (per stage; names adjustable)
- **Stage 1 CBT + question bank:** `questions` (course/dept/programme/level/semester/topic/difficulty/type/explanation/status), `question_options` (correct flag), `practice_settings`, `practice_attempts`, `practice_answers`. Correct answers/explanations NOT readable by students before submission (separate table or column revoked; revealed only by a submit function).
- **Stage 2 exams:** `exams` (schedule, duration, marks, pass mark, result release time, late-window hours, attempts, instructions), `exam_courses`, `exam_eligibility` (optional explicit list), `exam_attempts` (started_at, server deadline, status), `exam_attempt_questions` (random selection/option order stored per attempt), `exam_answers`.
- **Stage 3 results:** `exam_results` (computed server-side), `result_corrections` (admin, reason, previous value, timestamp).
- **Stage 4 certificates/Hall of Fame:** `certificate_templates`, `award_rules`, `certificates` (unique public ID, QR to verification page), `student_achievements`, `publication_consents` (photo/profile consent).
- **Stage 5 events:** `events`, `event_registrations`, `event_attendance`.
- **Stage 6 rewards:** `student_rewards`, `reward_resources` (links to books/notes/guides/CBT), `reward_audit`.
- **Stage 7 private messaging:** `conversations`, `conversation_participants`, `messages`, `message_reports`.
- **Stage 8 community:** `chat_groups`, `chat_group_members`, `group_messages`, `message_reactions`, `user_blocks`, `group_rules`.
- **Stage 9 forum + notifications:** `discussion_topics`, `discussion_replies`, `notifications`, `notification_acknowledgements`.
Each stage = its own numbered migration (0015, 0016, ...) + rollback script. No existing table is dropped or rewritten; the only existing objects extended are `book_access_allowed` / `book_access.source` (Stage 6) and payments product reference (Stage 4, only if paid certificates are approved).

## 6. Security design (summary)
Server is the only authority for time, marks, eligibility, results and rewards. Exam deadline = `least(started_at + duration, window_end)` computed in the database. Expired attempts are finalised (a) lazily by any function that touches the attempt, so correctness never depends on a scheduler, and (b) by a scheduled job (`pg_cron`, available on the Free plan) that sweeps attempts at closing time. Answers autosaved to the server on each change; browser keeps a local copy so a lost connection loses nothing. Marking inside a database function; students cannot read answer keys, unreleased results, other students' attempts or conversations. Only admins create/approve questions (nothing auto-extracted from PDFs). Certificates and rewards are issued only by admin-approved functions; students cannot self-grant. Public verification returns only certificate validity + name/award/date, never contact or academic records. Hall of Fame requires admin approval AND the student's consent. Meeting links only for registered/eligible users. Chat/attachments: RLS by membership, file type/size allow-list, rate limiting in the database, block/report/moderator functions. Audit logs for all admin actions. No service-role key in the frontend; Paystack stays in Test Mode.

## 7. Proposed implementation sequence
Exactly the 10 stages in the specification, one at a time, each with: migration + rollback, RLS, functions, pages (admin + student), automated DB tests, mock-browser tests, security tests, regression (Phases 1-7), report. Each stage is delivered on its own branch; I apply a migration to live or merge to main only on your written permission; next stage starts only after you approve the previous one. Suggested order inside each stage follows the spec: 1 CBT -> 2 Exams -> 3 Results -> 4 Certificates + Hall of Fame -> 5 Events -> 6 Rewards -> 7 Admin messaging -> 8 Community -> 9 Forum + notifications -> 10 audit/mobile/final.
Note: in-app notifications are needed from Stage 2 (exam announcements, acknowledgement). I propose a small `notifications` + `notification_acknowledgements` core in Stage 2 and the rest of the notification types added as each stage arrives; Stage 9 then finishes the unified centre.

## 8. Technical challenges / risks
1. **Automatic submission without a browser:** solved by lazy server-side finalisation + `pg_cron` sweep; a student's browser timer is cosmetic only.
2. **24-hour late window:** modelled per attempt (original window vs late window), one attempt per eligible student unless admin allows more.
3. **Concurrent exam load:** many students saving answers at once; use small upserts, indexes, one row per answer, no heavy queries during the exam. Free plan limits apply (see costs).
4. **Free plan "pause after inactivity":** Supabase pauses Free projects after a week of no activity; an exam day must not start with a paused project. Keep the project active (regular use) or consider Pro before real exams.
5. **Realtime chat:** Supabase Realtime is available on Free with connection/message quotas; fine for small groups, to be re-checked before large use. Fallback: polling.
6. **Paid certificates:** current payment functions are keyed by `book_id`. Options: (a) certificates free / view-only first (recommended for Stage 4), (b) generalise payments to a product reference later with full regression of Phase 5. I will not build a second payment system.
7. **Certificate PDFs and QR codes:** generated in the browser (print/save as PDF) with a bundled QR library; no paid service. Server-issued PDFs would need an Edge Function.
8. **Email notifications:** not configured. Needs an email provider (e.g. Resend/Brevo free tiers, or custom SMTP for Supabase Auth) plus a sending domain with DNS records. Proposed: in-app notifications first; email is an optional later add-on.
9. **Privacy/legal:** student photos and public Hall of Fame need explicit consent; certificates carry a disclaimer (not NMCN/NBTE/government); chat moderation and community guidelines needed; Nigeria NDPR considerations for stored personal data.
10. **Scope size:** this is several phases of work; each stage is delivered and tested separately.
11. **Question content:** the platform provides the tools; the admin writes/approves questions. Importing questions from PDFs is out of scope unless approved later as an admin-review import.

## 9. Expected costs
- **Now: NGN 0.** Everything above fits Supabase Free + GitHub Pages in the early stage: DB 500 MB, storage 1 GB, Edge Functions 500k calls/month, Realtime quotas, `pg_cron` included.
- **Possible future costs (not started without your approval):** Supabase Pro (about USD 25/month) when many students sit exams at once, for no-pause guarantee, larger storage (chat attachments, images), backups; email provider if volume exceeds free tiers; a custom domain; Paystack transaction fees (already known) when Live Mode is approved.

## 10. Testing strategy
Per stage, and clearly labelled by level (the report will never claim a level that was not run):
- **Local PostgreSQL** suites (as in Phases 3-7): RLS and functions - eligibility, server timer, late window start/expiry, auto-submit, duplicate attempts, marking correctness, hidden results before release, release at the exact time, answer-key privacy, certificate uniqueness/eligibility, reward expiry, purchased-access unaffected, private messages privacy, group membership, moderation, event registration/attendance/cancellation, reports, notifications and acknowledgements. Time is simulated with controllable timestamps.
- **Mock-browser** (Playwright + simulated supabase-js): student/admin flows, navigation, forms, layouts at 360/390/430/768/1024/1440, no horizontal scroll, screenshots.
- **Regression** every stage: login, registration, dashboards, bookstore, notes, guides, paid access, Paystack test mode logic (local + mock), existing records.
- **Real Supabase:** only after migration permission, as read-only verification + the manual checks I list for you; **real device and real Paystack tests will be listed as "not tested" unless you perform them.**

## 11. Decisions I need from you with the approval
1. Approve this plan and starting with **Stage 1 only** (CBT Practice + Question Bank)?
2. Certificates: free/view-only first, paid download later (recommended) - or paid in Stage 4?
3. Notifications: in-app first, email later (recommended)?
4. OK to enable `pg_cron` on the project at Stage 2 (free)?
5. Practice CBT: should attempts be unlimited by default (admin can limit), and should free students practise only their own programme's courses (recommended)?
