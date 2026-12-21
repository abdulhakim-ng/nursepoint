> **UPDATE 2026-12-21:** 0016, 0017 and 0018 are APPLIED to live and pg_cron is ENABLED (jobs `nursepoint-exam-sweep` every minute, `nursepoint-cron-history-cleanup` daily). Statements below saying pg_cron is not enabled or migrations are not applied describe the pre-approval state. See STAGE2_REPORT.md.

# Applying Stage 2 (migrations 0016 and 0017) — only after written approval

**Nothing in this document has been run on the live database.** Stage 2 exists only in the branch `stage-2-exams-results`. Do not run any of this until the owner gives explicit written approval.

## What the migrations do
- `0016_exams.sql`: adds `questions.usage` (`practice` | `exam` | `both`, default `practice`, so every existing question stays practice-only); creates `exams`, `exam_courses`, `exam_eligibility`, `exam_extra_attempts`, `exam_attempts`, `exam_attempt_questions` (with the per-attempt question snapshot) and `exam_audit_log`; adds the student and admin functions; replaces three Stage 1 functions (`private.eligible_questions`, `admin_save_question`, `admin_delete_question`) so they understand `usage`. No existing table is dropped or emptied; existing rows are untouched.
- `0017_exam_results.sql`: creates `exam_results` and `result_corrections`, the result-release gate and the result/admin-report functions.
- **pg_cron is NOT enabled and not used.** Expired attempts are closed on the server the moment anyone touches them (lazy finalize) and by `my_exams()` / `my_exam_results()`; `private.sweep_exam_attempts()` exists for a future scheduled job but is not scheduled and not callable by API users.

## Safe order of steps
1. Written approval from the owner.
2. Supabase dashboard → Database → Backups: confirm a recent backup exists (the free plan has none you can restore on demand — take a manual export of the schema and data first if you can).
3. Apply `0016_exams.sql`, then `0017_exam_results.sql` (SQL Editor, or Claude with your approval). Each is one transaction-safe script; apply in this order only.
4. Read-only checks: all new tables show RLS enabled; `select count(*) from questions` unchanged; `select distinct usage from questions` returns only `practice`; the Security Advisor shows no new anon-callable function.
5. Only then merge the branch into `main` (GitHub Pages deploys the new pages).
6. Create a test exam with a few exam-usage questions and test with a test student account.

## Rollback (if something goes wrong)
Run `supabase/rollback/0017_rollback.sql` first, then `supabase/rollback/0016_rollback.sql`. They remove the Stage 2 functions and tables (all exam attempts and results are lost) and restore the exact Stage 1 function definitions and drop the `usage` column. Stage 1 data (questions, practice attempts) is not touched, except that the `usage` value is discarded.

## Before approving
Questions are plain text. On the Supabase free plan the connection limit (about 60) and project pausing after inactivity can matter if a large class starts an exam at the same moment; consider Supabase Pro for exam days.
