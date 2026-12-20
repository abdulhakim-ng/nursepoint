# Applying migration 0014 (Phase 7: Lecture Notes and Study Guides)

**Status: NOT applied to the live Supabase project. Apply only after the owner gives written permission.**

1. Take a backup/snapshot of `profiles`, `courses`, `books`, `book_access`, `book_purchases`, `reading_history` (Supabase dashboard -> Database -> Backups, or export tables).
2. Supabase dashboard -> SQL Editor -> paste `supabase/migrations/0014_notes_guides.sql` -> Run. (Migrations 0001-0013 must already be applied.)
3. Verify (read-only):
   - `select kind, count(*) from public.books group by 1;` -> every existing row is `book`.
   - `select relname, relrowsecurity from pg_class where relname in ('study_guide_content','resource_bookmarks');` -> both `true`.
   - Departments still 3; no book changed.
4. Storage: NO new buckets. Lecture notes and guide PDFs use the existing private `book-files` bucket (`<id>/read.pdf`, `<id>/download.pdf`) and public `book-covers`; existing storage policies already apply because notes are rows of `books`.
5. Rollback: `supabase/rollback/0014_rollback.sql` (refuses to run while any note/guide exists; delete them first). Existing books are never touched.
6. Then merge `phase-7-notes-guides` into `main` (GitHub Pages redeploys the site). The new pages need the migration, so apply it BEFORE merging.
