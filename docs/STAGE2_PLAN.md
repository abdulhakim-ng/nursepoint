# NursePoint Academy - Stage 2 plan: Scheduled Examinations + Results and Delayed Release
Status: PLAN ONLY. No code written, no branch created, live database untouched. Work starts only after you answer section 10 and approve.

## 1. What I inspected (read-only)
- `main` = Phases 1-7 + Stage 1 (merge 5a64d50). Live Supabase has migrations 0006-0015, 26 public tables, all with RLS, 3 Edge Functions, DB 14 MB.
- Stage 1 pieces Stage 2 will reuse: `questions` / `question_options` (admin-only RLS), `admin_save_question`, per-attempt **snapshot** pattern, server-side marking, lazy auto-submit (`finalize_if_expired`), `practice_settings` audit pattern, `cbt_audit_log`, Question Bank admin UI, runner UI (grid, mark-for-review, autosave with offline retry, server clock).
- Also reused: `profiles` (department/programme/level/semester/account_status), `courses`, `is_admin()`, `is_active_student()`, the gen.py page/nav generator, mock-supabase + local PostgreSQL test harnesses.
- `pg_cron` 1.6.4 is AVAILABLE on the live project but NOT installed. Max DB connections: 60 (Free plan).
- Live data: 2 profiles, 1 course (draft), 1 question. So no migration risk to existing data.

## 2. Scope
In: official scheduled exams (admin scheduling, eligibility, 24-hour late-start window, server timers, auto-submit, integrity controls, attempt history) AND results management (auto-marking, delayed release, admin results dashboard, audit-logged corrections, student results dashboard, CSV export).
Out (later stages): certificates, Hall of Fame, events, rewards, messaging, community, forum, notification centre. No payments. CBT Practice stays untouched and separate.

## 3. Internal modules (built in this order, one migration each where DB is involved)
A. Exam data model (migration 0016): `exams`, `exam_courses`, `exam_eligibility`, `exam_attempts`, `exam_attempt_questions` (with snapshot), `exam_audit_log`.
B. Admin scheduling UI: create/edit/publish/cancel exams, courses, window, marks, release time, eligible students.
C. Eligibility engine (server function).
D. Student exam runner (start, questions, autosave, submit).
E. Time engine: start rules, deadlines, lazy auto-submit, optional pg_cron sweep.
F. Marking engine (server only).
G. Results (migration 0017): `exam_results`, `result_corrections`; release gate.
H. Admin results dashboard: filters, statistics, export, release controls, corrections.
I. Student "My Exams" + "My Results" pages.
J. Tests, docs, report.

## 4. Time rules (server decides; the browser clock is display only)
Let S = scheduled start, E = scheduled end, L = late window hours (default 24, admin can disable), D = duration.
- now < S: cannot start (page shows a countdown).
- S <= now < E (main period): start allowed; attempt deadline = least(start + D, E). At E the attempt is auto-submitted.
- E <= now < E + L (late window, only if enabled): start allowed; the individual timer starts when they begin; deadline = least(start + D, E + L). The final expiry of the window is enforced too.
- now >= E + L (or late window disabled and now >= E): cannot start.
Auto-submit is applied (1) lazily: any call touching the attempt (open, save, submit, list) first closes it if its deadline passed, and (2) by a one-minute `pg_cron` sweep so attempts also close when nobody opens them. Marks are taken from answers saved before the deadline; answers sent after it are rejected by the server. Timestamps are stored in UTC and shown in Nigeria time (WAT); admin enters times in WAT.
Duplicate attempts: unique (exam, student, attempt number); default max attempts = 1; only an admin can allow more (per exam setting, or an extra attempt granted to one student).

## 5. Security and integrity
- Students have NO direct table access (same model as Stage 1). Everything goes through SECURITY DEFINER functions, EXECUTE only to authenticated, `search_path=''`.
- Questions are frozen per attempt (snapshot), selected randomly and options shuffled where configured; the answer key and explanations are never sent before release (and by default never for official exams).
- Eligibility checked on the server at start and on every save: active student + matching department/programme/level/semester, or on the explicit list if the admin created one.
- Autosave on every answer (small upsert); the browser also keeps a local copy and re-sends after reconnection; nothing saved is lost when the internet drops.
- Integrity controls (honest limits): server timer, one attempt, shuffling, tab-switch/leave-page counter recorded for the admin (information only, not auto-punishment), no copy of the answer key on the device. A website cannot fully prevent cheating; this will be said in the UI/report.
- Results: computed once by the server at submission, stored; hidden from students until `release_at` has passed AND the admin has not put the result on hold. Students can never read other students' attempts or unreleased results. Corrections only through an admin function that records admin, reason, date, previous and new value; the student sees the corrected value only after release.
- Every admin action writes to the audit log. Live DB is changed only with your written approval.

## 6. Marking and results
- Each question is worth total_marks / number_of_questions (equal weighting). Score = correct x that value, rounded to 2 decimals; percentage; Pass/Fail against the pass mark; status (Submitted, Auto-submitted, Missed/Absent for eligible students with no attempt).
- If several attempts are allowed, the result counts the BEST attempt (alternative: latest) - see decisions.
- Before release the student sees exactly your wording: "EXAMINATION SUBMITTED SUCCESSFULLY! ... Your results will be released on <date>. Please return to your Student Dashboard on the result release date."
- Admin results dashboard: all attempts, per-student detail, filters (department, programme, level, semester, course, exam, status), pass/fail counts, average/highest/lowest, score distribution, CSV export, change release time, "release now", "withhold", audited corrections. Student dashboard: released results, performance history.

## 7. Pages (all mobile-first, same navy/green/gold style, tested at 360-1440 px)
Admin: `admin-exams.html` (list + form), `admin-exam-results.html` (results + stats + corrections). Student: `exams.html` (upcoming / open now / late window / submitted / results released), `exam-run.html` (runner), `my-results.html`. Nav + dashboard cards added.

## 8. Tests (local PostgreSQL + mock-browser, as in Stages 1-7)
Eligibility by dept/programme/level/semester and explicit list; cannot start before S or after E+L; main-period and late-window deadlines; late starter timer; auto-submit at E and at window end (lazy + sweep function); answers after deadline rejected; duplicate-attempt prevention and admin-granted extra attempt; random selection and option shuffle; snapshot unaffected by later question edits; marking correctness; no answer key or unreleased result readable by students; delayed release gate, hold, release-now; corrections audit trail; student isolation; anon denied; offline autosave; layouts; no JS errors; full regression of Phases 1-7 and Stage 1 (all suites re-run). Report states clearly what was tested locally/mock and what was NOT tested on real Supabase, a real phone or under real load.

## 9. Risks and limits
- Free Plan: 60 DB connections and shared CPU. A very large cohort starting at the same minute could slow down. Mitigation: tiny queries, no answer-key reads, load test locally; if cohorts are large, Supabase Pro may be needed (not started without your approval). Also a Free project pauses after a week of inactivity: keep it active before exam day.
- pg_cron: available and free; I will test the sweep logic locally and, at deployment time only, ask your approval to install the extension on live. Without it, the lazy method still guarantees correct marks; only "attempts nobody opens" would be closed later.
- Plain-text questions only (no images) as in Stage 1.
- Exam questions must not leak to practice (see decision 2).

## 10. Decisions I need from you (my recommendation first)
1. Pass mark entered as a PERCENTAGE of total marks (recommended).
2. Separate exam questions from practice: add a `usage` field to questions (practice / exam / both). Existing questions stay "practice". A small ADDITIVE change to the Stage 1 `questions` table and Question Bank form (recommended; otherwise exam questions could appear in free practice).
3. Several attempts: best attempt counts (recommended), default 1 attempt.
4. After release, show only score/percentage/pass-fail, NOT the answer review, unless the admin turns review on per exam (recommended).
5. No notification tables in Stage 2: use dashboard cards and the My Exams page; the notification centre comes in a later stage (recommended).
6. Multi-course exams: admin sets how many questions come from each course (recommended).
7. Results export as CSV only in this stage (recommended); PDF later.
8. pg_cron: install on live at deployment time, only after separate written approval (recommended).

## 11. Delivery
New branch `stage-2-exams-results`; migrations 0016 (exams) and 0017 (results) with rollbacks; tests; `STAGE2_REPORT.md` with files, migrations, RLS, functionality, test/security/regression results, limitations, review steps; ZIP. Then I STOP and wait for your written approval before applying anything to live, merging, or starting Stage 3.
