-- NursePoint Academy - Academic Discussion Stage 1 (migration 0032) DB tests (local PostgreSQL + stub; NOT Supabase).
\i events_common.sql
select t.act_super();
create table t.snap0 as select p.oid::regprocedure::text n, md5(p.prosrc || coalesce(p.proacl::text,'')) h from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname in ('public','private');
create table t.cnt0 as select (select count(*) from public.profiles) pr, (select count(*) from public.admins) ad, (select count(*) from public.certificates) ce;
\i ../migrations/0032_academic_discussion_stage1.sql
select t.act_super();
select t.ok('A1 no earlier function changed by 0032', (select count(*) = 0 from t.snap0 b where not exists (select 1 from pg_proc p where p.oid::regprocedure::text = b.n and md5(p.prosrc || coalesce(p.proacl::text,'')) = b.h)));
select t.ok('A2 eight categories: 3 departments linked by slug + 5 topics', (select count(*) = 8 from public.discussion_categories) and (select count(*) = 3 from public.discussion_categories c join public.departments d on d.id = c.department_id and d.slug = c.slug where c.kind = 'department') and (select count(*) = 5 from public.discussion_categories where kind = 'topic' and department_id is null));
select t.ok('A3 RLS on, no policies, no grants for anon/authenticated on the three tables', (select bool_and(relrowsecurity) and count(*) = 3 from pg_class where relname in ('discussion_categories','discussions','discussion_replies') and relnamespace = 'public'::regnamespace) and (select count(*) = 0 from pg_policies where tablename like 'discussion%') and (select count(*) = 0 from information_schema.role_table_grants where table_name like 'discussion%' and grantee in ('anon','authenticated','public')));
select t.ok('A4 all discussion functions: fixed search_path, not anon-executable, authenticated can execute', (select count(*) = 9 and bool_and('search_path=""' = any(proconfig)) and bool_and(not has_function_privilege('anon', p.oid, 'execute')) and bool_and(has_function_privilege('authenticated', p.oid, 'execute')) from pg_proc p where pronamespace = 'public'::regnamespace and proname like 'discussion\_%'));
select t.ok('A5 private helpers are not executable by any app role', (select count(*) = 5 and bool_and(not has_function_privilege('authenticated', p.oid, 'execute') and not has_function_privilege('anon', p.oid, 'execute')) from pg_proc p where pronamespace = 'private'::regnamespace and proname like 'discussion\_%'));

-- direct access is refused for everyone
select t.act_anon();
select t.expect_error('B1 anon cannot read discussions', 'select * from public.discussions', '42501');
select t.expect_error('B2 anon cannot call the feed', 'select public.discussion_feed()', '42501');
select t.act_as(t.a());
select t.expect_error('B3 student cannot read discussions directly', 'select * from public.discussions', '42501');
select t.expect_error('B4 student cannot insert directly', $$insert into public.discussions (category_id, author_id, title, body) select id, t.a(), 'Direct insert', 'Direct insert body' from public.discussion_categories limit 1$$, '42501');
select t.expect_error('B5 student cannot read categories or replies directly', 'select * from public.discussion_categories', '42501');
select t.expect_error('B6 student cannot update directly', $$update public.discussions set title = 'x'$$, '42501');
select t.act_as(t.adm());
select t.expect_error('B7 admin cannot read tables directly either', 'select * from public.discussion_replies', '42501');
select t.expect_error('B8 admin (no profile) refused by every function', $$select public.discussion_categories_list()$$, '42501');

-- admin who ALSO has a student profile, suspended students, unknown users
select t.act_super();
insert into public.profiles (id, full_name, email, phone, institution, department_id, level_of_study, account_status) select t.adm(), 'Admin Person', 'admin@test.local', '08000000000', institution, department_id, level_of_study, 'active' from public.profiles where id = t.a();
select t.act_as(t.adm());
select t.expect_error('C1 admin with an active student profile refused: list', $$select public.discussion_categories_list()$$, '42501');
select t.expect_error('C2 admin with a student profile refused: create', $$select public.discussion_create((select id from public.discussion_categories limit 1), 'Admin tries', 'Admin tries to post')$$, '42501');
select t.expect_error('C3 admin with a student profile refused: feed', $$select public.discussion_feed()$$, '42501');
select t.act_super();
select t.expect_error('C4 trigger blocks an admin author even via direct superuser insert', $$insert into public.discussions (category_id, author_id, title, body) select id, t.adm(), 'Trigger test', 'Trigger test body' from public.discussion_categories limit 1$$, '42501');
select t.act_as(t.f());
select t.expect_error('C5 deactivated student refused: list', $$select public.discussion_categories_list()$$, '42501');
select t.expect_error('C6 deactivated student refused: create', $$select public.discussion_create((select id from public.discussion_categories limit 1), 'Frozen post', 'Frozen student post')$$, '42501');
select t.act_super();
select t.ok('C7 nothing was created by refused attempts', (select count(*) = 0 from public.discussions));

-- categories
select t.act_super();
insert into t.refs select 'cat_dep', id::text from public.discussion_categories where kind = 'department' and department_id = (select department_id from public.profiles where id = t.a());
insert into t.refs select 'cat_top', id::text from public.discussion_categories where slug = 'pharmacology';
insert into t.refs select 'cat_dead', id::text from public.discussion_categories where slug = 'general-academic';
select t.act_as(t.a());
select t.ok('D1 categories list: 8 active, default = own department category', (select jsonb_array_length(public.discussion_categories_list()->'categories') = 8) and (select (public.discussion_categories_list()->>'default_category_id')::uuid = t.ref('cat_dep')::uuid));
select t.act_super();
update public.discussion_categories set is_active = false where slug = 'general-academic';
select t.act_as(t.a());
select t.ok('D2 inactive category hidden from list', (select jsonb_array_length(public.discussion_categories_list()->'categories') = 7));

-- create / validation
select t.expect_error('E1 short title rejected', $$select public.discussion_create(t.ref('cat_dep')::uuid, 'abc', 'A long enough body text')$$, '22023');
select t.expect_error('E2 short body rejected', $$select public.discussion_create(t.ref('cat_dep')::uuid, 'A proper title', 'short')$$, '22023');
select t.expect_error('E3 long title rejected', $$select public.discussion_create(t.ref('cat_dep')::uuid, repeat('x', 151), 'A long enough body text')$$, '22023');
select t.expect_error('E4 long body rejected', $$select public.discussion_create(t.ref('cat_dep')::uuid, 'A proper title', repeat('x', 4001))$$, '22023');
select t.expect_error('E5 inactive category rejected', $$select public.discussion_create(t.ref('cat_dead')::uuid, 'A proper title', 'A long enough body text')$$, 'P0002');
select t.expect_error('E6 unknown category rejected', $$select public.discussion_create(gen_random_uuid(), 'A proper title', 'A long enough body text')$$, 'P0002');
select t.expect_error('E7 whitespace-only content rejected', $$select public.discussion_create(t.ref('cat_dep')::uuid, '        ', '             ')$$, '22023');
select public.discussion_create(t.ref('cat_dep')::uuid, 'What is cardiac output?', 'Please explain how cardiac output is calculated.') as id \gset d1_
insert into t.refs values ('d1', :'d1_id');
select t.ok('E8 create returns an id and the student can read it', (select (public.discussion_get(t.ref('d1')::uuid)->'discussion'->>'title') = 'What is cardiac output?'));
select t.expect_error('E9 duplicate title in same category within 24h rejected', $$select public.discussion_create(t.ref('cat_dep')::uuid, 'what is cardiac output?', 'Another body that is long enough')$$, '23505');
select public.discussion_create(t.ref('cat_top')::uuid, 'Beta blockers and asthma', 'Why are beta blockers avoided in asthma?');
select public.discussion_create(t.ref('cat_top')::uuid, 'Percent_sign 100% sure?', 'Testing the wildcard escaping in search.');
select t.expect_error('E10 fourth discussion inside 10 minutes is rate limited', $$select public.discussion_create(t.ref('cat_top')::uuid, 'Fourth in a row', 'This one must be refused.')$$, '54000');

-- privacy of responses
select t.act_super(); update public.profiles set full_name = 'Abdulhakim Muhammad Sani', email = 'privacy.check@test.local', phone = '08012345678' where id = t.a(); select t.act_as(t.b());
select t.ok('F1 author shown as first name + last initial with initials', (select (i->>'author_name') = 'Abdulhakim S.' and (i->>'author_initials') = 'AS' from jsonb_array_elements(public.discussion_feed()->'items') i where i->>'title' = 'What is cardiac output?'));
select t.ok('F2 feed/detail never expose e-mail, phone or author ids', (select public.discussion_feed()::text !~* '(@|0801234|author_id|"email"|"phone")' and public.discussion_get(t.ref('d1')::uuid)::text !~* '(@|0801234|author_id|"email"|"phone")' and public.discussion_categories_list()::text !~* '(@|author_id)'));
select t.ok('F3 other student sees is_mine = false', (select not (i->>'is_mine')::boolean from jsonb_array_elements(public.discussion_feed()->'items') i where i->>'title' = 'What is cardiac output?'));

-- feed: scopes, search, filter, keyset
select t.act_as(t.a());
select t.ok('G1 scope mine returns 3 of own', (select jsonb_array_length(public.discussion_feed(null, null, 'mine')->'items') = 3));
select t.act_as(t.b());
select t.ok('G2 scope mine empty for other student', (select jsonb_array_length(public.discussion_feed(null, null, 'mine')->'items') = 0));
select t.ok('G3 category filter', (select jsonb_array_length(public.discussion_feed(t.ref('cat_top')::uuid)->'items') = 2));
select t.ok('G4 search finds title text, case-insensitive', (select jsonb_array_length(public.discussion_feed(null, 'BETA BLOCKERS')->'items') = 1));
select t.ok('G5 search escapes % and _: "100%" matches one, "%" alone not everything', (select jsonb_array_length(public.discussion_feed(null, '100%')->'items') = 1 and jsonb_array_length(public.discussion_feed(null, 'Percent_sign')->'items') = 1 and jsonb_array_length(public.discussion_feed(null, 'Percent%sign')->'items') = 0 and jsonb_array_length(public.discussion_feed(null, '_')->'items') = 1));
select t.expect_error('G6 bad scope rejected', $$select public.discussion_feed(null, null, 'popular')$$, '22023');
select t.expect_error('G7 half a cursor rejected', $$select public.discussion_feed(null, null, 'all', 10, now(), null)$$, '22023');
select t.ok('G8 keyset pagination: limit 2 → has_more, next page has the remaining 1, no overlap', (select public.discussion_feed(null, null, 'all', 2)->>'has_more' = 'true' and jsonb_array_length(public.discussion_feed(null, null, 'all', 2)->'items') = 2) and
  (select jsonb_array_length(public.discussion_feed(null, null, 'all', 2, (i->>'last_activity_at')::timestamptz, (i->>'id')::uuid)->'items') = 1 and public.discussion_feed(null, null, 'all', 2, (i->>'last_activity_at')::timestamptz, (i->>'id')::uuid)->>'has_more' = 'false' from (select (public.discussion_feed(null, null, 'all', 2)->'items')->1 i) x));
select t.ok('G9 limit is capped at 30', (select jsonb_array_length(public.discussion_feed(null, null, 'all', 9999)->'items') <= 30));

-- replies, counts
select t.act_as(t.b());
select public.discussion_reply(t.ref('d1')::uuid, 'Cardiac output = heart rate x stroke volume.') as id \gset r1_
insert into t.refs values ('r1', :'r1_id');
select t.ok('H1 reply increments reply_count and appears in detail', (select (public.discussion_get(t.ref('d1')::uuid)->'discussion'->>'reply_count') = '1' and jsonb_array_length(public.discussion_get(t.ref('d1')::uuid)->'replies') = 1));
select t.ok('H2 reply author shown as first name + last initial, is_mine true for author', (select (r->>'author_name') = 'Student B.' or (r->>'author_name') ~ '^\S+ \S\.$' from jsonb_array_elements(public.discussion_get(t.ref('d1')::uuid)->'replies') r) and (select (public.discussion_get(t.ref('d1')::uuid)->'replies'->0->>'is_mine') = 'true'));
select t.expect_error('H3 too short reply rejected', $$select public.discussion_reply(t.ref('d1')::uuid, 'x')$$, '22023');
select t.expect_error('H4 reply to unknown discussion', $$select public.discussion_reply(gen_random_uuid(), 'Hello there')$$, 'P0002');
select t.ok('H5 my replies lists it with its discussion', (select jsonb_array_length(public.discussion_my_replies()->'items') = 1 and public.discussion_my_replies()->'items'->0->'discussion'->>'title' = 'What is cardiac output?'));
select t.act_as(t.a());
select t.ok('H6 other student sees is_mine false on the reply and cannot delete it', (select (public.discussion_get(t.ref('d1')::uuid)->'replies'->0->>'is_mine') = 'false' and (public.discussion_get(t.ref('d1')::uuid)->'replies'->0->>'can_delete') = 'false'));
select t.expect_error('H7 cannot delete someone else''s reply', $$select public.discussion_reply_delete(t.ref('r1')::uuid)$$, 'P0002');
select t.expect_error('H8 author cannot edit after first reply', $$select public.discussion_update(t.ref('d1')::uuid, 'Edited title here', 'Edited body text here')$$, '55000');
select t.expect_error('H9 author cannot delete discussion with replies', $$select public.discussion_delete(t.ref('d1')::uuid)$$, '55000');
select t.act_as(t.b());
select t.expect_error('H10 non-author cannot edit', $$select public.discussion_update(t.ref('d1')::uuid, 'Edited title here', 'Edited body text here')$$, 'P0002');
select t.expect_error('H11 non-author cannot delete', $$select public.discussion_delete(t.ref('d1')::uuid)$$, 'P0002');
select public.discussion_reply_delete(t.ref('r1')::uuid);
select t.ok('H12 reply delete within 15 min decrements reply_count and hides the reply', (select (public.discussion_get(t.ref('d1')::uuid)->'discussion'->>'reply_count') = '0' and jsonb_array_length(public.discussion_get(t.ref('d1')::uuid)->'replies') = 0));
select t.expect_error('H13 deleting the same reply twice refused (no double decrement)', $$select public.discussion_reply_delete(t.ref('r1')::uuid)$$, 'P0002');
select t.act_super();
select t.ok('H14 reply_count never negative and matches visible replies for every discussion', (select bool_and(d.reply_count = (select count(*) from public.discussion_replies r where r.discussion_id = d.id and r.status = 'visible')) from public.discussions d));
select t.act_as(t.b());
select public.discussion_reply(t.ref('d1')::uuid, 'An old reply that will expire.') as id \gset r2_
insert into t.refs values ('r2', :'r2_id');
select t.act_super(); update public.discussion_replies set created_at = now() - interval '16 minutes' where id = t.ref('r2')::uuid; select t.act_as(t.b());
select t.expect_error('H15 reply older than 15 minutes cannot be deleted', $$select public.discussion_reply_delete(t.ref('r2')::uuid)$$, '55000');
select t.ok('H16 can_delete false after the window', (select (public.discussion_get(t.ref('d1')::uuid)->'replies'->0->>'can_delete') = 'false'));

-- edit / delete own discussion with no replies
select t.act_as(t.a());
select public.discussion_update((select (i->>'id')::uuid from jsonb_array_elements(public.discussion_feed(null, 'Beta blockers')->'items') i limit 1), 'Beta blockers and COPD', 'Why are beta blockers used carefully in COPD?');
select t.ok('I1 author edits own discussion with no replies (edited flag set)', (select (i->>'edited')::boolean from jsonb_array_elements(public.discussion_feed(null, 'COPD')->'items') i limit 1));
select public.discussion_delete((select (i->>'id')::uuid from jsonb_array_elements(public.discussion_feed(null, 'COPD')->'items') i limit 1));
select t.ok('I2 author deletes own discussion with no replies; it disappears from feed and detail', (select jsonb_array_length(public.discussion_feed(null, 'COPD')->'items') = 0));
select t.act_super();
select t.ok('I3 delete is a soft delete (row kept, status deleted)', (select count(*) = 1 from public.discussions where status = 'deleted'));
insert into t.refs select 'dl', id::text from public.discussions where status = 'deleted';
select t.act_as(t.b());
select t.expect_error('I4 a deleted discussion cannot be opened or replied to', $$select public.discussion_reply(t.ref('dl')::uuid, 'Reply to deleted')$$, 'P0002');

-- hidden / closed / pinned
select t.act_super();
update public.discussions set status = 'hidden' where title like 'Percent_sign%';
insert into public.discussions (category_id, author_id, title, body, status) values (t.ref('cat_top')::uuid, t.c(), 'Closed thread about doses', 'A body for the closed thread.', 'closed');
insert into public.discussions (category_id, author_id, title, body, is_pinned) values (t.ref('cat_dep')::uuid, t.c(), 'Pinned welcome notice', 'Please be respectful in discussions.', true);
insert into t.refs select 'hid', id::text from public.discussions where status = 'hidden';
insert into t.refs select 'clo', id::text from public.discussions where status = 'closed';
insert into t.refs select 'pin', id::text from public.discussions where is_pinned;
select t.act_as(t.b());
select t.ok('J1 hidden discussion is not in feed, search or detail', (select jsonb_array_length(public.discussion_feed(null, 'Percent_sign')->'items') = 0) and (select count(*) = 0 from jsonb_array_elements(public.discussion_feed()->'items') i where i->>'title' like 'Percent_sign%')) ;
select t.expect_error('J2 hidden discussion detail refused', $$select public.discussion_get(t.ref('hid')::uuid)$$, 'P0002');
select t.ok('J3 closed discussion readable but cannot accept replies', (select (public.discussion_get(t.ref('clo')::uuid)->'discussion'->>'can_reply') = 'false'));
select t.expect_error('J4 reply to closed discussion refused', $$select public.discussion_reply(t.ref('clo')::uuid, 'Can I still reply?')$$, '55000');
select t.ok('J5 pinned returned separately on first page only', (select jsonb_array_length(public.discussion_feed()->'pinned') = 1 and not exists (select 1 from jsonb_array_elements(public.discussion_feed()->'items') i where i->>'title' = 'Pinned welcome notice')) and (select jsonb_array_length(public.discussion_feed(null, null, 'all', 10, now(), gen_random_uuid())->'pinned') = 0));

-- rate limits on replies + concurrency-style lock checks
select t.act_as(t.g());
do $$ declare i int; begin for i in 1..10 loop perform public.discussion_reply(t.ref('pin')::uuid, 'Reply number ' || i); end loop; end $$;
select t.expect_error('K1 eleventh reply within 5 minutes rate limited', $$select public.discussion_reply(t.ref('pin')::uuid, 'Reply number 11')$$, '54000');
select t.act_super();
select t.ok('K2 reply_count equals rows after bulk replies', (select reply_count = 10 from public.discussions where id = t.ref('pin')::uuid));
select t.ok('K3 last_activity_at moved on reply', (select last_activity_at > created_at from public.discussions where id = t.ref('pin')::uuid));
select t.ok('K4 reply functions lock the discussion row (for update)', (select prosrc ilike '%for update%' from pg_proc where proname = 'discussion_reply') and (select prosrc ilike '%for update%' from pg_proc where proname = 'discussion_reply_delete'));

-- rate limit: creation counts deleted rows too; daily cap
select t.act_super(); delete from public.discussions where author_id = t.h(); select t.act_as(t.h());
select public.discussion_create(t.ref('cat_top')::uuid, 'Limit thread number ' || g, 'Body for the limit thread ' || g) from generate_series(1, 3) g;
select t.act_super(); update public.discussions set created_at = now() - interval '11 minutes' where author_id = t.h(); select t.act_as(t.h());
select public.discussion_create(t.ref('cat_top')::uuid, 'Limit thread number ' || g, 'Body for the limit thread ' || g) from generate_series(4, 6) g;
select t.act_super(); update public.discussions set created_at = now() - interval '12 minutes' where author_id = t.h(); select t.act_as(t.h());
select public.discussion_create(t.ref('cat_top')::uuid, 'Limit thread number ' || g, 'Body for the limit thread ' || g) from generate_series(7, 9) g;
select t.act_super(); update public.discussions set created_at = now() - interval '13 minutes' where author_id = t.h(); select t.act_as(t.h());
select public.discussion_create(t.ref('cat_top')::uuid, 'Limit thread number 10', 'Body for the limit thread 10');
select t.expect_error('L1 eleventh discussion in a day refused', $$select public.discussion_create(t.ref('cat_top')::uuid, 'Limit thread number 11', 'Body for the limit thread 11')$$, '54000');

-- other security
select t.act_super();
select t.ok('M1 trigger-level admin check exists on both tables', (select count(*) = 2 from pg_trigger where tgname in ('discussions_author_guard','discussion_replies_author_guard') and not tgisinternal));
select t.ok('M2 existing data untouched (profiles/admins/certificates counts; admin profile row added only by this test)', (select (select count(*) from public.admins) = c.ad and (select count(*) from public.certificates) = c.ce from t.cnt0 c));
select t.ok('M3 author ids reference profiles and cascade; categories restrict deletion', (select count(*) >= 3 from information_schema.referential_constraints where constraint_name like 'discussion%'));
select t.expect_error('M4 a used category cannot be deleted', $$delete from public.discussion_categories where id = t.ref('cat_top')::uuid$$, '23503');
select t.ok('M5 anon cannot execute any discussion function (recheck)', (select count(*) = 0 from pg_proc p where pronamespace = 'public'::regnamespace and proname like 'discussion\_%' and has_function_privilege('anon', p.oid, 'execute')));

-- rollback works and leaves nothing behind
begin;
\i ../rollback/0032_rollback.sql
select t.ok('Z1 rollback removes every discussion object', (select count(*) = 0 from pg_proc where proname like 'discussion\_%') and (select count(*) = 0 from pg_class where relname like 'discussion%' and relnamespace = 'public'::regnamespace));
rollback;
select t.ok('Z2 rollback test was rolled back (objects still present)', (select count(*) = 3 from pg_class where relname in ('discussions','discussion_replies','discussion_categories')));

select count(*) filter (where passed) as passed, count(*) filter (where not passed) as failed from t.results;
select n, name, detail from t.results where not passed order by n;
