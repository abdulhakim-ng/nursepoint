-- Rollback of 0025 (Event Center E3). Removes award data. NOTE: book_access rows that awards created are NOT removed (revoke awards first if access must be withdrawn).
drop function if exists public.my_event_awards();
drop function if exists public.event_awards_view(uuid);
drop function if exists public.admin_event_award_books(text);
drop function if exists public.admin_event_revoke_award(uuid, text);
drop function if exists public.admin_event_publish_awards(uuid, uuid[]);
drop function if exists public.admin_delete_event_award(uuid);
drop function if exists public.admin_save_event_award(jsonb);
drop function if exists public.admin_event_awards(uuid);
drop function if exists private.event_publish_award(uuid);
drop function if exists private.event_award_json(public.event_awards, boolean, uuid);
drop function if exists private.event_award_name(public.event_awards);
drop function if exists private.event_can_publish(public.events);
drop table if exists public.event_awards;
