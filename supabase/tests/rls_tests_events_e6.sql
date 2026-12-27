-- NursePoint Academy - Event Center E6 (live text chat) DB tests (local PostgreSQL + stub; NOT Supabase).
\i events_common.sql
\i ../migrations/0023_event_center_e1.sql
\i ../migrations/0024_event_center_e2_participants.sql
\i ../migrations/0025_event_center_e3_awards.sql
\i ../migrations/0026_event_center_e4_winners.sql
\i ../migrations/0027_event_center_e5_certificates.sql
create table t.snap_e5 as select 'fn' k, p.oid::regprocedure::text n, md5(p.prosrc || coalesce(p.proacl::text,'')) h from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname in ('public','private');
\i ../migrations/0028_event_center_e6_chat.sql

select t.act_super();
select t.ok('A1 earlier functions unchanged', (select count(*) = 0 from t.snap_e5 b where not exists (select 1 from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname in ('public','private') and p.oid::regprocedure::text = b.n and md5(p.prosrc || coalesce(p.proacl::text,'')) = b.h)));
select t.ok('A2 RLS on, no client write grants on chat tables', (select bool_and(relrowsecurity) from pg_class where relname in ('event_messages','event_chat_mutes','event_transcripts') and relnamespace = 'public'::regnamespace) and (select count(*) = 0 from information_schema.role_table_grants where table_name in ('event_messages','event_chat_mutes','event_transcripts') and grantee in ('anon','authenticated','PUBLIC') and privilege_type <> 'SELECT'));
select t.ok('A3 anon cannot execute any chat function', (select count(*) = 0 from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname like 'event\_chat%' or p.proname in ('event_send_message','event_announcements','event_transcript','admin_event_set_chat','admin_event_post_message','admin_event_chat','admin_event_delete_message','admin_event_mute_student','admin_event_unmute_student','admin_event_set_transcript','admin_event_purge_chat')) and has_function_privilege('anon', p.oid, 'execute')));
select t.ok('A4 text only: no audio/video/voice/recording column in chat tables', (select count(*) = 0 from information_schema.columns where table_name in ('event_messages','event_chat_mutes','event_transcripts') and column_name ~* 'audio|video|voice|record|media|stream|file'));

select t.act_as(t.adm());
insert into t.refs values ('ev', t.ev('Chat Night', '{"participant_cap":10}')::text);
select t.act_as(t.a()); select public.event_register(t.ref('ev')::uuid);
select t.expect_error('B1 no chat before the event is live', format($$select public.event_send_message(%L, 'hello')$$, t.ref('ev')), '55000');
select t.act_as(t.adm()); select public.admin_start_event(t.ref('ev')::uuid);
select t.act_as(t.a()); select public.event_check_in(t.ref('ev')::uuid);
select t.expect_error('B2 chat is OFF by default', format($$select public.event_send_message(%L, 'hello')$$, t.ref('ev')), '55000');
select t.act_as(t.adm()); select public.admin_event_set_chat(t.ref('ev')::uuid, true);
select t.act_as(t.a());
select t.ok('B3 a checked-in registered student sends a message', public.event_send_message(t.ref('ev')::uuid, '  Hello everyone  ') ->> 'body' = 'Hello everyone');
select t.expect_error('B4 rate limit: a second message within 2 seconds is refused', format($$select public.event_send_message(%L, 'again')$$, t.ref('ev')), '54000');
select pg_sleep(2.1);
select t.ok('B5 allowed again after 2 seconds', public.event_send_message(t.ref('ev')::uuid, 'second') ->> 'body' = 'second');
select pg_sleep(2.1);
select t.expect_error('B6 empty message refused', format($$select public.event_send_message(%L, '   ')$$, t.ref('ev')), '22023');
select t.expect_error('B7 message over 500 characters refused', format($$select public.event_send_message(%L, %L)$$, t.ref('ev'), repeat('x', 501)), '22023');
select t.expect_error('B8 control characters refused', format($$select public.event_send_message(%L, %L)$$, t.ref('ev'), 'bad' || chr(1) || 'text'), '22023');
select t.ok('B9 exactly 500 characters accepted', length(public.event_send_message(t.ref('ev')::uuid, repeat('y', 500)) ->> 'body') = 500);
select t.act_as(t.b());
select t.expect_error('B10 a student who has not checked in cannot send', format($$select public.event_send_message(%L, 'hi')$$, t.ref('ev')), '42501');
select public.event_check_in(t.ref('ev')::uuid);
select t.ok('B11 after check-in B can send', public.event_send_message(t.ref('ev')::uuid, 'Hi from B') ->> 'author_name' = 'Student B.');
select t.act_as(t.c());
select public.event_register(t.ref('ev')::uuid);
select t.expect_error('B12 registered but not checked in cannot send', format($$select public.event_send_message(%L, 'hi')$$, t.ref('ev')), '42501');
select t.act_as(t.f());
select t.expect_error('B13 deactivated student refused', format($$select public.event_send_message(%L, 'hi')$$, t.ref('ev')), '42501');
select t.act_anon();
select t.expect_error('B14 anon refused', format($$select public.event_send_message(%L, 'hi')$$, t.ref('ev')), '42501');
select t.act_as(t.a());
select t.expect_error('B15 direct insert refused', format($$insert into public.event_messages (event_id, author_id, author_role, author_name, body) values (%L, %L, 'student', 'x', 'forged')$$, t.ref('ev'), t.a()), '42501');
select t.expect_error('B16 forging an announcement is refused (admin function)', format($$select public.admin_event_post_message(%L, 'fake', 'announcement')$$, t.ref('ev')), '42501');
select t.ok('B17 messages show no e-mail/phone/id of the author', (select count(*) = 0 from jsonb_array_elements(public.event_chat_history(t.ref('ev')::uuid) -> 'messages') x where x::text ~* '@test|author_id|0801'));
-- broadcast
select t.act_super();
select t.ok('B18 each accepted message was broadcast on the private channel of the event', (select count(*) = 4 from realtime.messages where topic = 'event:' || t.ref('ev') and extension = 'broadcast' and payload ->> '_event' = 'message'));
select t.act_as(t.b()); select t.topic('event:' || t.ref('ev'));
select t.ok('B19 a checked-in participant is allowed to receive the broadcasts', (select count(*) >= 4 from realtime.messages where topic = 'event:' || t.ref('ev')));
select t.act_as(t.c()); select t.topic('event:' || t.ref('ev'));
select t.ok('B20 a student who is not checked in receives nothing', (select count(*) = 0 from realtime.messages));
-- history / reconnect / polling
select t.act_as(t.b());
select t.ok('C1 history returns the latest messages in order', (select jsonb_array_length(public.event_chat_history(t.ref('ev')::uuid) -> 'messages') = 4));
select t.ok('C2 reconnect: only messages after the last seen id', (select jsonb_array_length(public.event_chat_history(t.ref('ev')::uuid, (select max((x ->> 'id')::bigint) - 1 from jsonb_array_elements(public.event_chat_history(t.ref('ev')::uuid) -> 'messages') x)) -> 'messages') = 1));
select t.ok('C3 nothing new -> empty list', jsonb_array_length(public.event_chat_history(t.ref('ev')::uuid, 999999) -> 'messages') = 0);
select t.ok('C4 limit respected', jsonb_array_length(public.event_chat_history(t.ref('ev')::uuid, 0, 2) -> 'messages') = 2);
select t.act_as(t.c());
select t.ok('C5 registered student can read history without being checked in', jsonb_array_length(public.event_chat_history(t.ref('ev')::uuid) -> 'messages') = 4);
select t.act_as(t.h());
select t.expect_error('C6 a student who never registered cannot read', format($$select public.event_chat_history(%L)$$, t.ref('ev')), '42501');
-- admin and moderation
select t.act_as(t.adm());
select t.ok('D1 host posts an announcement', public.admin_event_post_message(t.ref('ev')::uuid, 'Awards begin in 5 minutes', 'announcement') ->> 'kind' = 'announcement');
select t.act_as(t.adm2());
select t.expect_error('D2 another administrator cannot post an announcement', format($$select public.admin_event_post_message(%L, 'x', 'announcement')$$, t.ref('ev')), '42501');
select t.ok('D3 another administrator can moderate in chat', public.admin_event_post_message(t.ref('ev')::uuid, 'Please stay on topic', 'message') ->> 'author_role' = 'admin');
select t.act_as(t.b());
select t.ok('D4 students see the announcement', (select count(*) = 1 from jsonb_array_elements(public.event_announcements(t.ref('ev')::uuid)) x where x ->> 'body' like 'Awards begin%'));
select t.act_as(t.adm());
select t.ok('D5 admin chat view shows author ids and counts', (public.admin_event_chat(t.ref('ev')::uuid) ->> 'count')::int = 6);
select t.act_as(t.a());
select t.expect_error('D6 student cannot use the admin chat view', format($$select public.admin_event_chat(%L)$$, t.ref('ev')), '42501');
select t.expect_error('D7 student cannot delete messages', format($$select public.admin_event_delete_message(1)$$), '42501');
select t.expect_error('D8 student cannot mute', format($$select public.admin_event_mute_student(%L, %L)$$, t.ref('ev'), t.b()), '42501');
select t.act_as(t.adm());
select public.admin_event_delete_message((select id from public.event_messages where body = 'second'), 'Off topic');
select t.act_as(t.c());
select t.ok('D9 a deleted message disappears from history and is reported as deleted', (select count(*) = 0 from jsonb_array_elements(public.event_chat_history(t.ref('ev')::uuid) -> 'messages') x where x ->> 'body' = 'second') and jsonb_array_length(public.event_chat_history(t.ref('ev')::uuid) -> 'deleted_ids') = 1);
select t.act_as(t.adm());
select t.ok('D10 admins still see the deleted message, marked deleted', (select count(*) = 1 from jsonb_array_elements(public.admin_event_chat(t.ref('ev')::uuid) -> 'messages') x where (x ->> 'deleted')::boolean and x ->> 'body' = 'second'));
select t.act_super();
select t.ok('D11 the deletion was broadcast and audited', exists (select 1 from realtime.messages where payload ->> '_event' = 'message_deleted') and exists (select 1 from public.event_audit_log where action = 'message_deleted'));
select t.act_as(t.adm());
select public.admin_event_mute_student(t.ref('ev')::uuid, t.a()::uuid, 10, 'Spam');
select t.act_as(t.a());
select t.expect_error('D12 a muted student cannot send', format($$select public.event_send_message(%L, 'let me talk')$$, t.ref('ev')), '42501');
select t.ok('D13 muted student can still read and sees the muted flag', (public.event_chat_history(t.ref('ev')::uuid) ->> 'muted')::boolean);
select t.act_as(t.adm()); select public.admin_event_unmute_student(t.ref('ev')::uuid, t.a());
select t.act_as(t.a()); select pg_sleep(2.1);
select t.ok('D14 after unmute the student can send again', public.event_send_message(t.ref('ev')::uuid, 'thanks') ->> 'body' = 'thanks');
select t.act_as(t.adm()); select public.admin_event_mute_student(t.ref('ev')::uuid, t.b(), 1, 'x');
select t.act_super(); update public.event_chat_mutes set until_at = now() - interval '1 minute' where student_id = t.b();
select t.act_as(t.b()); select t.ok('D15 a timed mute expires by itself', public.event_send_message(t.ref('ev')::uuid, 'back') ->> 'body' = 'back');
select t.act_as(t.adm());
select public.admin_event_set_chat(t.ref('ev')::uuid, false);
select t.act_as(t.c()); select public.event_check_in(t.ref('ev')::uuid);
select t.expect_error('D16 switching chat off stops sending at once', format($$select public.event_send_message(%L, 'late')$$, t.ref('ev')), '55000');
select t.ok('D17 history reports the chat as disabled', (public.event_chat_history(t.ref('ev')::uuid) ->> 'chat_enabled')::boolean = false);
select t.act_as(t.a()); select t.ok('D18 announcements remain visible while chat is off', jsonb_array_length(public.event_announcements(t.ref('ev')::uuid)) = 1);
-- removed participant
select t.act_as(t.adm()); select public.admin_event_remove_participant(t.ref('ev')::uuid, t.c(), 'x'); select public.admin_event_set_chat(t.ref('ev')::uuid, true);
select t.act_as(t.c());
select t.expect_error('D19 a removed participant cannot read the chat', format($$select public.event_chat_history(%L)$$, t.ref('ev')), '42501');
-- transcripts
select t.act_as(t.adm());
select t.expect_error('E1 transcript can only be handled for an ended event', format($$select public.admin_event_set_transcript(%L, true)$$, t.ref('ev')), '55000');
select public.admin_end_event(t.ref('ev')::uuid);
select t.act_as(t.b());
select t.expect_error('E2 unpublished transcript is hidden from students', format($$select public.event_transcript(%L)$$, t.ref('ev')), 'P0002');
select t.expect_error('E3 live chat functions stop after the event ends', format($$select public.event_chat_history(%L)$$, t.ref('ev')), '55000');
select t.act_as(t.adm());
select public.admin_set_event_history(t.ref('ev')::uuid, true, 'Good night');
select t.act_as(t.b());
select t.expect_error('E4 history published but transcript not approved: still hidden', format($$select public.event_transcript(%L)$$, t.ref('ev')), 'P0002');
select t.act_as(t.adm()); select public.admin_event_set_transcript(t.ref('ev')::uuid, true);
select t.act_as(t.b());
select t.ok('E5 approved transcript: messages in order, deleted ones never included, no ids', (select count(*) = 7 from jsonb_array_elements(public.event_transcript(t.ref('ev')::uuid) -> 'messages')) and (select count(*) = 0 from jsonb_array_elements(public.event_transcript(t.ref('ev')::uuid) -> 'messages') x where x ->> 'body' = 'second' or x::text ~ 'author_id|deleted'));
select t.act_as(t.adm()); select public.admin_event_delete_message((select id from public.event_messages where body = 'thanks'), 'later removal');
select t.act_as(t.b()); select t.ok('E6 a message deleted after publication leaves the published transcript', (select count(*) = 6 from jsonb_array_elements(public.event_transcript(t.ref('ev')::uuid) -> 'messages')));
select t.act_as(t.c()); select t.expect_error('E7 removed participant cannot read the transcript', format($$select public.event_transcript(%L)$$, t.ref('ev')), 'P0002');
select t.act_as(t.h()); select t.ok('E8 an eligible student who did not take part may read the approved transcript', jsonb_array_length(public.event_transcript(t.ref('ev')::uuid) -> 'messages') = 6);
select t.act_as(t.adm()); select public.admin_event_set_transcript(t.ref('ev')::uuid, false);
select t.act_as(t.b()); select t.expect_error('E9 hiding the transcript hides it again', format($$select public.event_transcript(%L)$$, t.ref('ev')), 'P0002');
-- retention
select t.act_super();
update public.event_messages set created_at = now() - interval '100 days' where body = 'Hello everyone';
select t.act_as(t.a()); select t.expect_error('F1 students cannot run the purge', $$select public.admin_event_purge_chat()$$, '42501');
select t.act_as(t.adm());
select t.ok('F2 purge removes only messages older than the retention period (90 days)', public.admin_event_purge_chat() = 1 and (select count(*) = 8 from public.event_messages));
select t.act_super();
update public.events set chat_retention_days = 30 where id = t.ref('ev')::uuid;
update public.event_messages set created_at = now() - interval '40 days' where body = 'Hi from B';
select t.ok('F3 retention is configurable per event', private.event_purge_chat() = 1);
select t.ok('F4 purge audited', exists (select 1 from public.event_audit_log where action = 'chat_purged'));
create table t.cnt_mid as select count(*) n from public.events;
\i ../rollback/0028_rollback.sql
select t.ok('G1 rollback removes E6 objects only', to_regclass('public.event_messages') is null and to_regclass('public.event_chat_mutes') is null and to_regclass('public.event_transcripts') is null and (select n from t.cnt_mid) = (select count(*) from public.events)
  and (select count(*) = 0 from t.snap_e5 b where not exists (select 1 from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname in ('public','private') and p.oid::regprocedure::text = b.n and md5(p.prosrc || coalesce(p.proacl::text,'')) = b.h)));
select t.act_super();
select name, detail from t.results where not passed;
select count(*) filter (where passed) as passed, count(*) filter (where not passed) as failed from t.results;
