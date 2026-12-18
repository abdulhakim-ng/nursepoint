# Paystack setup guide (Test Mode first)
1. Create a free account at https://paystack.com and verify your email. Use **Test Mode** (toggle in the dashboard). Do NOT use live keys yet.
2. Dashboard > Settings > API Keys & Webhooks: copy the **Test Secret Key** (`sk_test_...`). Never send it in chat, e-mail or GitHub.
3. Supabase Dashboard (project NURSEPOINT ACADEMY) > Edge Functions > Secrets, add:
   - `PAYSTACK_SECRET_KEY` = your sk_test key
   - `SITE_URL` = https://abdulhakim-ng.github.io/nursepoint
   - `ALLOWED_ORIGINS` = https://abdulhakim-ng.github.io
4. Deploy the three functions (after you give permission, Claude can deploy them): `paystack-initialize`, `paystack-verify` (JWT required) and `paystack-webhook` (JWT **off**, it is verified by signature).
5. Paystack > Settings > API Keys & Webhooks > Test Webhook URL: `https://fxccmiochtunydeukxto.supabase.co/functions/v1/paystack-webhook`
6. Apply migration 0012 (see APPLY_PHASE5_MIGRATIONS.md), then in Admin > Payments > Payment Settings check the fee values against your Paystack pricing and tick "Payments enabled".
7. Run `LIVE_TEST_CHECKLIST_PHASE5.md` with Paystack test cards. Report the results to Claude.
8. Live Mode only after your explicit approval: Paystack activates your business, you replace the secret with `sk_live_...`, and tick "live mode approved".
