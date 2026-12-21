# NursePoint Academy — Stage 2 report: Scheduled Examinations + Results & Delayed Result Release

**STATUS (2026-12-21): LIVE.** Merged to `main` (a8cb937). Migrations 0016, 0017 and 0018 applied to the live Supabase project with the owner's written approval. pg_cron enabled with two jobs (see below).

## Live deployment record
- Migrations applied: `0016_exams`, `0017_exam_results`, `0018_exam_cron`.
- pg_cron (extension in `pg_catalog`): job `nursepoint-exam-sweep`, every minute, runs `private.sweep_exam_attempts()` (postgres role; advisory-lock guarded; per-attempt exception handling; max 500 per run; not executable by anon/authenticated; `cron` schema not usable by API roles). Job `nursepoint-cron-history-cleanup`, daily 03:17 UTC, deletes `cron.job_run_details` older than 7 days.
- Live lifecycle test (temporary data, since deleted): expired in-progress attempt was auto-submitted and scored by cron alone within ~75 s with nobody reopening it; result row created; result invisible to the student before `release_at` and visible after; other students saw nothing. Test rows removed; table counts back to baseline (profiles 2, courses 1, books 2, questions 1, practice_attempts 1; exams/attempts/results 0).
- Post-deploy advisor: no new anon-executable functions; all Stage 2 RPCs are `authenticated` only and check role/ownership internally; 0 public tables without RLS. Remaining advisor items are pre-existing (programme_catalog public by design, rls_auto_enable, leaked-password protection is a dashboard Auth setting).


## Your eight approved decisions — how each was implemented
1. Pass mark = percentage of total marks (`exams.pass_mark`, 1–100). Marks = correct × total_marks ÷ questions.
2. `questions.usage` = `practice` / `exam` / `both`; default and all existing rows `practice`. Question Bank form and list have the new field. Practice uses practice/both; exams use exam/both.
3. `max_attempts` default 1; admin chooses 1–10 and the scoring rule (best or latest attempt). Admin can grant one student extra attempts (reason required, audited).
4. Students see marks only after release. Answer review is off by default and enabled per exam (`show_review`); it reads the frozen snapshot.
5. No new notification tables: My Exams shows countdowns and release dates; the Student Dashboard has a new "Examinations and results" card.
6. Multi-course exams: admin chooses how many questions come from each course.
7. Results export: CSV only (browser-generated, formula-injection safe).
8. pg_cron enabled on 2026-12-21 with the owner's separate written approval (migration 0018). Lazy server-side finalize remains as a second safety net.

## What was built
**Database** — `0016_exams.sql`, `0017_exam_results.sql` (+ `rollback/0016_rollback.sql`, `0017_rollback.sql`): exams with the full scheduling model (start, closing, late-start window 1–168 h configurable or off, duration, attempts, release time, hold, shuffle flags); eligibility by department/programme/level/semester or an explicit student list; random per-course question selection; random option order; per-attempt snapshot of questions and options; autosave; server-authoritative deadlines; lazy auto-submit; focus-loss counter; results table; release gate; audited corrections; admin results/statistics/attempt-history functions.
**Frontend (5 new pages, 47 total)** — `exams.html` (My Exams: Open now / Late start / Upcoming with countdown / In progress / Submitted / Released / Closed / Cancelled), `exam-run.html` (runner with the exact required submission message), `my-results.html`, `admin-exams.html`, `admin-exam-results.html` (filters by exam, department, programme, level, semester, course, result; statistics; CSV; hold/reschedule/release-now; correction with reason; attempt and correction history). Navigation and dashboard updated.

## Late-start rules as implemented
Main window: start any time between scheduled start and closing; the attempt ends at the scheduled closing (or earlier by the duration). Late window (if enabled): students without an attempt may start until closing + late hours and get their full individual duration; after that the exam cannot be started. The server clock decides everything. Release time cannot be set earlier than closing + late window (database constraint).

## Test results (all local; see limits)
| Suite | Result |
|---|---|
| Local PostgreSQL — Stage 2 (`rls_tests_stage2.sql`) | **155 passed, 0 failed** |
| Local PostgreSQL — earlier suites (rls, phases 3–7, Stage 1 CBT) | 79, 95, 106, 168, 93, 68, 115 — all passed |
| Stage 1 CBT suite re-run **with 0016/0017 applied** | 115 passed |
| Mock-browser Stage 2 | 84 passed |
| Mock-browser Phase 2 / 3 / 4 / 5 / 6 / 7 / Stage 1 | 64 / 86 / 126 / 79 / 57 / 84 / 84 — all passed |
| Link check (47 pages) / secret scan | no broken links; no secret keys in site files |

Covered: eligibility, time windows, late window on/off, duplicate-attempt prevention, extra attempts, lazy auto-submit and sweep (idempotent), autosave, random selection from the correct pool only, multi-course counts, snapshot immutability after question edits, server marking, answer-key privacy, no marks before release, hold/release-now/reschedule rules, review gating, correction audit, cross-student isolation, anon and student denial, cancelled exams, structural lock once attempts exist.

## Limits — please read
- Tested only on a local PostgreSQL harness and a simulated (mock) Supabase in a desktop Chrome. **Not tested on the real Supabase project, a real phone, or under real load.**
- Cheating cannot be fully prevented; tab-switch counts are advisory.
- Plain-text questions only. Free-plan connection limits and project pausing may matter on exam day.

## Stop point
Waiting for your explicit written approval before: applying 0016/0017 to the live database, merging into `main`, deploying, enabling pg_cron, or starting Stage 3. Steps and rollback: `APPLY_STAGE2_MIGRATIONS.md`. Security review: `STAGE2_SECURITY_REVIEW.md`. Plan: `STAGE2_PLAN.md`.
