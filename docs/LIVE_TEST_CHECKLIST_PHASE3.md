# Phase 3 live test checklist (YOUR real Supabase project and the published site)
Nothing in Phase 3 has been tested against a real Supabase project yet. Use your admin account and at least two student accounts in DIFFERENT departments (for example one General Nursing and one Midwifery). Tick each line; send a screenshot of any failure.

## Setup
1. [ ] Migrations 0006, 0007, 0008 applied; `verify_live_project_phase3.sql` matches every EXPECTED line.
2. [ ] Website updated (branch merged into main); hard-refresh the pages.

## Admin (admin-login.html)
3. [ ] Admin dashboard shows a Courses section with zeros and links "Manage courses" and "Manage enrollments".
4. [ ] Add course: General Nursing, code `GNS 101`, level Year 1, 12 weeks, 2 objectives, status Unpublished. It appears in the list as Unpublished.
5. [ ] Add course for "All departments", code `ETH100`, status Published.
6. [ ] Add a Midwifery course `MW 101`, Published, with a cover picture from your phone. The picture shows on the course and is under 1 MB.
7. [ ] Adding another course with code `gns101`-style duplicates (same code, any case) is refused with "already used".
8. [ ] Edit a course title and save. Publish and Unpublish buttons in the list change the status.
9. [ ] Search by title, search by code, filter by department and by status.
10. [ ] Archive a course (status Archived); delete a course that has no students (asks to confirm).

## Students
11. [ ] General Nursing student sees GNS 101 (once published) and ETH100, NOT MW 101, NOT unpublished or archived courses. Search by title and by code works; the "Show" filter works.
12. [ ] Midwifery student sees MW 101 and ETH100 only.
13. [ ] Open a course's details: title, department, code, level, duration, description, objectives and your enrollment status show correctly.
14. [ ] Enroll: status becomes Active (or Pending if you ticked "needs approval"). Enrolling again is refused / the button is gone.
15. [ ] Cancel enrollment, then Enroll again: works, still one record (see Table Editor > course_enrollments).
16. [ ] Student dashboard shows real numbers (available / enrolled / active / completed / pending) and your enrolled courses.
17. [ ] Paste a Midwifery course link (`course.html?id=...`) while logged in as the General Nursing student: "not available".
18. [ ] A course with "Enrollment is open" unticked shows "Enrollment closed" for students.

## Admin enrollments
19. [ ] Enrollments page lists student name, email, department, course, status, date. Approve a Pending one, Mark completed, Deactivate, Re-activate. Search by student, filter by course and status.
20. [ ] Admin dashboard enrollment numbers equal what the table shows.
21. [ ] Try to delete a course that has students: refused, told to archive. Unpublish a course with students: it disappears for the students but their enrollment records stay.

## Security spot checks (browser console on a STUDENT login; each must be refused)
22. [ ] `await NP.client().from('courses').insert({code:'HACK',title:'Hack',applies_to_all:true})`  -> error.
23. [ ] `await NP.client().from('course_enrollments').insert({course_id:'<any id>',student_id:'<your id>',status:'completed'})` -> error.
24. [ ] `await NP.client().rpc('admin_course_stats')` -> error "not_authorized".
25. [ ] `await NP.client().storage.from('course-covers').upload('x.jpg', new Blob(['x'],{type:'image/jpeg'}))` -> error.
26. [ ] Logged out, open `my-courses.html`: sent to login.
27. [ ] Phase 2 still works: register, login, dashboard, edit profile, forgot password, admin student list, activate/deactivate.
