-- Rollback of 0019_certificates.sql (run AFTER 0020_rollback.sql). Destroys all issued certificates, the verification log and the certificate audit history.
-- Printed/PDF certificates already given to students will then show INVALID when scanned.
begin;
drop function if exists public.verify_certificate(text), public.my_certificates(), public.get_my_certificate(uuid), public.admin_set_exam_certificate(uuid,boolean,int),
  public.admin_issue_certificates(uuid,uuid), public.admin_revoke_certificate(uuid,text), public.admin_reissue_certificate(uuid,text), public.admin_certificates(uuid,text,text,int,int),
  public.admin_get_certificate(uuid), public.admin_certificate_overview(), public.admin_certificate_audit(int), public.admin_verification_records(int);
drop function if exists private.issue_certificate_row(uuid,uuid,int,uuid), private.cert_audit(text,uuid,uuid,uuid,jsonb), private.new_certificate_no(), private.certificate_check(uuid,uuid);
drop table if exists public.certificate_verification_log, public.certificate_audit_logs, public.certificates cascade;
alter table public.exams drop constraint if exists ex_cert_min, drop column if exists certificate_min_percentage, drop column if exists certificate_enabled;
commit;
