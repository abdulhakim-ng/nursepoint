# Live test checklist - Phase 4 (run on your real site after applying 0009-0011)

Use one admin account and two student accounts (one General Nursing, one Midwifery). Tick each item.

**Admin (Books)**
1. Admin dashboard shows a Books section with real counts (0 at first).
2. Add a book (General Nursing) with a small PDF and a cover; Read Online 500, Download 1000; save as draft.
3. Edit it: change only the Read Online price; the Download price must stay 1000.
4. Try a non-PDF file and a PDF over 25 MB: both refused.
5. Publish it; unpublish it; publish again; mark it Featured.
6. Add a book for ALL DEPARTMENTS with Read Online 0 (free) and Download 300.
7. Add a Read-Online-only book (Download turned off) and a Download-only book.
8. Search by title and by author; filter by department and by status.
9. Replace the PDF and the cover of a book.

**Student (Bookstore)**
10. General Nursing student sees own-department and ALL-department books, not drafts, not Midwifery books.
11. Search by title/author; filter by department and subject.
12. Cards and the book page show two separate prices; unavailable products say "Not available".
13. Paid book without access: no Read/Download buttons and a clear message (payment is not built yet).
14. Free Read Online opens in the reader: page buttons, page number, zoom +/-, Fit width, Back to book. Check on your phone.
15. Close the reader on page 5 and reopen: it resumes at page 5.
16. Free Download works and the file opens.

**Access separation (most important)**
17. Admin > edit a paid book > Manual access: grant **Read Online** to the student. Student can read it but has NO Download button.
18. Same student: try to open the Download file by any trick (change the link, type a different book id in the address): nothing is given.
19. Admin grants **Download** (and revokes Read Online) to the student: Download works, the reader says no access.
20. Revoke access: the student loses access at once.
21. Midwifery student cannot open the General Nursing book page or its files.
22. My Books shows only that student's own access; Purchase history is empty (no payments exist yet).
23. Student cannot open admin-books.html (sent to admin login).
24. Delete a book that has access records: refused (unpublish instead). Delete a book with none: works and its files are removed.
25. Phone check at 360-430 px: Books, book page, reader, My Books, admin Books: no sideways scrolling, buttons easy to tap.
26. Phase 1-3 still work: login, dashboards, courses, enrollment.
