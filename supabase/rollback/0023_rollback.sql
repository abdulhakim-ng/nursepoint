-- Rollback of 0023 (Event Center E1). Removes ONLY the objects 0023 created. Existing platform data is not touched.
-- WARNING: this deletes all events and the event audit log. Export them first if any real event has been created.
drop function if exists public.event_history();
drop function if exists public.my_event(uuid);
drop function if exists public.my_events();
drop function if exists public.admin_event_audit(uuid, int);
drop function if exists public.admin_event_hosts();
drop function if exists public.admin_event_overview();
drop function if exists public.admin_events(text);
drop function if exists public.admin_set_event_history(uuid, boolean, text);
drop function if exists public.admin_cancel_event(uuid, text);
drop function if exists public.admin_end_event(uuid);
drop function if exists public.admin_start_event(uuid);
drop function if exists public.admin_set_event_host(uuid, uuid);
drop function if exists public.admin_save_event(jsonb);
drop function if exists private.event_json(public.events, boolean);
drop function if exists private.event_eligible(public.events, uuid);
drop function if exists private.event_audit(text, uuid, jsonb);
drop table if exists public.event_audit_log;
drop table if exists public.events;
