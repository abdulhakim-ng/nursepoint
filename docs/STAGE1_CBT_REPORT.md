# NursePoint Academy - Phase 8, Stage 1 report: CBT Practice and Question Bank

Branch: `stage-1-cbt-practice` (pushed, NOT merged). **Revision 2 (historical snapshot added).** **The live Supabase database has not been touched.** Migration 0015 has NOT been applied to live. Nothing is deployed or merged. Stage 2 has NOT been started.

## 0. Revision 2: historical question snapshot (new)
Each attempt now freezes every question when it is created, in the new NOT NULL column `practice_attempt_questions.snapshot` (jsonb): question text, type, explanation, difficulty, topic, and all options with their labels and which one is correct. Marking, the in-progress view, results and review read ONLY this snapshot. Therefore later admin edits (text, explanation, difficulty, topic, option labels, correct answer moved, options deleted) or archiving never change a past or running attempt, and a question's old score is never recalculated. The change was made inside the not-yet-applied migration 0015 (no new migration; nothing on live is affected). Students still cannot read the snapshot table directly, and the in-progress view still hides correct answers and explanations. New attempts capture the then-current content. There were no attempts before this migration, so there are no legacy rows to convert; the column is mandatory so every attempt has a snapshot.

Snapshot tests: local DB (17 new, suite now 115/115): snapshot fields present; one correct option per question; admin edits everything and archives, then a submitted attempt's review, score and result are byte-for-byte identical; an attempt open during the edit keeps the original question view, accepts the original option ids (even though deleted from the live question), is marked against the original correct answer and reviewed with original explanation; the answer key is still hidden in progress; new attempts capture new content and are unaffected by later edits; students see zero rows of the table. Mock browser (10 new, Stage 1 now 84/84): the same flow through the real admin screen and student pages.

## 1. Files created or modified
**Created**
- `supabase/migrations/0015_cbt_practice.sql`, `supabase/rollback/0015_rollback.sql`, `supabase/tests/rls_tests_cbt.sql`
- `assets/js/cbt-common.js`, `cbt.js`, `cbt-exam.js`, `admin-questions.js`, `admin-cbt.js`
- Pages: `cbt.html`, `cbt-exam.html`, `admin-questions.html`, `admin-cbt.html`
- `tests/run_mock_tests_stage1.py` (74 checks), docs `STAGE1_CBT_REPORT.md`, `APPLY_STAGE1_MIGRATIONS.md`, `PHASE8_INSPECTION_AND_PLAN.md`

**Modified**
- Navigation (student "CBT Practice", admin "Question Bank", "CBT Settings and Results"); student dashboard now has a real CBT Practice card (the old "Coming soon" CBT tile was removed)
- `assets/css/styles.css` (CBT styles appended), `supabase/tests/run_local_db_tests.sh` (CBT suite added)
- `tests/mock-supabase.js` (simulates migration 0015; `kind` defaults to `book` for seed rows)
- Older mock tests adjusted only for the removed "Coming soon" tile (7 to 6) and a Phase 4 seed row missing `kind`. No assertion was weakened.

## 2. Database migration 0015 (new tables only; no existing table altered)
`questions`, `question_options`, `practice_settings` (one global default row + optional per-course rows), `practice_attempts`, `practice_attempt_questions`, `cbt_audit_log`. A trigger checks the department/programme/level/semester chain on questions. Courses with questions or attempts cannot be deleted (restrict FKs). Rollback script drops only these objects.

Functions (SECURITY DEFINER, `search_path=''`, EXECUTE for `authenticated` only):
- Student: `practice_catalog`, `start_practice`, `get_practice_attempt`, `save_practice_answer`, `clear_practice_answer`, `submit_practice`, `my_practice_history`
- Admin: `admin_save_question`, `admin_set_question_status`, `admin_delete_question`, `admin_cbt_stats`

## 3. RLS policies (RLS enabled on all 6 tables)
Admin-only SELECT on all six tables (`questions_admin_select`, `qoptions_admin_select`, `attempts_admin_select`, `paq_admin_select`, `cbt_audit_admin_select`, `psettings_admin_select`); `practice_settings` admin insert/update/delete (`psettings_admin_*`; the global row cannot be inserted or deleted). **Students have no direct access to any CBT table**; they can only call the functions above. All question/attempt writes go through functions.

## 4. CBT functionality
- Eligibility: only published questions for courses visible to the student, matching their department, programme, level and semester (blank on a question = applies to all).
- Practice runner: number of questions, optional difficulty (if allowed) and topic; shuffled questions and options; navigation grid; mark for review; autosave per answer with an offline retry queue; server-based countdown; auto-submit at time-up; confirm-before-submit; resume after refresh.
- Marking is server-side. Correct answers and explanations are never sent while an attempt is in progress; results, review and explanations follow the admin rules (show results / answers / explanations).
- Attempts unlimited by default; admin may set a limit (global or per course). An attempt keeps a snapshot of the rules it started with.
- Auto-submit on expiry is applied lazily by the server the next time anyone opens, saves or lists the attempt. A scheduled job (pg_cron) is NOT used; that is for Stage 2 investigation.

## 5. Admin question bank
Add/edit/delete; multiple choice (2-6 options) or true/false; exactly one correct answer; explanation, difficulty, topic; course plus optional department/programme/level/semester; draft/published/archived; search and filters; bulk publish/unpublish/archive; delete is blocked once students have attempted a question (archive it instead); editing keeps option ids stable. CBT Settings page: default and per-course rules (enabled, questions per practice, time limit, pass mark, attempt limit - blank = unlimited, allow difficulty choice, show results/answers/explanations), results list with filters and statistics. All admin changes are audit-logged.

## 6. Test results (what was and was NOT tested)
- Local PostgreSQL (NOT Supabase): CBT suite **115/115** (98 + 17 snapshot tests); older suites 79, 95, 106, 168, 93, 68 all pass (regression).
- Mock-browser (simulated Supabase, NOT real Supabase, real device or real network): Stage 1 **84/84** (74 + 10 snapshot tests) at 360/390/430/768/1024/1440 widths with no overflow or JS errors; regression: Phase 2: 64, Phase 3: 86, Phase 4: 126, Phase 5: 79, Phase 6: 57, Phase 7: 84, all passing.
- Link check (42 pages): no broken links. Secret scan: no keys or secrets in site files (only warning comments and an existing guard that rejects service-role keys).
- **Not tested:** real Supabase, a real Android phone, real concurrency/load, pg_cron.

## 7. Security tests (local DB)
Students cannot read questions/options/attempt tables directly; anonymous users are denied everything; answer key absent from in-progress attempts; other students cannot open or write to someone else's attempt; deadline enforced by the server clock (late answers rejected, attempt auto-submitted); admin functions refuse students; deactivated students blocked; eligibility by department/programme/semester; settings cannot be changed by students; Phase 7 behaviour unchanged.

## 8. Known limitations
- Deleting a course that has questions or attempts is blocked (archive the course/questions instead).
- (Fixed in revision 2) Old attempts no longer change when a question is edited or archived. A question that has been attempted still cannot be deleted (archive it).
- The snapshot stores a full copy of each question per attempt, so the database grows by roughly the size of the question text for every attempted question (small).
- Question text is plain text (no images/formatting yet).
- Auto-submit is lazy (on next access) until a scheduled job exists; results of an abandoned expired attempt appear when the student or admin next opens the list.
- Tested only against simulated/local databases, not real Supabase.

## 9. How to review
1. Open the pushed branch `stage-1-cbt-practice` on GitHub, or unzip `NursePoint_Stage1.zip`.
2. Read `supabase/migrations/0015_cbt_practice.sql` and `supabase/rollback/0015_rollback.sql`.
3. Run `bash supabase/tests/run_local_db_tests.sh` (needs local PostgreSQL) and `python3 tests/run_mock_tests_stage1.py` (needs Playwright).
4. Screenshots are in `tests/screenshots_stage1/`.
5. To try it for real you must give written approval; see `APPLY_STAGE1_MIGRATIONS.md`. I will not apply anything until you do.
