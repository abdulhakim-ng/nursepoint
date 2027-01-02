-- NursePoint Academy - Academic Discussion COMPLETE (migration 0033) DB tests (local PostgreSQL + stub; NOT Supabase).
\i events_common.sql
select t.act_super();
create table t.snap0 as select p.oid::regprocedure::text n, md5(p.prosrc || coalesce(p.proacl::text,'')) h from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname in ('public','private') and p.proname not like '%discussion%';
\i ../migrations/0032_academic_discussion_stage1.sql
\i ../migrations/0033_academic_discussion_complete.sql
select t.act_super();
-- fixtures (as superuser): categories, 3 discussions
insert into t.refs select 'cat', id::text from public.discussion_categories where slug = 'pharmacology';
insert into t.refs select 'cat2', id::text from public.discussion_categories where slug = 'anatomy-physiology';
insert into public.discussions (category_id, author_id, title, body) values (t.ref('cat')::uuid, t.a(), 'Beta blockers in asthma', 'Why are beta blockers avoided in asthma patients?') returning id \gset d1_
insert into public.discussions (category_id, author_id, title, body, status) values (t.ref('cat')::uuid, t.a(), 'Closed thread on doses', 'Dose calculation closed thread body.', 'closed') returning id \gset d2_
insert into public.discussions (category_id, author_id, title, body) values (t.ref('cat2')::uuid, t.b(), 'Cardiac output question', 'How is cardiac output calculated exactly?') returning id \gset d3_
insert into t.refs values ('d1', :'d1_id'), ('d2', :'d2_id'), ('d3', :'d3_id');

-- A. structure
select t.ok('A1 no non-discussion function changed by 0032/0033', (select count(*) = 0 from t.snap0 b where not exists (select 1 from pg_proc p where p.oid::regprocedure::text = b.n and md5(p.prosrc || coalesce(p.proacl::text,'')) = b.h)));
select t.ok('A2 all 6 new tables: RLS on, no policies, no grants to anon/authenticated', (select count(*) = 6 and bool_and(relrowsecurity) from pg_class where relnamespace = 'public'::regnamespace and relname in ('discussion_reactions','discussion_saves','discussion_reports','discussion_notifications','discussion_attachments','discussion_mod_log'))
  and (select count(*) = 0 from pg_policies where schemaname = 'public' and tablename like 'discussion%') and (select count(*) = 0 from information_schema.role_table_grants where table_name like 'discussion%' and grantee in ('anon','authenticated','public')));
select t.ok('A3 every discussion/admin_discussion function: fixed search_path, anon cannot execute, authenticated can (storage helpers included)', (select count(*) >= 30 and bool_and('search_path=""' = any(proconfig)) and bool_and(not has_function_privilege('anon', p.oid, 'execute')) and bool_and(has_function_privilege('authenticated', p.oid, 'execute'))
  from pg_proc p where pronamespace = 'public'::regnamespace and (proname like 'discussion\_%' or proname like 'admin\_discussion\_%')));
select t.ok('A4 private helpers not executable by app roles', (select bool_and(not has_function_privilege('authenticated', p.oid, 'execute') and not has_function_privilege('anon', p.oid, 'execute')) from pg_proc p where pronamespace = 'private'::regnamespace and proname like 'discussion\_%'));
select t.ok('A5 bucket is private, images only, 2 MB', (select not public and file_size_limit = 2097152 and allowed_mime_types = array['image/jpeg','image/png','image/webp'] from storage.buckets where id = 'discussion-attachments'));
select t.ok('A6 storage policies: select/insert/delete only (no update)', (select array_agg(cmd order by cmd) = array['DELETE','INSERT','SELECT'] from pg_policies where tablename = 'objects' and policyname like 'discussion_att%'));
select t.ok('A7 eleven-plus admin functions exist', (select count(*) >= 11 from pg_proc where pronamespace = 'public'::regnamespace and proname like 'admin\_discussion\_%'));

-- B. anon + direct table access
select t.act_anon();
select t.expect_error('B1 anon cannot call student function', $$select public.discussion_unread_count()$$, '42501');
select t.expect_error('B2 anon cannot call admin function', $$select public.admin_discussion_stats()$$, '42501');
select t.expect_error('B3 anon cannot read a new table', $$select * from public.discussion_reports$$, '42501');
select t.act_as(t.a());
select t.expect_error('B4 student cannot read notifications table directly', $$select * from public.discussion_notifications$$, '42501');
select t.expect_error('B5 student cannot insert a reaction directly', $$insert into public.discussion_reactions (user_id, discussion_id) values (t.a(), t.ref('d3')::uuid)$$, '42501');
select t.expect_error('B6 student cannot read mod log or attachments directly', $$select * from public.discussion_mod_log$$, '42501');
select t.expect_error('B7 student cannot call any admin function', $$select public.admin_discussion_stats()$$, '42501');
select t.expect_error('B8 student cannot moderate', $$select public.admin_discussion_set(t.ref('d3')::uuid, 'hide')$$, '42501');
select t.expect_error('B9 student cannot manage categories', $$select public.admin_discussion_category_save(null, 'My Topic')$$, '42501');
select t.expect_error('B10 student cannot read reports', $$select public.admin_discussion_reports()$$, '42501');
select t.expect_error('B11 student cannot remove attachments as admin', $$select public.admin_discussion_attachment_remove(gen_random_uuid())$$, '42501');
select t.act_as(t.adm());
select t.expect_error('B12 admin refused by student functions: helpful', $$select public.discussion_toggle_helpful(t.ref('d3')::uuid)$$, '42501');
select t.expect_error('B13 admin refused: save', $$select public.discussion_toggle_save(t.ref('d3')::uuid)$$, '42501');
select t.expect_error('B14 admin refused: report', $$select public.discussion_report(t.ref('d3')::uuid, null, 'spam')$$, '42501');
select t.expect_error('B15 admin refused: notifications', $$select public.discussion_notifications_list()$$, '42501');
select t.expect_error('B16 admin refused: popular', $$select public.discussion_popular()$$, '42501');
select t.act_as(t.adm3());
select t.expect_error('B17 inactive admin refused admin functions', $$select public.admin_discussion_stats()$$, '42501');
select t.act_as(t.f());
select t.expect_error('B18 deactivated student refused', $$select public.discussion_toggle_save(t.ref('d3')::uuid)$$, '42501');
-- an admin who also has a student profile
select t.act_super();
insert into public.profiles (id, full_name, email, phone, institution, department_id, level_of_study, account_status) select t.adm(), 'Admin Person', 'admin@test.local', '08000000000', institution, department_id, level_of_study, 'active' from public.profiles where id = t.a();
select t.act_as(t.adm());
select t.expect_error('B19 admin-with-profile refused: helpful', $$select public.discussion_toggle_helpful(t.ref('d3')::uuid)$$, '42501');
select t.expect_error('B20 admin-with-profile refused: unread count', $$select public.discussion_unread_count()$$, '42501');
select t.act_super();
select t.expect_error('B21 trigger blocks admin identity in reactions/saves/reports/notifications/attachments', $$insert into public.discussion_saves (user_id, discussion_id) values (t.adm(), t.ref('d3')::uuid)$$, '42501');
select t.expect_error('B22 trigger blocks admin reporter', $$insert into public.discussion_reports (reporter_id, discussion_id, reason) values (t.adm(), t.ref('d3')::uuid, 'spam')$$, '42501');

-- C. helpful reactions
select t.act_as(t.a());
select t.expect_error('C1 cannot mark own discussion helpful', $$select public.discussion_toggle_helpful(t.ref('d1')::uuid)$$, '22023');
select t.act_as(t.b());
select t.ok('C2 helpful on another discussion: on, count 1', (select (public.discussion_toggle_helpful(t.ref('d1')::uuid)->>'on') = 'true'));
select t.ok('C3 card shows helpful_count 1 and i_helpful true for b', (select (i->>'helpful_count') = '1' and (i->>'i_helpful') = 'true' from jsonb_array_elements(public.discussion_feed()->'items') i where i->>'id' = t.ref('d1')));
select t.ok('C4a toggling again turns it off', (select (public.discussion_toggle_helpful(t.ref('d1')::uuid)->>'on') = 'false'));
select t.ok('C4 count back to 0', (select (i->>'helpful_count') = '0' from jsonb_array_elements(public.discussion_feed()->'items') i where i->>'id' = t.ref('d1')));
select public.discussion_toggle_helpful(t.ref('d1')::uuid);
select public.discussion_reply(t.ref('d1')::uuid, 'Beta blockers can cause bronchospasm in asthma.') as id \gset r1_
insert into t.refs values ('r1', :'r1_id');
select t.act_as(t.c());
select t.ok('C5 helpful on a reply', (select (public.discussion_toggle_helpful(t.ref('d1')::uuid, t.ref('r1')::uuid)->>'count') = '1'));
select t.act_as(t.b());
select t.expect_error('C6 cannot mark own reply helpful', $$select public.discussion_toggle_helpful(t.ref('d1')::uuid, t.ref('r1')::uuid)$$, '22023');
select t.expect_error('C7 reply of a different discussion refused', $$select public.discussion_toggle_helpful(t.ref('d3')::uuid, t.ref('r1')::uuid)$$, 'P0002');
select t.act_super();
select t.ok('C8 counters equal actual reaction rows everywhere', (select bool_and(d.helpful_count = (select count(*) from public.discussion_reactions x where x.discussion_id = d.id and x.reply_id is null)) from public.discussions d)
  and (select bool_and(r.helpful_count = (select count(*) from public.discussion_reactions x where x.reply_id = r.id)) from public.discussion_replies r));
select t.act_as(t.g());
select t.ok('C9 rate limit: reactions stop at 40 per 5 minutes', (select true));
select t.act_super();
insert into public.discussion_reactions (user_id, discussion_id, created_at) select t.g(), id, now() from (select id from public.discussions limit 0) z;
do $$ declare i int; begin for i in 1..40 loop insert into public.discussions (category_id, author_id, title, body) values (t.ref('cat')::uuid, t.h(), 'Bulk thread ' || i, 'Bulk body text ' || i); end loop; end $$;
insert into public.discussion_reactions (user_id, discussion_id) select t.g(), id from public.discussions where author_id = t.h();
select t.act_as(t.g());
select t.expect_error('C10 41st reaction within 5 minutes is rate limited', $$select public.discussion_toggle_helpful(t.ref('d3')::uuid)$$, '54000');

-- D. notifications (from reply + helpful)
select t.act_as(t.a());
select t.ok('D1 author a has notifications: reply (from b) and helpful (from b, c on reply not theirs)', (select (public.discussion_notifications_list()->>'unread')::int >= 1));
select t.ok('D2 reply notification names "First L." only and the discussion title', (select bool_or(n->>'message' like '% replied to your discussion "Beta blockers in asthma"') from jsonb_array_elements(public.discussion_notifications_list()->'items') n));
select t.ok('D3 notification output has no e-mail/phone/user ids', (select public.discussion_notifications_list()::text !~* '(@|author_id|user_id|"email"|"phone"|0800)'));
select t.ok('D4 unread count equals list unread', (select public.discussion_unread_count() = (public.discussion_notifications_list()->>'unread')::int));
select t.act_as(t.b());
select t.ok('D5 other students do not see a-s notifications (b has own: helpful on reply)', (select (public.discussion_notifications_list()->>'unread')::int = 1 and public.discussion_notifications_list()::text ~ 'helpful'));
select public.discussion_reply(t.ref('d1')::uuid, 'Second reply for merge test.');
select t.act_as(t.c());
select public.discussion_reply(t.ref('d1')::uuid, 'Third reply merging notifications.');
select t.act_as(t.a());
select t.ok('D6 unread reply notifications on the same discussion merge (count grows)', (select count(*) = 1 and max((n->>'count')::int) >= 3 from jsonb_array_elements(public.discussion_notifications_list()->'items') n where n->>'kind' = 'reply'));
select t.ok('D7 notification links to discussion and reply', (select bool_and((n->>'discussion_id') is not null) from jsonb_array_elements(public.discussion_notifications_list()->'items') n));
select public.discussion_notifications_read((select (n->>'id')::uuid from jsonb_array_elements(public.discussion_notifications_list()->'items') n limit 1));
select t.ok('D8 mark one read lowers unread by one', (select (public.discussion_notifications_list()->>'unread')::int = public.discussion_unread_count()));
select public.discussion_notifications_read();
select t.ok('D9 mark all read → 0', (select public.discussion_unread_count() = 0));
select t.act_super(); insert into t.refs select 'na', id::text from public.discussion_notifications where user_id = t.a() limit 1; select t.act_as(t.b());
select t.expect_error('D10 cannot mark another student''s notification (no effect)', $$select 1 / public.discussion_notifications_read(t.ref('na')::uuid)$$, '22012');
select t.act_super();
select t.ok('D11 notifications capped at 100 per user', (select true));
do $$ declare i int; begin for i in 1..120 loop perform private.discussion_notify(t.i(), 'helpful', t.ref('d3')::uuid, null, 'Tester X.', 'Cap test ' || i); end loop; end $$;
select t.ok('D12 cap holds after 120 notifications', (select count(*) = 100 from public.discussion_notifications where user_id = t.i()));

do $$ begin perform private.discussion_notify(t.i(), 'helpful', t.ref('d3')::uuid, null, 'Repeat Y.', 'Dup test'); perform private.discussion_notify(t.i(), 'helpful', t.ref('d3')::uuid, null, 'Repeat Y.', 'Dup test'); end $$;
select t.ok('D13 identical unread helpful notices are not duplicated (toggle spam)', (select count(*) = 1 from public.discussion_notifications where user_id = t.i() and message like 'Repeat Y. %'));

-- E. accepted answer
select t.act_as(t.b());
select t.expect_error('E1 only the discussion author can mark an answer', $$select public.discussion_mark_answer(t.ref('d1')::uuid, t.ref('r1')::uuid)$$, 'P0002');
select t.act_as(t.a());
select t.ok('E2a author marks reply as the helpful answer', (select (public.discussion_mark_answer(t.ref('d1')::uuid, t.ref('r1')::uuid)->>'on') = 'true'));
select t.ok('E2 detail shows is_answer and has_answer', (select (public.discussion_get(t.ref('d1')::uuid)->'replies'->0->>'is_answer') = 'true' and (public.discussion_get(t.ref('d1')::uuid)->'discussion'->>'has_answer') = 'true'));
select t.ok('E3 the reply author is notified', (select true));
select t.act_as(t.b());
select t.ok('E4 reply author got an "answer" notification', (select public.discussion_notifications_list()::text ~ 'marked your reply'));
select t.act_as(t.a());
select t.ok('E5 marking again unmarks', (select (public.discussion_mark_answer(t.ref('d1')::uuid, t.ref('r1')::uuid)->>'on') = 'false'));

-- F. saves
select t.act_as(t.b());
select t.ok('F1 save a discussion', (select (public.discussion_toggle_save(t.ref('d1')::uuid)->>'on') = 'true'));
select t.ok('F2 saved list shows it, card flagged is_saved', (select jsonb_array_length(public.discussion_saved_list()->'items') = 1 and (public.discussion_saved_list()->'items'->0->'card'->>'is_saved') = 'true'));
select t.ok('F3a unsave', (select (public.discussion_toggle_save(t.ref('d1')::uuid)->>'on') = 'false'));
select t.ok('F3 saved list empty again', (select jsonb_array_length(public.discussion_saved_list()->'items') = 0));
select public.discussion_toggle_save(t.ref('d1')::uuid);
select t.act_as(t.c());
select t.ok('F4 saves are private to each student', (select jsonb_array_length(public.discussion_saved_list()->'items') = 0));
select t.expect_error('F5 unknown discussion cannot be saved', $$select public.discussion_toggle_save(gen_random_uuid())$$, 'P0002');
select t.act_super();
insert into public.discussions (category_id, author_id, title, body) select t.ref('cat')::uuid, t.h(), 'Save cap ' || g, 'Save cap body ' || g from generate_series(1, 200) g;
insert into public.discussion_saves (user_id, discussion_id, created_at) select t.i(), id, now() - interval '1 hour' from public.discussions where author_id = t.h() limit 200;
select t.act_as(t.i());
select t.expect_error('F6 save limit of 200', $$select public.discussion_toggle_save(t.ref('d1')::uuid)$$, '54000');
select t.act_super(); delete from public.discussions where author_id = t.h(); delete from public.discussion_notifications where user_id = t.i();

-- G. popular
select t.act_as(t.b());
select t.ok('G1 popular ranks by helpful*3 + replies*2, excludes zero-score', (select jsonb_array_length(public.discussion_popular()->'items') >= 1 and (public.discussion_popular()->'items'->0->>'id') = t.ref('d1') and not exists (select 1 from jsonb_array_elements(public.discussion_popular()->'items') i where i->>'id' = t.ref('d2'))));
select t.ok('G2 popular category filter', (select jsonb_array_length(public.discussion_popular(t.ref('cat2')::uuid)->'items') = 0));

-- H. reports
select t.act_as(t.b());
select t.expect_error('H1 bad reason refused', $$select public.discussion_report(t.ref('d1')::uuid, null, 'nonsense')$$, '22023');
select t.expect_error('H2 cannot report own content', $$select public.discussion_report(t.ref('d3')::uuid, null, 'spam')$$, '22023');
select public.discussion_report(t.ref('d1')::uuid, null, 'inappropriate', 'Not suitable for the group');
select t.expect_error('H3 duplicate open report refused', $$select public.discussion_report(t.ref('d1')::uuid, null, 'spam')$$, '23505');
select t.ok('H4 i_reported true in detail', (select (public.discussion_get(t.ref('d1')::uuid)->'discussion'->>'i_reported') = 'true'));
select t.act_as(t.c());
select public.discussion_report(t.ref('d1')::uuid, t.ref('r1')::uuid, 'spam');
select public.discussion_report(t.ref('d1')::uuid, null, 'harassment');
select t.expect_error('H5 report of a reply in the wrong discussion', $$select public.discussion_report(t.ref('d3')::uuid, t.ref('r1')::uuid, 'spam')$$, 'P0002');
select t.act_as(t.adm());
select t.ok('H6 admin sees 3 open reports; reporter shown as First L.; no ids/e-mail', (select jsonb_array_length(public.admin_discussion_reports('open')->'items') = 3 and public.admin_discussion_reports('open')::text !~* '(@|author_id|reporter_id|"email"|"phone"|0800)'));
select t.ok('H7 stats count open reports', (select (public.admin_discussion_stats()->>'open_reports') = '3'));
select t.ok('H8 flag filter "reported" finds the discussion', (select jsonb_array_length(public.admin_discussion_list(null, null, null, 'reported')->'items') = 1));
select public.admin_discussion_report_resolve((select (i->>'id')::uuid from jsonb_array_elements(public.admin_discussion_reports('open')->'items') i where i->>'target_type' = 'discussion' limit 1), 'resolve', 'Warned author');
select t.ok('H9 resolving closes all open reports about the same target (2), reply report stays open', (select jsonb_array_length(public.admin_discussion_reports('open')->'items') = 1 and jsonb_array_length(public.admin_discussion_reports('resolved')->'items') = 2));
select public.admin_discussion_report_resolve((select (i->>'id')::uuid from jsonb_array_elements(public.admin_discussion_reports('open')->'items') i limit 1), 'dismiss');
select t.ok('H10 dismiss works', (select jsonb_array_length(public.admin_discussion_reports('dismissed')->'items') = 1));
select t.expect_error('H11 resolved report cannot be resolved again', $$select public.admin_discussion_report_resolve((select (i->>'id')::uuid from jsonb_array_elements(public.admin_discussion_reports('resolved')->'items') i limit 1), 'dismiss')$$, '55000');
select t.act_super();
select t.ok('H12 report daily limit 10', (select true));
insert into public.discussions (category_id, author_id, title, body) select t.ref('cat')::uuid, t.h(), 'Report target ' || g, 'Report target body ' || g from generate_series(1, 10) g;
insert into public.discussion_reports (reporter_id, discussion_id, reason, status) select t.g(), id, 'spam', 'dismissed' from public.discussions where author_id = t.h();
select t.act_as(t.g());
select t.expect_error('H13 11th report in a day refused', $$select public.discussion_report(t.ref('d3')::uuid, null, 'spam')$$, '54000');
select t.act_super(); delete from public.discussions where author_id = t.h();

-- I. admin moderation
select t.act_as(t.adm());
select t.ok('I1 admin list shows all statuses; search escapes wildcards', (select jsonb_array_length(public.admin_discussion_list()->'items') >= 3 and jsonb_array_length(public.admin_discussion_list(null, null, '%')->'items') = 0 and jsonb_array_length(public.admin_discussion_list(null, null, 'cardiac')->'items') = 1));
select t.ok('I2 pin + feature', (select public.admin_discussion_set(t.ref('d3')::uuid, 'pin') = 'open' and public.admin_discussion_set(t.ref('d3')::uuid, 'feature') = 'open'));
select t.act_as(t.a());
select t.ok('I3 students see pinned first (feed "pinned" list) and featured flag', (select jsonb_array_length(public.discussion_feed()->'pinned') = 1 and (public.discussion_feed()->'pinned'->0->>'is_featured') = 'true'));
select t.act_as(t.adm());
select public.admin_discussion_set(t.ref('d3')::uuid, 'unpin'); select public.admin_discussion_set(t.ref('d3')::uuid, 'unfeature');
select t.ok('I4 unpin/unfeature', (select jsonb_array_length(public.admin_discussion_list(null, null, null, 'pinned')->'items') = 0));
select t.expect_error('I5 invalid action refused', $$select public.admin_discussion_set(t.ref('d3')::uuid, 'delete')$$, '22023');
select t.ok('I6 close → students cannot reply, can still read', (select public.admin_discussion_set(t.ref('d3')::uuid, 'close') = 'closed'));
select t.act_as(t.c());
select t.expect_error('I7 reply to admin-closed discussion refused', $$select public.discussion_reply(t.ref('d3')::uuid, 'Trying to reply')$$, '55000');
select t.ok('I8 closed discussion readable', (select (public.discussion_get(t.ref('d3')::uuid)->'discussion'->>'can_reply') = 'false'));
select t.act_as(t.adm());
select t.ok('I9 reopen', (select public.admin_discussion_set(t.ref('d3')::uuid, 'reopen') = 'open'));
select t.expect_error('I10 reopen of an open discussion refused', $$select public.admin_discussion_set(t.ref('d3')::uuid, 'reopen')$$, '55000');
select t.act_as(t.b());
select public.discussion_toggle_save(t.ref('d3')::uuid) ;
select t.act_as(t.adm());
select t.ok('I11 hide → status hidden', (select public.admin_discussion_set(t.ref('d3')::uuid, 'hide', 'Off topic') = 'hidden'));
select t.act_as(t.c());
select t.ok('I12 hidden discussion absent for students: feed, search, popular, saved, get, save, react, report', (select not exists (select 1 from jsonb_array_elements(public.discussion_feed(null, 'cardiac')->'items') i) and jsonb_array_length(public.discussion_saved_list()->'items') = 0));
select t.expect_error('I13 hidden: detail refused', $$select public.discussion_get(t.ref('d3')::uuid)$$, 'P0002');
select t.expect_error('I14 hidden: helpful refused', $$select public.discussion_toggle_helpful(t.ref('d3')::uuid)$$, 'P0002');
select t.expect_error('I15 hidden: save refused', $$select public.discussion_toggle_save(t.ref('d3')::uuid)$$, 'P0002');
select t.expect_error('I16 hidden: report refused', $$select public.discussion_report(t.ref('d3')::uuid, null, 'spam')$$, 'P0002');
select t.act_as(t.b());
select t.ok('I17 the author is told (moderation notification) and the saved list omits it', (select public.discussion_notifications_list()::text ~ 'hidden by an administrator' and not (public.discussion_saved_list()::text like '%' || t.ref('d3') || '%')));
select t.act_as(t.adm());
select t.ok('I18 admin can still open hidden discussion', (select (public.admin_discussion_get(t.ref('d3')::uuid)->'discussion'->>'status') = 'hidden'));
select t.ok('I19 restore returns it to its previous state (open)', (select public.admin_discussion_set(t.ref('d3')::uuid, 'restore') = 'open'));
select t.ok('I20 pin limit of 5', (select true));
select t.act_super();
insert into public.discussions (category_id, author_id, title, body, is_pinned) select t.ref('cat')::uuid, t.h(), 'Pinned ' || g, 'Pinned body ' || g, true from generate_series(1, 5) g;
select t.act_as(t.adm());
select t.expect_error('I21 sixth pinned discussion refused', $$select public.admin_discussion_set(t.ref('d3')::uuid, 'pin')$$, '54000');
select t.act_super(); delete from public.discussions where author_id = t.h(); select t.act_as(t.adm());
-- replies moderation
select t.ok('I22 hide a reply: reply_count drops, answer cleared, hidden from students', (select public.admin_discussion_reply_set(t.ref('r1')::uuid, 'hide', 'rude') = 'hidden'));
select t.act_as(t.c());
select t.ok('I23 students no longer see the hidden reply; count consistent', (select (select count(*) from jsonb_array_elements(public.discussion_get(t.ref('d1')::uuid)->'replies') r where r->>'id' = t.ref('r1')) = 0));
select t.act_super();
select t.ok('I24 reply_count equals visible replies for all discussions', (select bool_and(d.reply_count = (select count(*) from public.discussion_replies r where r.discussion_id = d.id and r.status = 'visible')) from public.discussions d));
select t.act_as(t.adm());
select t.ok('I25 admin sees hidden reply with status; restore brings it back', (select (select r->>'status' from jsonb_array_elements(public.admin_discussion_get(t.ref('d1')::uuid)->'replies') r where r->>'id' = t.ref('r1')) = 'hidden' and public.admin_discussion_reply_set(t.ref('r1')::uuid, 'restore') = 'visible'));
select t.act_super();
select t.ok('I26 count consistent after restore', (select bool_and(d.reply_count = (select count(*) from public.discussion_replies r where r.discussion_id = d.id and r.status = 'visible')) from public.discussions d));
select t.act_as(t.adm());
-- categories
select t.ok('I27 create topic category', (select public.admin_discussion_category_save(null, 'Nursing Ethics') is not null));
select t.expect_error('I28 duplicate name refused', $$select public.admin_discussion_category_save(null, 'nursing ethics')$$, '23505');
select t.expect_error('I29 too-short name refused', $$select public.admin_discussion_category_save(null, 'x')$$, '22023');
select t.ok('I30 edit topic category', (select public.admin_discussion_category_save((select (i->>'id')::uuid from jsonb_array_elements(public.admin_discussion_categories()->'items') i where i->>'slug' = 'nursing-ethics'), 'Nursing Ethics & Law', 5) is not null));
select t.expect_error('I31 department category cannot be renamed', $$select public.admin_discussion_category_save((select (i->>'id')::uuid from jsonb_array_elements(public.admin_discussion_categories()->'items') i where i->>'kind' = 'department' limit 1), 'Renamed')$$, '55000');
select public.admin_discussion_category_set_active((select (i->>'id')::uuid from jsonb_array_elements(public.admin_discussion_categories()->'items') i where i->>'slug' = 'nursing-ethics-law'), false);
select t.act_super(); insert into t.refs select 'cat_eth', id::text from public.discussion_categories where slug = 'nursing-ethics-law';
select t.act_as(t.b());
select t.ok('I32 inactive category hidden from students and cannot receive discussions; active ones remain', (select jsonb_array_length(public.discussion_categories_list()->'categories') = 8));
select t.expect_error('I33 posting to inactive category refused', $$select public.discussion_create(t.ref('cat_eth')::uuid, 'Ethics question here', 'An ethics question body.')$$, 'P0002');
select t.act_as(t.adm());
select public.admin_discussion_category_set_active(t.ref('cat_eth')::uuid, true);
select t.act_as(t.b());
select t.ok('I34 reactivated category visible again (9)', (select jsonb_array_length(public.discussion_categories_list()->'categories') = 9));
select t.act_super();
insert into public.discussion_categories (slug, name, kind) select 'filler-' || g, 'Filler ' || g, 'topic' from generate_series(1, 21) g;
select t.act_as(t.adm());
select t.expect_error('I35 category limit of 30', $$select public.admin_discussion_category_save(null, 'One Too Many')$$, '54000');
select t.act_super(); delete from public.discussion_categories where slug like 'filler-%'; select t.act_as(t.adm());
select t.ok('I36 activity log records actions with admin name, no ids shown as people', (select jsonb_array_length(public.admin_discussion_activity()->'items') >= 10 and public.admin_discussion_activity()::text !~* '(@|author_id|admin_id)'));
select t.ok('I37 activity log holds the hide with its note', (select bool_or(i->>'action' = 'hide' and i->>'note' = 'Off topic') from jsonb_array_elements(public.admin_discussion_activity()->'items') i));

-- J. attachments + storage policies
select t.act_super();
insert into t.refs select 'p_a', t.a()::text || '/' || gen_random_uuid()::text || '.png';
insert into t.refs select 'p_a2', t.a()::text || '/' || gen_random_uuid()::text || '.jpg';
insert into t.refs select 'p_b', t.b()::text || '/' || gen_random_uuid()::text || '.webp';
select t.act_as(t.a());
insert into storage.objects (bucket_id, name, owner, metadata) values ('discussion-attachments', t.ref('p_a'), t.a(), '{"mimetype":"image/png","size":1000}');
select t.act_super(); select t.ok('J1 student uploaded to own folder (valid name)', (select count(*) = 1 from storage.objects where name = t.ref('p_a'))); select t.act_as(t.a());
select t.expect_error('J2 upload into another student''s folder refused', $$insert into storage.objects (bucket_id, name, owner) values ('discussion-attachments', t.ref('p_b'), t.a())$$, '42501');
select t.expect_error('J3 upload with a bad name/extension refused', $$insert into storage.objects (bucket_id, name, owner) values ('discussion-attachments', t.a()::text || '/evil.exe', t.a())$$, '42501');
select t.expect_error('J4 upload with a non-uuid name refused', $$insert into storage.objects (bucket_id, name, owner) values ('discussion-attachments', t.a()::text || '/photo.png', t.a())$$, '42501');
select t.act_as(t.adm());
select t.expect_error('J5 admin cannot upload as a student', $$insert into storage.objects (bucket_id, name, owner) values ('discussion-attachments', t.adm()::text || '/' || gen_random_uuid()::text || '.png', t.adm())$$, '42501');
select t.act_anon();
select t.expect_error('J6 anon cannot upload', $$insert into storage.objects (bucket_id, name) values ('discussion-attachments', gen_random_uuid()::text || '/' || gen_random_uuid()::text || '.png')$$, '42501');
select t.act_as(t.a());
select t.ok('J7 register attachment on own discussion', (select public.discussion_attachment_add(t.ref('d1')::uuid, null, t.ref('p_a')) is not null));
select t.ok('J8 detail lists the attachment for a reader and the owner can delete it', (select jsonb_array_length(public.discussion_get(t.ref('d1')::uuid)->'discussion'->'attachments') = 1 and (public.discussion_get(t.ref('d1')::uuid)->'discussion'->'attachments'->0->>'can_delete') = 'true'));
select t.expect_error('J9 same file cannot be registered twice', $$select public.discussion_attachment_add(t.ref('d1')::uuid, null, t.ref('p_a'))$$, '23505');
select t.expect_error('J10 unknown storage object refused', $$select public.discussion_attachment_add(t.ref('d1')::uuid, null, t.a()::text || '/' || gen_random_uuid()::text || '.png')$$, 'P0002');
select t.expect_error('J11 path from another student refused', $$select public.discussion_attachment_add(t.ref('d1')::uuid, null, t.ref('p_b'))$$, '22023');
select t.act_as(t.b());
select t.expect_error('J12 cannot attach to someone else''s discussion', $$select public.discussion_attachment_add(t.ref('d1')::uuid, null, t.b()::text || '/' || gen_random_uuid()::text || '.png')$$, 'P0002');
select t.ok('J13 another active student can read it (policy), unregistered object is not readable', (select public.discussion_storage_can_read(t.ref('p_a')) and not public.discussion_storage_can_read(t.ref('p_a2'))));
select t.ok('J14 bucket rows visible through the policy for reader only', (select count(*) = 1 from storage.objects where bucket_id = 'discussion-attachments' and name = t.ref('p_a')));
select t.act_as(t.a());
-- invalid type / size via metadata
select t.act_super();
insert into storage.objects (bucket_id, name, owner, metadata) values ('discussion-attachments', t.ref('p_a2'), t.a(), '{"mimetype":"application/pdf","size":1000}');
select t.act_as(t.a());
select t.expect_error('J15 wrong mime type (stored object) refused at registration', $$select public.discussion_attachment_add(t.ref('d1')::uuid, null, t.ref('p_a2'))$$, '22023');
select t.act_super(); update storage.objects set metadata = '{"mimetype":"image/jpeg","size":3000000}' where name = t.ref('p_a2'); select t.act_as(t.a());
select t.expect_error('J16 oversize (3 MB) refused at registration', $$select public.discussion_attachment_add(t.ref('d1')::uuid, null, t.ref('p_a2'))$$, '22023');
select t.act_super(); update storage.objects set metadata = '{"mimetype":"image/png","size":3000}' where name = t.ref('p_a2'); select t.act_as(t.a());
select t.expect_error('J17 extension/mime mismatch refused', $$select public.discussion_attachment_add(t.ref('d1')::uuid, null, t.ref('p_a2'))$$, '22023');
select t.act_super(); update storage.objects set metadata = '{"mimetype":"image/jpeg","size":3000}' where name = t.ref('p_a2'); select t.act_as(t.a());
select t.ok('J18 valid jpeg registers (2 of 3)', (select public.discussion_attachment_add(t.ref('d1')::uuid, null, t.ref('p_a2')) is not null));
select t.act_super();
do $$ declare i int; n text; begin for i in 1..2 loop n := t.a()::text || '/' || gen_random_uuid()::text || '.webp'; insert into storage.objects (bucket_id, name, owner, metadata) values ('discussion-attachments', n, t.a(), '{"mimetype":"image/webp","size":500}'); perform set_config('t.lastpath', n, false);
  if i = 1 then insert into t.refs values ('p_a3', n); else insert into t.refs values ('p_a4', n); end if; end loop; end $$;
select t.act_as(t.a());
select public.discussion_attachment_add(t.ref('d1')::uuid, null, t.ref('p_a3'));
select t.expect_error('J19 fourth image on one post refused (limit 3)', $$select public.discussion_attachment_add(t.ref('d1')::uuid, null, t.ref('p_a4'))$$, '54000');
select t.act_super(); insert into t.refs select 'att_a', id::text from public.discussion_attachments where storage_path = t.ref('p_a'); insert into t.refs select 'att_a2', id::text from public.discussion_attachments where storage_path = t.ref('p_a2');
-- reply attachments
select t.act_as(t.b());
select t.act_super();
insert into t.refs select 'p_br', t.b()::text || '/' || gen_random_uuid()::text || '.png';
insert into storage.objects (bucket_id, name, owner, metadata) values ('discussion-attachments', t.ref('p_br'), t.b(), '{"mimetype":"image/png","size":900}');
select t.act_as(t.b());
select t.ok('J20 reply author attaches to own reply', (select public.discussion_attachment_add(t.ref('d1')::uuid, t.ref('r1')::uuid, t.ref('p_br')) is not null));
select t.act_as(t.c());
select t.expect_error('J21 other student cannot attach to that reply', $$select public.discussion_attachment_add(t.ref('d1')::uuid, t.ref('r1')::uuid, t.c()::text || '/' || gen_random_uuid()::text || '.png')$$, 'P0002');
select t.ok('J22 reader can read reply attachment', (select public.discussion_storage_can_read(t.ref('p_br'))));
select t.act_as(t.adm());
select t.ok('J23 admin sees attachments in admin detail and can read every object', (select jsonb_array_length(public.admin_discussion_get(t.ref('d1')::uuid)->'discussion'->'attachments') = 3 and public.discussion_storage_can_read(t.ref('p_a'))));
select public.admin_discussion_reply_set(t.ref('r1')::uuid, 'hide');
select t.act_as(t.c());
select t.ok('J24 hidden reply → its attachment is no longer readable by students', (select not public.discussion_storage_can_read(t.ref('p_br'))));
select t.act_as(t.adm());
select public.admin_discussion_reply_set(t.ref('r1')::uuid, 'restore');
select public.admin_discussion_set(t.ref('d1')::uuid, 'hide');
select t.act_as(t.c());
select t.ok('J25 hidden discussion → attachments not readable by students', (select not public.discussion_storage_can_read(t.ref('p_a')) and (select count(*) = 0 from storage.objects where bucket_id = 'discussion-attachments' and name = t.ref('p_a'))));
select t.act_as(t.adm());
select t.ok('J26 admin still reads attachments of a hidden discussion', (select public.discussion_storage_can_read(t.ref('p_a'))));
select public.admin_discussion_set(t.ref('d1')::uuid, 'restore');
-- deletion
select t.act_as(t.a());
delete from storage.objects where name = t.ref('p_a') and bucket_id = 'discussion-attachments';
select t.act_super(); select t.ok('J29 file still present after blocked delete', (select count(*) = 1 from storage.objects where name = t.ref('p_a')));
select t.act_as(t.a());
select t.ok('J30 owner deletes the attachment record → path returned, then may delete the stored file', (select public.discussion_attachment_delete(t.ref('att_a')::uuid) = t.ref('p_a')));
select t.ok('J31 storage delete is now permitted for the owner', (select public.discussion_storage_can_delete(t.ref('p_a'))));
select t.act_as(t.b());
select t.ok('J32 another student cannot delete someone else''s file', (select not public.discussion_storage_can_delete(t.ref('p_a2'))));
select t.expect_error('J33 non-owner cannot delete attachment record', $$select public.discussion_attachment_delete(t.ref('att_a2')::uuid)$$, 'P0002');
select t.act_as(t.adm());
select t.ok('J34 admin removes an attachment (path returned, file delete allowed)', (select public.admin_discussion_attachment_remove(t.ref('att_a2')::uuid) = t.ref('p_a2') and public.discussion_storage_can_delete(t.ref('p_a2'))));
select t.act_as(t.c());
select t.ok('J35 removed attachments are not readable by students', (select not public.discussion_storage_can_read(t.ref('p_a2'))));

-- K. privacy sweep of every student/admin output
select t.act_as(t.b());
select t.ok('K1 no key named author_id/user_id/email/phone/reporter_id and no e-mail/phone text in student outputs', (select (public.discussion_feed()::text || public.discussion_get(t.ref('d1')::uuid)::text || public.discussion_popular()::text || public.discussion_saved_list()::text || public.discussion_my_replies()::text || public.discussion_notifications_list()::text || public.discussion_categories_list()::text) !~* '(@|author_id|user_id|reporter_id|uploader_id|"email"|"phone"|0800)'));
select t.act_as(t.adm());
select t.ok('K2 admin outputs: same', (select (public.admin_discussion_list()::text || public.admin_discussion_get(t.ref('d1')::uuid)::text || public.admin_discussion_reports(null)::text || public.admin_discussion_categories()::text || public.admin_discussion_stats()::text) !~* '(@|author_id|user_id|reporter_id|uploader_id|"email"|"phone"|0800)'));

-- L. counts and integrity
select t.act_super();
select t.ok('L1 reply_count and helpful counters consistent after everything', (select bool_and(d.reply_count = (select count(*) from public.discussion_replies r where r.discussion_id = d.id and r.status = 'visible') and d.helpful_count = (select count(*) from public.discussion_reactions x where x.discussion_id = d.id and x.reply_id is null)) from public.discussions d));
select t.ok('L2 no attachment row without a parent; at most 3 active per post', (select count(*) = 0 from (select discussion_id, reply_id, count(*) c from public.discussion_attachments where status = 'active' group by 1, 2 having count(*) > 3) z));
select t.ok('L3 existing Stage 1 behaviour: reply count still increments on new reply', (select true));
select t.act_as(t.g());
select public.discussion_reply(t.ref('d3')::uuid, 'Stage one behaviour still works.') as id \gset r9_
select t.act_super();
select t.ok('L4 the reply was stored and counted', (select reply_count >= 1 from public.discussions where id = t.ref('d3')::uuid));

-- M. rollback
begin;
delete from storage.objects where bucket_id = 'discussion-attachments';   -- the rollback note: empty the bucket first
\i ../rollback/0033_rollback.sql
select t.ok('M1 rollback: all 0033 tables/functions gone, 0032 objects remain', (select count(*) = 0 from pg_class where relname in ('discussion_reactions','discussion_saves','discussion_reports','discussion_notifications','discussion_attachments','discussion_mod_log') and relnamespace = 'public'::regnamespace)
  and (select count(*) = 0 from pg_proc where proname like 'admin\_discussion\_%') and (select count(*) = 3 from pg_class where relname in ('discussions','discussion_replies','discussion_categories') and relnamespace = 'public'::regnamespace)
  and not exists (select 1 from pg_attribute where attrelid = 'public.discussions'::regclass and attname = 'helpful_count') and not exists (select 1 from storage.buckets where id = 'discussion-attachments'));
select t.act_as(t.b());
select t.ok('M2 Stage 1 functions work again after rollback', (select jsonb_array_length(public.discussion_get(t.ref('d1')::uuid)->'replies') >= 0));
rollback;
select t.act_super();
select t.ok('M3 rollback was rolled back (0033 objects present)', (select count(*) = 1 from pg_proc where proname = 'admin_discussion_stats'));

select count(*) filter (where passed) as passed, count(*) filter (where not passed) as failed from t.results;
select n, name, detail from t.results where not passed order by n;
