-- Rollback of 0029 (Event Center E7). Feedback is deleted.
drop function if exists public.event_record(uuid);
drop function if exists public.admin_event_feedback_overview();
drop function if exists public.admin_event_feedback_summary(uuid);
drop function if exists public.my_event_feedback(uuid);
drop function if exists public.event_submit_feedback(uuid, jsonb);
drop function if exists private.event_feedback_allowed(uuid, uuid);
drop table if exists public.event_feedback;
