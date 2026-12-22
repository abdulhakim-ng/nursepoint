# Applying Stage 3 migrations (ONLY after written approval)

1. Back up / confirm Stage 2 is live (0016–0018).
2. Apply `supabase/migrations/0019_certificates.sql`, then `0020_hall_of_fame.sql` (SQL editor or migration tool) on project `fxccmiochtunydeukxto` only.
3. Run advisors; expect intentional anon-callable `verify_certificate` and `hall_of_fame`.
4. Live checks: enable certificates on a test exam, issue, open the verify link while logged out, revoke and re-check, publish Hall of Fame and view logged out, confirm students cannot call admin functions.
5. Merge branch, deploy (separate written approvals).

Rollback: run `supabase/rollback/0020_rollback.sql` then `0019_rollback.sql` (this deletes issued certificates and HoF settings).
