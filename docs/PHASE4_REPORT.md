# Phase 4 report - Complete Book Management and Online Bookstore

Status: built and tested locally/with mocks; NOT yet applied to the live Supabase project; awaiting your review. Phase 5 has not been started.

## What was built
- Admin Book Management (`admin-books.html`): add, edit, replace cover and PDF, publish/unpublish, feature, delete where safe, search by title/author, filter by department and status, real statistics, manual access grant/revoke.
- Each book: title, author, description, cover, PDF, table of contents, department (or ALL departments), subject, optional year and ISBN, Read Online price, Download price, status, featured, date uploaded.
- Separate Read Online and Download prices and permissions: free, paid, offered or not offered, each independently.
- Student bookstore (`books.html`), book details (`book.html`), online reader (`reader.html`, PDF.js), My Books (`my-books.html`), dashboard sections; the home page Featured Books now shows real books to signed-in students.
- Database: migrations 0009-0011; tables `books`, `book_purchases`, `book_access`, `reading_history`; private PDF bucket, public cover bucket; RLS; secure functions; Payments-phase hook.

## Not built (by design)
No payment gateway and no simulated payments: paid access can only come from `fulfil_book_purchase` (service role, Payments phase) or from an admin's manual grant. Students cannot buy yet and the pages say so.

## New files
`admin-books.html`, `books.html` (rebuilt), `book.html`, `reader.html`, `my-books.html`; `assets/js/books-common.js`, `admin-books.js`, `books.js`, `book.js`, `reader.js`, `my-books.js`; `supabase/migrations/0009_books_tables.sql`, `0010_books_rls_functions.sql`, `0011_book_storage.sql`; `supabase/tests/rls_tests_phase4.sql`, `verify_live_project_phase4.sql`; `tests/run_mock_tests_phase4.py`; docs `APPLY_PHASE4_MIGRATIONS.md`, `LIVE_TEST_CHECKLIST_PHASE4.md`, `PHASE4_REPORT.md`, `test-results-mock-frontend-phase4.txt`.
## Modified files
`index.html`, `admin-dashboard.html`, `dashboard.html`, `admin-courses.html`, `admin-enrollments.html`, `my-courses.html`, `course.html` (navigation); `assets/css/styles.css`; `assets/js/main.js` (sample books removed), `books-data.js` (sample list emptied), `admin.js`, `dashboard.js`, `auth.js` (return-to-page list); `supabase/tests/run_local_db_tests.sh`; `tests/mock-supabase.js`; docs `SECURITY_REPORT.md`, `TEST_REPORT.md`, `README.md`.

## Decisions for you to review
1. Books are visible to signed-in users only (home shows a log-in prompt to visitors).
2. Two private PDF copies per book (needed to separate Read and Download in storage): uses double storage; limit 25 MB per PDF.
3. Free product = price 0 with the product turned on; no database row is needed. If you later raise the price, students lose access unless they hold an entitlement.
4. Admin manual grant exists so you can test and support students before payments exist.
5. Covers are public images; PDFs are private.
6. Your spec's closing lines mention "Phase 5"; I treated this as Phase 4 and did not start anything else.

## Outstanding issues
Real PDF.js rendering and all live Supabase checks are still to be done (see the checklists). PDF.js has no integrity hash yet (see SECURITY_REPORT).
