# Applying migration 0012 (payments) - safe plan and rollback
**Do not apply until the owner gives explicit permission.**
## Pre-check (read-only, done on 2026-12-16)
book_purchases 0 rows, book_access 0, books 1, profiles 2, admins 1. No payment data exists, so the migration cannot damage records.
## Apply
1. Back up: Supabase Dashboard > Database > Backups (or export tables books, book_access, profiles).
2. Run `supabase/migrations/0012_payments.sql` (SQL Editor, or ask Claude once you give permission).
3. Verify: tables `payment_settings`, `payment_events`, `refunds`, `payment_audit_log` exist; `payment_settings` has 1 row with `fee_mode='customer'`, `payments_enabled=false`, `live_mode_approved=false`; RLS enabled on all.
4. Payments stay OFF until you switch them on in Admin > Payments > Payment Settings.
## Rollback
Run `supabase/rollback/0012_rollback.sql`. It drops the new functions/tables/columns and restores the earlier status constraint and functions. If real payments exist, export `book_purchases` first (the rollback removes the new columns).
