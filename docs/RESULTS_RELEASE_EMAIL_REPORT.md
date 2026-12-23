# Results Release Control + E-mail Notifications (branch `results-release-control-email`)

Status: built and tested LOCALLY only. NOT merged, NOT applied to live Supabase, NOT deployed, no Edge Function deployed, no e-mail provider connected.

## Findings (existing system)
- Results release is time-based: `private.exam_released(e)` = `now() >= release_at` and no hold. There is no scheduled "release task", so an old schedule can never release results once `release_at` is moved. The pg_cron job only closes attempts.
- Stage 2 already had `admin_set_result_release` and `admin_release_results_now` (no e-mail, no old-time history). They now call the new audited logic.
- No e-mail infrastructure existed (only Supabase Auth mails). No notification tables (Stage 2 decision), so new tables were required.
- Eligible students = `private.exam_eligible(exam, student)` for active students. Audience: schedule change and announcement go to all eligible students; the "results released" e-mail goes to eligible students who have a result.

## 1. Features
A. Change release time (future only, never releases; old time kept; e-mail to eligible students). B. Release Now (Emergency Release) with confirmation (title, number of students), once per exam, e-mails students with results. C. Emergency announcement with preview, recipient count, confirmation; results and release time untouched; e-mail states results are not necessarily released. Status SCHEDULED / RESCHEDULED / RELEASED, last change, e-mail status counts, release history, announcement history, e-mail log, "Send queued e-mails", "Retry failed e-mails".

## 2. Database (migration 0021, rollback `supabase/rollback/0021_rollback.sql`)
exams: release_changes, release_changed_at, emergency_released_at. Tables: results_release_events, exam_announcements, email_notifications (queue + log; unique (kind, ref_id, student) = duplicate protection; statuses pending, sending, sent, delivered, failed, bounced). Admin functions: admin_reschedule_results, admin_emergency_release, admin_create_announcement, admin_release_overview, admin_email_log, admin_retry_failed_emails. Server-only (service_role) functions: email_is_admin, email_claim_batch, email_mark_result, email_apply_event. Edge Functions: `send-notifications` (admin JWT), `email-webhook` (secret).

## 3. Security
RLS admin-select only on the 3 tables; no writes for browser roles; sender functions are executable by service_role only; nothing new is anon-callable. Provider key only in Edge Function secrets. Recipients, subject and text come from the database queue, never from the request. Students cannot read the queue, so addresses are never exposed to students. Existing policies unchanged.

## 4. E-mail provider (decision needed, nothing enabled)
Code supports Brevo and Resend (secret `EMAIL_PROVIDER`). Brevo free: about 300 e-mails/day, a verified sender address (domain authentication recommended). Resend free: about 100/day (3,000/month), must verify a domain to mail other people. Verify the current limits on the provider's site before choosing. Secrets to set in Supabase: EMAIL_PROVIDER, EMAIL_API_KEY, EMAIL_FROM_ADDRESS, EMAIL_FROM_NAME (optional), EMAIL_WEBHOOK_SECRET (16+ chars), SITE_URL (optional). Webhook URL: `<project>/functions/v1/email-webhook?secret=<EMAIL_WEBHOOK_SECRET>`. "Sent" = accepted by provider; "delivered"/"bounced" only from provider webhooks. Resend webhook signature (Svix) is not verified; the secret in the URL is the protection.

## 5. Costs
None required. Free tiers only; if a class is larger than the daily free limit, the rest stays queued for the next day (press "Send queued e-mails"). No Supabase upgrade.

## 6. Tests (all LOCAL / SIMULATED)
See the final summary in the chat for the executed numbers. E-mail tests use a fake in-memory provider: no real e-mail was sent and no real delivery was proven.

## 7. Limitations
- Retry is manual (button) plus backoff timestamps; there is no automatic background retry because that needs pg_net/pg_cron with a secret, which needs separate approval.
- A crash between provider acceptance and the database update could cause one duplicate e-mail (Resend has an idempotency key; Brevo does not).
- Rate limits of the provider apply (see above).
- Real provider delivery, webhook and real-Supabase behaviour are untested until you approve and configure them.

## Applying (only after written approval)
1. Apply 0021. 2. Deploy both functions (`send-notifications` with JWT check, `email-webhook` without). 3. Create the provider account and set the secrets. 4. Set the provider webhook. 5. Live test with a test exam and your own address. Rollback: 0021 rollback, delete the functions.

## Test results actually executed (local / simulated)
- Local PostgreSQL: new release suite 91/91; Stage 3 158/158; Stage 2 155/155; earlier suites 79, 95, 106, 168, 93, 68 and CBT 115, all 0 failures.
- E-mail Edge Function handlers vs local PostgreSQL with a FAKE provider: 41/41 (Brevo and Resend request shapes, retry/backoff, permanent failure, 5-attempt limit, webhook delivered/bounced, permissions).
- Mock-browser: new release suite 54/54; regression 64, 86, 126, 79 (payments), 57, 84, 84 (stage 1), 84 (stage 2, two lines updated to the new panel), 83 (stage 3).
- NOT tested: real Supabase, real Edge Function deployment, real e-mail sending/delivery, real provider webhooks.
