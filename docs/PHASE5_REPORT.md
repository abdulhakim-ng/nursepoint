# NURSEPOINT ACADEMY - Payments Phase (Paystack) Report

Status: **built and tested locally. NOT applied to the live Supabase project. NOT deployed. No Paystack account/keys exist yet. No Paystack Test Mode or Live Mode test has been performed.**

## 1. What was built
- Paystack checkout for books: separate **Read Online** and **Download** prices, independent access.
- **Customer Pays is the default** fee policy (student pays book price + Paystack fee; academy receives the book price). Owner-pays is a setting.
- Checkout page shows book price, Paystack fee and final total **before** payment (figures come from the database, never from the browser).
- Server-side initialization and verification (Supabase Edge Functions `paystack-initialize`, `paystack-verify`) and a signed webhook (`paystack-webhook`, HMAC-SHA512, idempotent).
- Access is granted only by the database function `record_verified_payment`, called by the Edge Functions with data returned by Paystack's verify API. The success URL alone never grants access.
- Student **My Payments** page and dashboard summary. Admin **Payment Management** (statistics, search, filters, detail, audit history, settings, manual-refund recording).
- Manual refunds: refund in the Paystack Dashboard, then record it here (no automatic refund API calls).
- Fees are not hardcoded: table `payment_settings` (percent 1.5 %, flat 100, flat waived below 2,500, cap 2,000, NGN) editable by the admin.
- Existing design, dashboards, accounts and bookstore preserved. New migration `0012_payments.sql` only (no edits to applied migrations).

## 2. Cost report
| Item | Cost |
|---|---|
| Supabase Free (database, auth, Edge Functions - 500,000 invocations/month) | 0 |
| GitHub Pages | 0 |
| Paystack account | no monthly fee; per-transaction fee only |
| Paystack local cards/transfer: 1.5 % + 100 (100 waived under 2,500; capped at 2,000) | paid by the student (Customer Pays default) |
| International cards (3.9 % + 100) | cannot be known before payment: checkout shows the local fee; any difference is absorbed by the academy; actual fee is stored per transaction |
| New paid services | **none** |
Check your own merchant pricing in the Paystack Dashboard and edit Payment Settings if it differs (e.g. educational rate).
Example (Customer Pays): 500 -> fee 7.63 -> total 507.63; 1,000 -> 15.24; 2,490 -> 139.46 (flat applies); 200,000 -> fee capped at 2,000.

## 3. Test results - what each one really is
| Test | What it proves | Result |
|---|---|---|
| Local PostgreSQL (stub of Supabase auth), Phase 2/3/4/5 suites | tables, RLS, functions, fee math, guards, refunds | 79/79, 95/95, 106/106, **168/168** |
| Edge Function handler tests (real local PostgreSQL + **FAKE in-memory Paystack**) | init/verify/webhook logic, signature, idempotency, mismatch, outage | **79/79** |
| Mock-frontend (Playwright + simulated supabase-js) Phase 2/3/4/5 | pages, messages, flows, layouts 360-1440 px | 64/64, 86/86, 126/126, **79/79** |
| Link/asset check | 34 pages, no broken links | passed |
| **Real Supabase** | - | **not performed in this phase** (nothing applied) |
| **Paystack Test Mode** | - | **NOT performed** (no account/keys yet) |
| **Paystack Live Mode** | - | **NOT performed** |
Raw outputs: `docs/test-results-*.txt`, `docs/function-test-results.txt`. Screenshots: `tests/screenshot-checkout-*`, `payment-success-*`, `payment-failed-*`, `my-payments-*`, `admin-payments-*` (390 and 1440 px).

## 4. Security summary
- Paystack secret key lives only in Supabase Edge Function secrets (`PAYSTACK_SECRET_KEY`); never in the frontend, GitHub or database. The owner enters it personally.
- Browser sends only `{book_id, purchase_type}` or `{reference}`. Price, fee, amount, student and email are decided on the server.
- `book_purchases`: students cannot insert/update; money fields are immutable; success requires verification; `record_verified_payment` is service_role only.
- Amount, currency and email are compared with Paystack's verify response; any difference -> `mismatch`, no access.
- Live key (`sk_live_`) is refused until the admin ticks "live mode approved".
- Webhook: signature checked on the raw body first; event stored once (idempotent); body never trusted, Paystack is asked again.
- Read Online access never includes the PDF download; PDFs stay private (signed links only).
- Admin RPCs check `is_admin()`; students cannot become admins. ILMI & LAW HUB project is untouched.

## 5. Known limits / remaining issues
1. Real Paystack behaviour (redirects, webhooks, fees on real cards) is untested until you run the Test Mode checklist.
2. International-card fee difference is absorbed by the academy.
3. Webhook refund events are trusted through the signature only.
4. No bundle product: buying Read and Download is two separate payments.
5. Deno is not available in the build sandbox; Edge Function code was tested under Node with injected dependencies. Deployment on Supabase may reveal small runtime differences - fix before Live Mode.
6. Pending payments older than 60 minutes become "abandoned" (a late genuine success still verifies).

## 6. Files
New: `supabase/migrations/0012_payments.sql`, `supabase/rollback/0012_rollback.sql`, `supabase/functions/{_shared,paystack-initialize,paystack-verify,paystack-webhook}`, `supabase/config.toml`, `supabase/tests/{rls_tests_phase5.sql,run_function_tests.sh,functions/}`, `checkout.html`, `payment-result.html`, `my-payments.html`, `admin-payments.html`, `assets/js/{payments-common,checkout,payment-result,my-payments,admin-payments}.js`, `tests/run_mock_tests_phase5.py`, docs.
Modified: `styles.css` (payments block), `books-common.js`, `book.js`, `auth.js`, `my-books.js`, `dashboard.js`, `admin.js`, navigation and dashboard pages, `tests/mock-supabase.js`, Phase 4 mock test (new status names).
Next steps: see `APPLY_PHASE5_MIGRATIONS.md`, `PAYSTACK_SETUP_GUIDE.md`, `LIVE_TEST_CHECKLIST_PHASE5.md`.
