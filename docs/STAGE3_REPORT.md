# NURSEPOINT ACADEMY – Stage 3 Report (Digital Certificates, QR Verification, Hall of Fame)

Branch: `phase-3-certificates-hall-of-fame`. **Not merged, not applied to live Supabase, not deployed.**
Migrations 0019 and 0020 exist only in the repository and have only been tested on a LOCAL PostgreSQL.

## 1. Features implemented
- Per-exam certificate settings (enable/disable, optional minimum percentage; effective threshold = max of pass mark and minimum).
- Eligibility: exam enabled, results released, student completed and passed, account active.
- Admin-only issuance (single or bulk). Students cannot issue or re-claim. One VALID certificate per student/exam.
- Unique number `NPA-YYYY-XXXXXXXXXX` and a 64-hex unpredictable verification token (CSPRNG).
- Printable/downloadable certificate (A4 landscape): name, logo, title, student, exam, programme, department, exam date, issue date, result, number, QR code, authorised signatory line. No accreditation claims.
- Student view, PDF download, print. Revocation (reason, date, admin), reissue (new number and token), full audit history.
- Public `verify-certificate.html`: VALID / REVOKED / INVALID, read-only, no private data, status read live from DB.
- Public `hall-of-fame.html`: filters Department / Programme / Level / Exam, fair ties, privacy modes (full / display / anonymous, default anonymous), admin hide, publish/unpublish, preview.
- Student dashboard and admin navigation integration.

## 2. New pages
my-certificates, verify-certificate (public), hall-of-fame (public), admin-certificates, admin-certificate-records, admin-hall-of-fame.

## 3. Modified pages
Navigation and one dashboard card only (all existing pages regenerate the nav). `assets/css/styles.css` appended.

## 4. Migrations (with rollbacks in `supabase/rollback/`)
0019_certificates, 0020_hall_of_fame. Rollback order: 0020 then 0019. See APPLY_STAGE3_MIGRATIONS.md.

## 5. RLS / security
RLS on certificates, certificate_audit_logs, certificate_verification_log, hall_of_fame_profiles: admin-select only; all writes revoked, done by SECURITY DEFINER functions (`search_path=''`). Only `verify_certificate(token)` and `hall_of_fame()` are executable by anon (intentional, read-only). See STAGE3_SECURITY_REVIEW.md.

## 6. Tests actually executed (ALL LOCAL)
- Local PostgreSQL, Stage 3 suite: 158 passed, 0 failed.
- Local PostgreSQL earlier suites incl. Stage 2 (68) and CBT (115): 0 failures.
- Mock-browser (Playwright, simulated Supabase): Stage 3 83/83; regression phase 1 64, phase 3 86, phase 4 126, phase 5 79, phase 6 57, phase 7 84, Stage 1 84, Stage 2 84 — all passed.
- QR encoder vs OpenCV decoder: 5/5 (versions 1, 6, 8, 10, 11); QR in the generated PDF decoded successfully.
- **No real Supabase testing was performed for Stage 3.** Real-project checks are listed in the apply guide.

## 7. Mobile
390px width: no horizontal overflow on the 6 new pages (automated); verify page screenshot saved in tests/.

## 8. Known limitations
- No academic-session column exists, so no Session filter on the Hall of Fame.
- Issuance is admin-triggered, not automatic.
- Students cannot opt out themselves; admins hide them (default is anonymous).
- PDF is image-based (JPEG) so text is not selectable; free, no external service.
- Verification log records only real tokens (rate-limited 1/min per certificate); brute-force protection relies on 256-bit tokens and Supabase API limits.
- `verify_certificate` and `hall_of_fame` will show in Supabase's anon-SECURITY-DEFINER advisor by design.

## 9. Additional costs
None. No paid APIs, no Supabase upgrade. Paystack unchanged (Test Mode).

## 10. Managing certificates and the Hall of Fame (Admin)
**Certificates** (Admin → Certificates): choose an exam → enable certificates and optionally set a minimum percentage → Save → "Issue to all eligible" or issue for one student. Use Revoke (reason required, 5+ characters) or Reissue on any row. A flag shows if a result was corrected after issue. **Certificate Records** shows verification lookups and the audit trail.
**Hall of Fame** (Admin → Hall of Fame): per exam enable, set Top N, choose name mode, Preview, then Publish (unpublish any time). Set an approved display name or hide a student in the profiles section. Rankings are computed live from results; nothing here changes scores.
