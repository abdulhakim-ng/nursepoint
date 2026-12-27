-- Rollback of 0027 (Event Center E5). Event certificates are deleted. 'certificate' awards stay in event_awards (they are only a display record).
drop function if exists public.verify_event_certificate(text);
drop function if exists public.my_event_certificates();
drop function if exists public.admin_event_revoke_certificate(uuid, text);
drop function if exists public.admin_event_approve_certificates(uuid, uuid[]);
drop function if exists public.admin_event_delete_certificate_draft(uuid);
drop function if exists public.admin_event_correct_certificate_name(uuid, text);
drop function if exists public.admin_event_prepare_certificates(uuid, text, uuid, uuid, text, int);
drop function if exists public.admin_event_certificates(uuid);
drop function if exists private.event_ordinal(int);
drop function if exists private.event_make_certificate(uuid, uuid, uuid, text, int, uuid);
drop function if exists private.event_certificate_json(public.event_certificates, boolean);
drop function if exists private.new_event_certificate_no();
drop table if exists public.event_certificates;
