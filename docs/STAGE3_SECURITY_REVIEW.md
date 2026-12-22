# Stage 3 security review (local tests only)
- No service-role/secret key in frontend; only the publishable key.
- All writes through SECURITY DEFINER functions with admin check; tables have RLS and no write grants.
- Students cannot issue, re-claim after revoke, read others' certificates, or call admin RPCs (tested locally).
- Tokens: 64 hex from two gen_random_uuid(); invalid tokens return a generic INVALID; no enumeration; invalid attempts are not stored.
- Public verify exposes only: number, student name, exam, programme, issue date, status. Public Hall of Fame exposes only the chosen name mode, programme, department, level, score.
- Revoked status is read live; reissue creates a new token, the old one stays revoked.
- ILMI & LAW HUB database untouched. Paystack untouched.
- Residual: relies on Supabase API rate limits for anti-scraping; to be confirmed on the real project.
