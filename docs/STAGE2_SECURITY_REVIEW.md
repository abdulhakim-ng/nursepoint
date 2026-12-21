> **UPDATE 2026-12-21:** 0016, 0017 and 0018 are APPLIED to live and pg_cron is ENABLED (jobs `nursepoint-exam-sweep` every minute, `nursepoint-cron-history-cleanup` daily). Statements below saying pg_cron is not enabled or migrations are not applied describe the pre-approval state. See STAGE2_REPORT.md.

# Stage 2 security review

Scope: migrations 0016/0017, the new pages and scripts. Method: reading the SQL, the local PostgreSQL test suite (155 tests for Stage 2, plus all earlier suites), mock-browser tests. Nothing was tested against the real Supabase project.

| Area | Control | Evidence |
|---|---|---|
| Table access | RLS on every new table; only admins may SELECT; students/anon have no INSERT/UPDATE/DELETE and read nothing directly | tests: student sees 0 rows in exams, exam_attempts, snapshots, results, corrections, audit log; direct inserts refused |
| API surface | all functions revoked from public/anon; EXECUTE granted to `authenticated` only; every function checks `is_admin()` or `is_active_student()` itself | tests: anon calls refused (42501); student calling admin functions refused |
| Answer privacy | `get_exam_attempt` never returns `is_correct`/explanations while in progress; after closing it returns status and release time only; marks come only from `my_exam_results()` after release; review only if released AND enabled per exam | tests + mock browser (no answer key in page) |
| Server clock | deadlines computed with `now()` in the database; the browser timer is display only; late saves are refused and the attempt auto-submitted | tests: save after deadline returns closed, status `auto_submitted` |
| Windows | start allowed only in main/late window; deadline capped at scheduled closing (main) or late-window end (late) | tests |
| Duplicate attempts | advisory lock + partial unique index (one open attempt) + unique (exam, student, attempt_no) + attempt limit (+ admin-granted extras, audited) | tests |
| Eligibility | explicit list, or department/programme/level/semester rules, checked server-side on every call; deactivated students refused | tests |
| Cross-student access | attempt functions filter by `auth.uid()`; another student gets "not found" | tests |
| Snapshot integrity | each attempt stores the question and options at start; marking and review read only the snapshot; editing/archiving a question later changes nothing; questions used by exam attempts cannot be deleted | tests |
| Result release | gate `now() >= release_at AND not hold AND published`; DB constraint forbids a release time before closing + late window; "release now" refused while the exam can still be sat; hold supported | tests |
| Corrections | admin only, reason ≥ 5 chars, range-checked, previous value stored in `result_corrections`, audited; re-marking never overwrites a corrected result | tests |
| Secrets | no service-role/secret key in any file; only the publishable key is used in the browser; the other Supabase project is not referenced | secret scan |
| CSV export | built in the browser from admin-only data; cells beginning `= + - @` are prefixed to prevent spreadsheet formula injection | code review |
| Stage 1 / Phases 1–7 | unchanged tables and policies; 3 functions replaced with the `usage` rule only | all earlier suites pass |

## Known limits (be honest with students and staff)
- Integrity controls are reasonable, not cheat-proof: random questions and option order, a server timer, autosave and tab-switch counting (information for the admin, no automatic penalty). A student can still use a second device or help from another person.
- Tab-switch counts rely on the browser reporting visibility; they are advisory.
- Questions are plain text (no images/formulas yet).
- Real-load behaviour (hundreds starting at once), real phones and the real Supabase project have not been tested.
- Without pg_cron, an attempt abandoned by a student is closed the next time anything reads it (their next visit, an admin opening results, or "release now"). Marks are identical either way because the deadline is fixed at start.
