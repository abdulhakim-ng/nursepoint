# Apply Phase 6 (programmes and academic structure) - NOT YET APPLIED

Nothing in this phase has been applied to your live Supabase project, deployed, or merged to `main`.
Do it only after you review and give explicit written permission.

## Order (important)
1. Take a backup (Supabase Dashboard > Database > Backups) or export your data.
2. Run `supabase/migrations/0013_programmes.sql` once (SQL Editor, or ask Claude to apply it after you say so).
3. Only then merge the `phase-6-programmes` branch so GitHub Pages serves the new pages
   (the new pages call `programme_catalog()`; before the migration the site falls back to department-only registration).
4. Open Admin > Programmes and confirm 5 programmes appear (2 Verified, 3 Pending verification).

## What the migration does
- New tables: programmes, academic_levels, semesters, programme_attachments, academic_audit_log (RLS on, admin-only).
- New nullable columns on profiles (programme/level/semester), courses (programme/level/semester/credit units) and books (programme/level/semester/course).
- `level_of_study` on profiles becomes optional (kept for old data). No student is changed or assigned.
- Registration trigger validates programme/level/semester. Old cached pages (no academic data) still register.
- Student course visibility is filtered by programme/level/semester only where a course sets them.
- Seeds: ND Nursing and HND Nursing (verified, 2 years, 4 semesters, NBTE 2018 curricula) and Community Nursing, Basic Midwifery, ND Community Midwifery (PENDING, no levels/duration invented).

## Rollback
`supabase/rollback/0013_rollback.sql` removes all of the above (programme placements are lost; accounts, departments, books, courses, payments are kept). Back up first.

## Still PENDING (not invented)
- Community Nursing: official duration, levels, semesters.
- Basic Midwifery: official duration, levels, semesters.
- ND Community Midwifery: official duration, levels, semesters (not in the NBTE 2026 brochure; NMCN lists a Community Midwifery programme).
- Course lists, course codes and credit units for ALL programmes (later phase).
- ND Nursing SCWES period (sources conflict: 8 / 12-16 weeks / 4 months) - not recorded.
- Existing students (2 accounts) must complete their academic profile on first login.
How to complete a pending programme later: Admin > Programmes > Manage > add levels and semesters > enter duration and official source > set Verified > Published.
