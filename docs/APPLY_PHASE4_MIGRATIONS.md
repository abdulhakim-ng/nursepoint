# Applying the Phase 4 migrations (books and bookstore)

Project: **NURSEPOINT ACADEMY** only (never the ILMI & LAW HUB project). Apply in order, one at a time, in Supabase > SQL Editor. Each must say "Success".

1. `supabase/migrations/0009_books_tables.sql` - tables `books`, `book_purchases`, `book_access`, `reading_history`, constraints, triggers.
2. `supabase/migrations/0010_books_rls_functions.sql` - privileges, Row Level Security, access function, admin functions, the Payments-phase hook.
3. `supabase/migrations/0011_book_storage.sql` - public bucket `book-covers` and PRIVATE bucket `book-files` with their policies.

Do NOT edit migrations 0001-0008. After applying, run `supabase/tests/verify_live_project_phase4.sql` (read-only) and compare with the expected results written in its comments.

Then publish the website files (the `phase-4-books` branch) to GitHub `main`. Merge only after the migrations succeeded, so the site and the database match.

Cost: everything uses the Free plan. Storage: each book PDF is kept twice (one reading copy, one download copy), so a 10 MB book uses 20 MB of the Free plan storage. PDF.js (the reader library) is free and loaded from a public CDN.
