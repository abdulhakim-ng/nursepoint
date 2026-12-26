# Restore original scheduled results release (branch `restore-original-release`)

Status: implemented and tested LOCALLY only. Nothing deployed, no live migration, not merged to main.

## Behaviour after this change
- Admin sets the results release date/time when creating/scheduling an exam.
- Students see the scheduled release date after completing; results are inaccessible until then; release is automatic at that time.
- `release_at` is editable only while the exam is Draft. Once published it is locked permanently (database trigger `exams_release_lock`, plus disabled field in the form). Un-publishing does not unlock it.
- Removed: Change Release Time, Reschedule Results, Release Now / emergency release, Hold Results, announcements, e-mail admin panel and log.

## Migration 0022 (additive; no rows deleted or rewritten)
- Drops 8 admin functions: admin_reschedule_results, admin_emergency_release, admin_create_announcement, admin_release_overview, admin_email_log, admin_retry_failed_emails, admin_release_results_now, admin_set_result_release.
- `private.exam_released(e)` = published and now() >= release_at (the dormant `results_hold` column is ignored).
- Adds `exams.release_locked` and trigger `exams_release_lock` (error `release_locked`, errcode 55000).
- Untouched: email tables, service-role email functions, Edge Functions (`send-notifications`, `email-webhook`), secrets, test fixtures, real exam data. Rollback: `supabase/rollback/0022_rollback.sql`.

## Frontend changes
admin-exam-results (panel/hold removed), admin-exams (release field lock + hint), admin-release-control.js deleted, CSS restored.

## Test results (local; mocked Supabase / local PostgreSQL, not live)
- Mock browser suites: 64, 86, 126, 79, 57, 84, 21 (new release suite), 84, 82 (stage2), 83 - all pass; Phase 4/6 etc. 0 failures.
- DB suites: 10 suites, 0 failures (incl. new restore suite 39/39, Stage 2 post-0022 152, Stage 3 post-0022 158, originals 155/158).
- Paystack function tests 79/79; e-mail function tests 49/49 (adapted to enqueue directly).
- No real e-mail was sent; no real delivery has been proven.

## To deploy (needs approval)
Merge branch, apply 0022 to live, publish site. Live still has 0021 functions until then.
