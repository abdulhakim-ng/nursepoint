# Connect your own Supabase project (you keep full ownership)

Everything below is done in YOUR accounts. Nothing is shared with the developer. Keep the project **exclusively for NursePoint Academy** (do not reuse another project's database).

## 0. Cost (read first)
- Supabase **Free plan** is enough to start and needs no card. Phase 2 uses only Auth + Postgres + RLS (Storage is not used yet).
- Free plan limits you should know (check the current numbers on supabase.com/pricing): a free project is **paused after about one week without activity** (you can un-pause it in the dashboard), and database size, monthly active users and bandwidth are capped.
- **Confirmation / reset emails:** Supabase's built-in email sender is intended for testing and has a very low hourly limit. Before real students register, set up **custom SMTP** (Authentication > Emails > SMTP Settings) with a provider you trust. Many providers have a free tier, but you must confirm their current limits and terms. This is the most likely thing to need attention at launch.
- Paid Supabase plans (e.g. to avoid pausing) are optional and **not required for Phase 2**. Nothing was implemented that forces a payment. Decide on this yourself later.

## 1. Create the project
1. supabase.com > sign in > New project. Name it e.g. `nursepoint-academy`. Choose the region nearest your students. Save the database password in your password manager (it is never used by the website).

## 2. Create the database (run the migrations in order)
SQL Editor > New query. Paste and run each file, one at a time, in this order:
`supabase/migrations/0001_departments.sql` > `0002_profiles_admins.sql` > `0003_functions_triggers.sql` > `0004_rls_policies.sql` > `0005_admin_rpc_bootstrap.sql`.
Each should end with "Success". Then run `supabase/tests/verify_live_project.sql` query by query and compare with the EXPECTED lines.

## 3. Authentication settings (Authentication menu)
- **Sign In / Providers > Email:** enabled; **Confirm email: ON**. Turn off other providers you do not need.
- **Password requirements:** minimum length 8; require lower-case, upper-case and digits (the website enforces the same rules).
- **URL Configuration:** *Site URL* = your website address, e.g. `https://YOURNAME.github.io/REPO/`. *Redirect URLs* = add `https://YOURNAME.github.io/REPO/login.html` and `https://YOURNAME.github.io/REPO/reset-password.html` (and your custom domain versions later). Without this, email links will not return to your site.
- **Emails > Templates:** you may edit wording. Keep the default link placeholders.
- Recommended before launch: enable CAPTCHA protection (Authentication > Attack Protection) and review rate limits.

## 4. Put the PUBLIC settings into the website
Project Settings > API. Copy **Project URL** and the **Publishable key** (older projects call it the *anon public* key) into `assets/js/supabase-config.js`:
```js
window.NP_SUPABASE = { url: "https://xxxx.supabase.co", publishableKey: "sb_publishable_..." };
```
**Never** paste the `service_role` key, a `sb_secret_...` key or the database password anywhere in the website. The site refuses to sign anyone in if it detects a secret key there.

## 5. Create the first administrator (owner only)
1. Register normally on the website (or Authentication > Users > Add user, tick *Auto Confirm*), and confirm the email.
2. In the SQL Editor run: `select private.bootstrap_first_admin('your-email@example.com');`
   It works only while there are no admins, only for a confirmed account, and cannot be called from the website.
3. Open `admin-login.html` and log in. Further admins are added by you manually in the SQL Editor (`insert into public.admins ...`). To remove admin access set `is_active = false` (takes effect immediately).

## 6. Publish
Push the folder to your GitHub repository and enable GitHub Pages (Settings > Pages > branch `main`, `/ (root)`). The `supabase/`, `docs/` and `tests/` folders will also be public; they contain no secrets. Delete `tests/` and `supabase/tests/` from the published site if you prefer.

## 7. Check it really works (I could not do this for you)
Follow `docs/LIVE_TEST_CHECKLIST.md` on your phone and a computer.

## 8. Library note
The site loads `@supabase/supabase-js` pinned to version 2.97.0 from the jsDelivr CDN (see `AUTH_SCRIPTS` in each auth page). For maximum safety download that file into `assets/vendor/` and load it from there with a Subresource-Integrity hash, then retest.
