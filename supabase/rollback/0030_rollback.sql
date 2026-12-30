-- Rollback of 0030 (event certificate signature / room display / owner-only official access). Only removes what 0030 added.
drop function if exists public.event_certificate_official(uuid);
drop function if exists public.event_room_certificates(uuid);
drop function if exists public.event_certificate_signature();
drop function if exists public.admin_set_event_signature(text, text, text);
drop function if exists public.admin_event_signature();
drop table if exists public.event_signature;
