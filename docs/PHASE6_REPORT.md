# Phase 6 - Programme structure, academic levels and curriculum management

Branch: `phase-6-programmes`. Not deployed. Live database NOT modified. Paystack Test Mode untouched; Live Mode not enabled; no payments or refunds.

## Structure
| Department | Programme | Status |
|---|---|---|
| General Nursing | ND Nursing | Verified: 2 years, ND I/ND II, 2 semesters each |
| General Nursing | HND Nursing | Verified: 2 years, HND I/HND II, 2 semesters each; clinical attachment (one year, after HND II) recorded separately |
| Community Nursing | Community Nursing | PENDING verification |
| Midwifery | Basic Midwifery | PENDING verification |
| Midwifery | ND Community Midwifery | PENDING verification |
Sources: NBTE ND (General) Nursing and HND Nursing curricula, 2018 (links stored in the database). No course codes, credit units or course lists were imported.

## What was built
- Migration 0013 + rollback; composite foreign keys so a student/course/book can never hold a level from another programme or a programme from another department.
- Registration: Department -> Programme -> Level -> Semester. Pending programmes are labelled and show no levels/semesters.
- Dashboard: "My academic profile" card; existing students are prompted, never auto-assigned. Students can pick their programme once; later only level/semester inside it. Programme/department change = admin only.
- Admin > Programmes: list with Verified/Pending badges, edit verification status, source, notes, duration, publish/unpublish, levels, semesters, attachments, recent audit entries. A programme cannot be verified without levels+semesters; verified structure is locked.
- Admin students: academic placement shown and editable. Admin courses: optional programme/level/semester/credit units.
- Books: relation columns only (no UI/RLS change), ready for future filtering of books, notes, guides, past questions, CBT.
- Audit log of admin changes (academic_audit_log, admin read only).

## Tests (what each one is)
| Suite | Type | Result |
|---|---|---|
| rls_tests_phase6.sql | Local PostgreSQL + Supabase stubs (NOT real Supabase) | 93/93 |
| Phase 2-5 DB suites | same | 79, 95, 106, 168 all pass |
| Edge function tests | local PostgreSQL + fake Paystack | 79/79 |
| run_mock_tests_phase6.py | Playwright + simulated Supabase | 57/57 |
| Phase 2/3/4/5 mock suites | same | 64, 86, 126, 79 |
| Layout 360/390/430/768/1024/1440 | Playwright | no horizontal overflow |
| Link check | 35 pages, none broken; no secret keys in frontend |
NOT done: any test against the real Supabase project or the live site for this phase (migration not applied).
Phase 2 mock test changed on purpose: registration no longer asks the old "Level of study".

## Known limitations
- Course admin uses the published-programme catalogue, so an unpublished programme cannot be chosen for a course until published.
- Legacy `level_of_study` is kept only for old accounts.
