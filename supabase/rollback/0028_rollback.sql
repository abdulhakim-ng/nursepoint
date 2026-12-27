-- Rollback of 0028 (Event Center E6). All chat messages, mutes and transcript approvals are deleted.
do $$
begin
  if to_regnamespace('cron') is not null and to_regprocedure('cron.unschedule(text)') is not null then
    begin perform cron.unschedule('event-chat-retention'); exception when others then null; end;
  end if;
end $$;
drop function if exists public.admin_event_purge_chat();
drop function if exists private.event_purge_chat();
drop function if exists public.admin_event_set_transcript(uuid, boolean);
drop function if exists public.admin_event_unmute_student(uuid, uuid);
drop function if exists public.admin_event_mute_student(uuid, uuid, int, text);
drop function if exists public.admin_event_delete_message(bigint, text);
drop function if exists public.admin_event_chat(uuid, bigint, int);
drop function if exists public.admin_event_post_message(uuid, text, text);
drop function if exists public.admin_event_set_chat(uuid, boolean);
drop function if exists public.event_transcript(uuid);
drop function if exists public.event_announcements(uuid);
drop function if exists public.event_chat_history(uuid, bigint, int);
drop function if exists public.event_send_message(uuid, text);
drop function if exists private.event_chat_reader(uuid, boolean);
drop function if exists private.event_broadcast(uuid, text, jsonb);
drop function if exists private.event_message_json(public.event_messages, boolean);
drop function if exists private.event_person_name(uuid);
drop table if exists public.event_transcripts;
drop table if exists public.event_chat_mutes;
drop table if exists public.event_messages;
