# Live test checklist (run against YOUR real Supabase project)
Phase 2 is NOT verified against real Supabase until you tick these. Use two test email addresses you own. Report any failure with a screenshot.

1. [ ] Run `supabase/tests/verify_live_project.sql`; every result matches its EXPECTED line.
2. [ ] Register on `register.html` (choose Midwifery). You get the "check your email" message; an email arrives (check spam).
3. [ ] Try to log in BEFORE confirming: refused with "confirm your email" (and the resend button works).
4. [ ] Click the confirmation link, then log in: you reach `dashboard.html` showing your real name, department, institution, level, status Active.
5. [ ] Register the same email again: you are told the account already exists. No second account in Authentication > Users.
6. [ ] Wrong password: "Incorrect email or password."
7. [ ] Edit your phone on the dashboard and save; refresh; change persists. Check `profiles` in Table Editor.
8. [ ] Log out; open `dashboard.html` directly: you are sent to login.
9. [ ] Forgot password with your email and with a made-up email: same neutral message; real email receives a link; link opens `reset-password.html`; setting a new password works; old password stops working. (Open the link in the SAME browser/device that requested it.)
10. [ ] As that student, open `admin-dashboard.html`: refused and signed out.
11. [ ] Create the first admin (SETUP step 5). Log in at `admin-login.html`: overview counts equal the Table Editor, student list/search/filter work.
12. [ ] Deactivate your second test student in the admin page; that student can no longer log in ("deactivated"). Activate again; login works.
13. [ ] In Table Editor, set your admin's `is_active` to false: admin page refuses you. Set back to true.
14. [ ] In the browser console, signed in as a student, run: `await NP.client().from('profiles').update({account_status:'active', department_id:'x'}).eq('id','x')` and confirm you get a permission error; `await NP.client().from('admins').select('*')` returns an empty list.
15. [ ] Test all of the above on an Android phone and an iPhone if available.
