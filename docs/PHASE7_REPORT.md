# NURSEPOINT ACADEMY - Phase 7 report: Lecture Notes and Study Guides

**Branch `phase-7-notes-guides`. NOT merged. Migration 0014 NOT applied to live Supabase. Nothing deployed.**

## Design
Lecture notes and study guides are rows of the existing `books` table with `kind` (`book` | `lecture_note` | `study_guide`). They therefore reuse, unchanged: private PDF storage, prices, Read/Download products, `book_access`, `book_access_allowed`, Paystack Edge Functions, the PDF reader, reading history. No new payment system. Existing books keep `kind='book'`.
New: `books.kind`, `books.topic` (+ grants for programme/level/semester/course columns), `study_guide_content` (readable only when `book_access_allowed(...,'read_online')`), `resource_bookmarks` (own rows, written only via `toggle_resource_bookmark`), `record_guide_view` ("recently viewed", reuses `reading_history`), `admin_resource_stats`, `admin_book_stats` now counts only books.
Free = price 0 (existing rule). Students see own department + shared (`applies_to_all`) items; admin assigns department/shared.
Study guide without PDF: allowed to publish only with content, Read Online on, Download off (DB trigger). `kind` is immutable.

## Frontend
admin-notes.html, admin-guides.html (generated from the book admin page, parameterised by kind), lecture-notes.html, study-guides.html (replace the "coming soon" placeholders), guide.html, dashboard "My library", bookstore/home/dashboard counters filtered to `kind='book'`.

## Tests - what was and was NOT tested
| Level | Result |
|---|---|
| Local PostgreSQL (not Supabase) - Phase 7 RLS/function suite | 67/67 pass |
| Local PostgreSQL regression (0001-0013 suites) | 79, 95, 106, 168, 93 - all pass |
| Mock-browser (simulated supabase-js, Playwright) - Phase 7 | 84/84 pass (creation/edit, PDF upload, guide creation, filters, search, publish/unpublish, delete confirmation, free/paid, Read vs Download, student/admin authorisation, bookmarks, recently viewed, 6 layouts) |
| Mock-browser regression Phase 2/3/4/5/6 | 64, 86, 34, 79, 57 - all pass |
| Link check / secret scan | 38 pages, no broken links; no secret keys (only warning comments/guards) |
| **Real Supabase** | **NOT tested** (migration not applied; permission not given) |
| **Real Paystack payment of a note/guide** | **NOT tested** (reuse of the Phase 5 flow is by design; verified only via simulated entitlement rows) |
| **Real phone/device** | **NOT tested**; layouts checked in headless Chromium at 360/390/430/768/1024/1440 px |
| Edge Function tests | not re-run (no Edge code changed) |

Note: one Phase 4 mock test raced on a transient "Saving..." message; it was made deterministic (test change only).

## Known limitations
- Study-guide content is plain text (line-based lists); no rich-text editor.
- Level/semester student filters match by name across programmes.
- Past Questions and CBT do not exist yet; nothing here depends on them.
- Deleting a note with purchase/access records is blocked (unpublish instead), same as books.
- "My Books" page also lists notes/guides that were purchased.
