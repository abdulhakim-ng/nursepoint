# Applying Stage 1 (ONLY after the owner's written approval)

Nothing here has been run on the live database.

1. Back up / note the current state (Supabase dashboard > Database > Backups, or export).
2. Apply `supabase/migrations/0015_cbt_practice.sql` (Supabase SQL editor, or ask Claude to apply it after written approval).
3. Verify: 6 new tables with RLS on; the 11 functions exist; one global row in `practice_settings`.
4. Merge branch `stage-1-cbt-practice` into `main` so GitHub Pages publishes the new pages.
5. In the Admin Dashboard open Question Bank, add questions, publish; open CBT Settings to adjust rules.

Rollback: run `supabase/rollback/0015_rollback.sql` (drops only the CBT objects; questions and attempts are lost).
