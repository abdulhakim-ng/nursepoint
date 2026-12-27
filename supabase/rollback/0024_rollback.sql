-- Rollback of 0024 (Event Center E2). Removes only objects created by 0024. Attendance and registration data of E2 is deleted.
do $$
begin
  if to_regclass('realtime.messages') is not null then
    execute 'drop policy if exists event_rt_receive on realtime.messages';
    execute 'drop policy if exists event_rt_presence_send on realtime.messages';
  end if;
end $$;
drop trigger if exists events_close_attendance on public.events;
drop function if exists public.admin_event_check_out_participant(uuid, uuid);
drop function if exists public.admin_event_remove_participant(uuid, uuid, text);
drop function if exists public.admin_event_add_participant(uuid, text);
drop function if exists public.admin_event_participants(uuid, text, text, int);
drop function if exists public.admin_event_stats(uuid);
drop function if exists public.event_check_out(uuid);
drop function if exists public.event_heartbeat(uuid);
drop function if exists public.event_check_in(uuid);
drop function if exists public.event_unregister(uuid);
drop function if exists public.event_register(uuid);
drop function if exists public.my_event_participation(uuid);
drop function if exists public.event_rt_allowed(text);
drop function if exists private.event_for_student(uuid, boolean);
drop function if exists private.event_close_attendance();
drop function if exists private.event_participation(public.events, uuid);
drop function if exists private.event_online_count(uuid);
drop function if exists private.event_close_stale(uuid);
drop table if exists public.event_attendance;
drop table if exists public.event_registrations;
