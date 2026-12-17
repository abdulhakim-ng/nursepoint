-- NursePoint Academy - Payments phase - database and RLS tests (Paystack tables and functions) (local PostgreSQL + stub; NOT Supabase).
\set ON_ERROR_STOP on
create schema t;
grant usage on schema t to anon, authenticated;
create table t.results (n serial, name text, passed boolean, detail text);
create function t.ok(p_name text, p_cond boolean, p_detail text default '') returns void
  language plpgsql security definer as $$ begin insert into t.results(name, passed, detail) values (p_name, coalesce(p_cond,false), p_detail); end $$;
create function t.act_as(p_uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, false);
  reset role; set role authenticated;
end $$;
create function t.act_anon() returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', '', false);
  reset role; set role anon;
end $$;
create function t.act_super() returns void language plpgsql as $$
begin perform set_config('request.jwt.claims', '', false); reset role; end $$;
create function t.expect_error(p_name text, p_sql text, p_state text default null) returns void language plpgsql as $$
declare v_state text;
begin
  begin
    execute p_sql;
    perform t.ok(p_name, false, 'expected an error but none was raised');
  exception when others then
    get stacked diagnostics v_state = returned_sqlstate;
    perform t.ok(p_name, p_state is null or v_state = p_state, 'sqlstate ' || v_state);
  end;
end $$;
create function t.affected(p_sql text) returns bigint language plpgsql as $$
declare n bigint; begin execute p_sql; get diagnostics n = row_count; return n; end $$;

create function t.scalar(p_sql text) returns boolean language plpgsql as $$
declare v boolean; begin execute p_sql into v; return v; end $$;


grant usage on schema t to service_role;
create table t.refs (k text primary key, v text);
grant all on t.refs to service_role, authenticated;
create function t.act_service() returns void language plpgsql as $$
begin perform set_config('request.jwt.claims', '', false); reset role; set role service_role; end $$;
create function t.ref(p text) returns text language sql security definer as $$ select v from t.refs where k = p $$;
grant execute on function t.ref(text) to service_role, authenticated;
\i ../migrations/0001_departments.sql
\i ../migrations/0002_profiles_admins.sql
\i ../migrations/0003_functions_triggers.sql
\i ../migrations/0004_rls_policies.sql
\i ../migrations/0005_admin_rpc_bootstrap.sql
\i ../migrations/0006_courses_tables.sql
\i ../migrations/0007_courses_rls_functions.sql
\i ../migrations/0008_course_cover_storage.sql
\i ../migrations/0009_books_tables.sql
\i ../migrations/0010_books_rls_functions.sql
\i ../migrations/0011_book_storage.sql
\i ../migrations/0012_payments.sql

select t.act_super();
insert into auth.users (id, email, email_confirmed_at, raw_user_meta_data) values
 ('a0000000-0000-0000-0000-00000000000a','a@test.local', now(), '{"full_name":"Student Alpha","phone":"08011112222","institution":"Test College","department":"general-nursing","level_of_study":"year-1"}'),
 ('b0000000-0000-0000-0000-00000000000b','b@test.local', now(), '{"full_name":"Student Bravo","phone":"08033334444","institution":"Other College","department":"midwifery","level_of_study":"year-2"}'),
 ('c0000000-0000-0000-0000-00000000000c','c@test.local', now(), '{"full_name":"Student Charlie","phone":"08055556666","institution":"Third College","department":"community-nursing","level_of_study":"year-3"}'),
 ('f0000000-0000-0000-0000-00000000000f','f@test.local', now(), '{"full_name":"Student Frozen","phone":"08077778888","institution":"Third College","department":"general-nursing","level_of_study":"year-3"}'),
 ('d0000000-0000-0000-0000-0000000000ad','admin@test.local', now(), '{}');
insert into public.admins (id, full_name, email) values ('d0000000-0000-0000-0000-0000000000ad','Admin One','admin@test.local');
update public.profiles set account_status = 'deactivated' where email = 'f@test.local';

-- books (inserted as owner): id, title, dept, all?, status, read_en, read_price, dl_en, dl_price, featured
insert into public.books (id, title, author, department_id, applies_to_all, status, read_enabled, read_price, download_enabled, download_price, pdf_size_bytes, featured)
select v.id::uuid, v.title, 'Test Author', case when v.allx then null else (select id from public.departments where slug = v.dept) end, v.allx, v.st, v.re, v.rp, v.de, v.dp, 1000, v.ft
from (values
 ('20000000-0000-0000-0000-000000000001','GN paid both','general-nursing',false,'published',true,500,true,1000,true),
 ('20000000-0000-0000-0000-000000000002','All free read, paid dl','',true,'published',true,0,true,700,false),
 ('20000000-0000-0000-0000-000000000003','MW paid both','midwifery',false,'published',true,700,true,700,false),
 ('20000000-0000-0000-0000-000000000004','GN draft','general-nursing',false,'draft',true,500,true,500,false),
 ('20000000-0000-0000-0000-000000000005','GN read only','general-nursing',false,'published',true,300,false,0,false),
 ('20000000-0000-0000-0000-000000000006','GN download only','general-nursing',false,'published',false,0,true,400,false),
 ('20000000-0000-0000-0000-000000000007','GN fully free','general-nursing',false,'published',true,0,true,0,false)
) as v(id,title,dept,allx,st,re,rp,de,dp,ft);
insert into storage.objects (bucket_id, name)
select 'book-files', id || '/' || f from (select unnest(array['20000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000003','20000000-0000-0000-0000-000000000004','20000000-0000-0000-0000-000000000005','20000000-0000-0000-0000-000000000006','20000000-0000-0000-0000-000000000007']) id) x, unnest(array['read.pdf','download.pdf']) f;


create function t.a()   returns uuid language sql immutable as $$ select 'a0000000-0000-0000-0000-00000000000a'::uuid $$;
create function t.b()   returns uuid language sql immutable as $$ select 'b0000000-0000-0000-0000-00000000000b'::uuid $$;
create function t.c()   returns uuid language sql immutable as $$ select 'c0000000-0000-0000-0000-00000000000c'::uuid $$;
create function t.f()   returns uuid language sql immutable as $$ select 'f0000000-0000-0000-0000-00000000000f'::uuid $$;
create function t.adm() returns uuid language sql immutable as $$ select 'd0000000-0000-0000-0000-0000000000ad'::uuid $$;
create function t.bk(n int) returns uuid language sql immutable as $$ select ('20000000-0000-0000-0000-00000000000' || n)::uuid $$;
create function t.st(p text) returns text language sql security definer as $$ select payment_status || '/' || verification_status from public.book_purchases where transaction_reference = t.ref(p) $$;
grant execute on function t.a(), t.b(), t.c(), t.f(), t.adm(), t.bk(int), t.st(text) to anon, authenticated, service_role;

-- ===== structure and grants =====
select t.act_super();
select t.ok('new payment tables have RLS enabled', (select bool_and(relrowsecurity) from pg_class where oid in ('public.payment_settings'::regclass,'public.payment_events'::regclass,'public.refunds'::regclass,'public.payment_audit_log'::regclass)));
select t.ok('default settings: customer pays, payments closed, live not approved', (select fee_mode='customer' and not payments_enabled and not live_mode_approved and currency='NGN' from public.payment_settings));
select t.expect_error('only one settings row can exist', $$insert into public.payment_settings (id) values (false)$$, '23514');
select t.ok('old fulfil_book_purchase no longer exists', to_regprocedure('public.fulfil_book_purchase(uuid,uuid,text,numeric,text,text)') is null);
select t.ok('authenticated has only SELECT on payment tables and purchases',
  (select count(*) = 0 from information_schema.table_privileges where grantee = 'authenticated' and table_name in ('payment_settings','payment_events','refunds','payment_audit_log','book_purchases','book_access') and privilege_type <> 'SELECT'));
select t.ok('anon has no privileges on payment tables',
  (select count(*) = 0 from information_schema.table_privileges where grantee = 'anon' and table_name in ('payment_settings','payment_events','refunds','payment_audit_log','book_purchases')));
select t.ok('server-only functions are executable by service_role only',
  (select bool_and(has_function_privilege('service_role', p.oid, 'execute') and not has_function_privilege('authenticated', p.oid, 'execute') and not has_function_privilege('anon', p.oid, 'execute'))
     from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('create_payment_intent','payment_for_student','attach_payment_gateway','mark_payment_init_failed','record_verified_payment','claim_payment_event','finish_payment_event','apply_refund_event')));
select t.ok('student/admin functions are not executable by anon',
  (select bool_and(not has_function_privilege('anon', p.oid, 'execute')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('quote_book_payment','my_payments','admin_update_payment_settings','admin_payments_search','admin_payment_detail','admin_payment_stats','admin_request_refund','admin_update_refund')));
select t.ok('private helper functions are not executable by authenticated',
  not has_function_privilege('authenticated', 'private.quote(uuid,uuid,text)', 'execute') and not has_function_privilege('authenticated', 'private.sweep_abandoned()', 'execute'));
select t.ok('departments untouched (3)', (select count(*) = 3 from public.departments));

-- ===== fee formula (expected values computed independently in Python with Decimal) =====
select t.ok('fee 500 -> 7.63 (flat waived below 2,500)',  private.calc_customer_fee(500, 0.015, 100, 2500, 2000) = 7.63);
select t.ok('fee 1000 -> 15.24',  private.calc_customer_fee(1000, 0.015, 100, 2500, 2000) = 15.24);
select t.ok('fee 2450 -> 37.32 (still waived)', private.calc_customer_fee(2450, 0.015, 100, 2500, 2000) = 37.32);
select t.ok('fee 2490 -> 139.46 (waiver no longer applies, flat 100 added)', private.calc_customer_fee(2490, 0.015, 100, 2500, 2000) = 139.46);
select t.ok('fee 5000 -> 177.68', private.calc_customer_fee(5000, 0.015, 100, 2500, 2000) = 177.68);
select t.ok('fee 200000 -> capped at 2,000', private.calc_customer_fee(200000, 0.015, 100, 2500, 2000) = 2000.00);
select t.ok('fee follows the settings passed in (not hardcoded): 2% no flat', private.calc_customer_fee(1000, 0.02, 0, 0, 2000) = 20.42);
select t.ok('fee for price 0 is 0', private.calc_customer_fee(0, 0.015, 100, 2500, 2000) = 0);
select t.ok('Paystack check: after Paystack takes its fee from (price + fee), the owner still gets >= price',
  (select bool_and((p + f) - least(((p + f) * 0.015 + case when (p + f) < 2500 then 0 else 100 end), 2000) >= p)
     from (select p, private.calc_customer_fee(p, 0.015, 100, 2500, 2000) f from unnest(array[300,400,500,700,1000,2490,2500,3000,5000,20000,200000]::numeric[]) p) x));

-- ===== anon =====
select t.act_anon();
select t.expect_error('anon cannot read purchases', 'select * from public.book_purchases', '42501');
select t.expect_error('anon cannot read payment settings', 'select * from public.payment_settings', '42501');
select t.expect_error('anon cannot quote', $$select public.quote_book_payment(t.bk(1), 'read_online')$$, '42501');
select t.expect_error('anon cannot create a payment', $$select public.create_payment_intent(t.a(), t.bk(1), 'read_online')$$, '42501');
select t.expect_error('anon cannot record a verified payment', $$select public.record_verified_payment('X','success',1,'NGN',0,null,now(),'card','verify')$$, '42501');

-- ===== payments closed by default =====
select t.act_service();
select t.expect_error('create_payment_intent refused while payments are disabled', $$select public.create_payment_intent(t.a(), t.bk(1), 'read_online')$$, '55000');

-- ===== student A: quotes (read-only preview), customer-pays default =====
select t.act_as(t.a());
select t.ok('quote B1 read_online: 500 + 7.63 = 507.63', (select (q->>'price')::numeric = 500 and (q->>'fee')::numeric = 7.63 and (q->>'total')::numeric = 507.63 and q->>'currency' = 'NGN' and q->>'fee_mode' = 'customer' from (select public.quote_book_payment(t.bk(1), 'read_online') q) s));
select t.ok('quote B1 download: 1000 + 15.24', (select (q->>'total')::numeric = 1015.24 from (select public.quote_book_payment(t.bk(1), 'download') q) s));
select t.ok('read and download prices are separate (500 vs 1000)', (select (public.quote_book_payment(t.bk(1),'read_online')->>'price')::numeric <> (public.quote_book_payment(t.bk(1),'download')->>'price')::numeric));
select t.ok('quote returns the student identity from the session (not from input)', (select q->>'student_email' = 'a@test.local' from (select public.quote_book_payment(t.bk(1), 'read_online') q) s));
select t.expect_error('fully free product cannot be bought', $$select public.quote_book_payment(t.bk(7), 'read_online')$$, '22023');
select t.expect_error('free read of book 2 cannot be bought', $$select public.quote_book_payment(t.bk(2), 'read_online')$$, '22023');
select t.expect_error('product not offered (book 5 has no download)', $$select public.quote_book_payment(t.bk(5), 'download')$$, '55000');
select t.expect_error('draft book cannot be bought', $$select public.quote_book_payment(t.bk(4), 'read_online')$$, 'P0002');
select t.expect_error('other department book cannot be bought', $$select public.quote_book_payment(t.bk(3), 'read_online')$$, 'P0002');
select t.expect_error('unknown book id rejected', $$select public.quote_book_payment('99999999-9999-9999-9999-999999999999', 'read_online')$$, 'P0002');
select t.expect_error('invalid purchase type rejected', $$select public.quote_book_payment(t.bk(1), 'both')$$, '22023');
select t.ok('all-departments book download is quotable: 700 + 10.67', (select (q->>'fee')::numeric = 10.67 from (select public.quote_book_payment(t.bk(2), 'download') q) s));
select t.expect_error('student cannot create a payment through the server function', $$select public.create_payment_intent(t.a(), t.bk(1), 'read_online')$$, '42501');
select t.expect_error('student cannot insert a purchase', $$insert into public.book_purchases (student_id, book_id, purchase_type, amount, price_amount, payment_status, verification_status) values (t.a(), t.bk(1), 'read_online', 0, 0, 'successful', 'verified')$$, '42501');
select t.expect_error('student cannot grant themselves access', $$insert into public.book_access (student_id, book_id, access_type, source) values (t.a(), t.bk(1), 'download', 'purchase')$$, '42501');
select t.expect_error('student cannot record a verified payment', $$select public.record_verified_payment('X','success',1,'NGN',0,null,now(),'card','verify')$$, '42501');
select t.expect_error('student cannot change settings', $$select public.admin_update_payment_settings('owner',0.015,100,2500,2000,true,true)$$, '42501');
select t.ok('student sees 0 payment settings rows (RLS)', (select count(*) = 0 from public.payment_settings));
select t.expect_error('student cannot use admin payment list', $$select public.admin_payments_search()$$, '42501');
select t.expect_error('student cannot use admin payment stats', $$select public.admin_payment_stats()$$, '42501');
select t.expect_error('student cannot request a refund', $$select public.admin_request_refund(gen_random_uuid(), 10, 'x')$$, '42501');
select t.act_as(t.f());
select t.expect_error('deactivated student cannot quote', $$select public.quote_book_payment(t.bk(1), 'read_online')$$, '42501');

-- ===== administrator turns payments on (audited) =====
select t.act_as(t.adm());
select t.ok('admin can read settings', (select count(*) = 1 from public.payment_settings));
select t.expect_error('invalid fee mode rejected', $$select public.admin_update_payment_settings('both',0.015,100,2500,2000,true,false)$$, '23514');
select t.expect_error('absurd fee percent rejected', $$select public.admin_update_payment_settings('customer',0.5,100,2500,2000,true,false)$$, '23514');
select t.ok('admin enables payments (customer pays)', (select (x.s).payments_enabled and (x.s).fee_mode = 'customer' and not (x.s).live_mode_approved from (select public.admin_update_payment_settings('customer',0.015,100,2500,2000,true,false) s) x));
select t.ok('settings change is in the audit log', (select count(*) = 1 from public.payment_audit_log where action = 'settings_updated' and actor_role = 'admin'));

-- ===== initialization (server side) =====
select t.act_service();
insert into t.refs select 'A_read', public.create_payment_intent(t.a(), t.bk(1), 'read_online') ->> 'reference';
select t.ok('pending record created with price/fee/total from the database', (select p.price_amount = 500 and p.fee_amount = 7.63 and p.amount = 507.63 and p.payment_status = 'pending' and p.verification_status = 'unverified' and p.access_status = 'pending' and p.fee_mode = 'customer' and p.transaction_reference like 'NPA-%' from public.book_purchases p where transaction_reference = t.ref('A_read')));
select t.ok('reference is long (>= 30 chars)', (select char_length(t.ref('A_read')) >= 30));
select public.attach_payment_gateway(t.ref('A_read'), 'ac_test', 'https://checkout.paystack.com/ac_test');
select t.ok('second initialize re-uses the same pending payment (no duplicate)', (select (r->>'reused')::boolean and r->>'reference' = t.ref('A_read') and (r->>'total_kobo')::bigint = 50763 from (select public.create_payment_intent(t.a(), t.bk(1), 'read_online') r) s));
select t.ok('only one pending row for that student/book/type', (select count(*) = 1 from public.book_purchases where student_id = t.a() and book_id = t.bk(1) and purchase_type = 'read_online' and payment_status = 'pending'));
select t.expect_error('invalid book id rejected by server function', $$select public.create_payment_intent(t.a(), gen_random_uuid(), 'read_online')$$, 'P0002');
select t.expect_error('server function re-checks department (B cannot buy GN book)', $$select public.create_payment_intent(t.b(), t.bk(1), 'read_online')$$, 'P0002');
select t.expect_error('server function re-checks free product', $$select public.create_payment_intent(t.a(), t.bk(7), 'download')$$, '22023');
select t.expect_error('unknown student id rejected', $$select public.create_payment_intent(gen_random_uuid(), t.bk(1), 'read_online')$$, '42501');
select t.expect_error('deactivated student rejected', $$select public.create_payment_intent(t.f(), t.bk(1), 'read_online')$$, '42501');
select t.expect_error('direct duplicate pending row blocked by the database', $$insert into public.book_purchases (student_id, book_id, purchase_type, amount, price_amount, transaction_reference) values (t.a(), t.bk(1), 'read_online', 1, 1, 'DUPLICATE-PENDING')$$, '23505');

select t.expect_error('a LIVE Paystack key is refused until the owner approves live mode', $$select public.create_payment_intent(t.a(), t.bk(2), 'download', true)$$, '55000');
select t.ok('payment_for_student returns own payment', (select j->>'payment_status' = 'pending' from (select public.payment_for_student(t.ref('A_read'), t.a()) j) s));
select t.expect_error('payment_for_student refuses another student''s reference', $$select public.payment_for_student(t.ref('A_read'), t.b())$$, 'P0002');

-- ===== verification: tampering and fake success =====
select t.ok('NO access exists before verified payment', (select count(*) = 0 from public.book_access where student_id = t.a()));
select t.expect_error('unknown reference rejected', $$select public.record_verified_payment('NPA-DOESNOTEXIST','success',50763,'NGN',0,'a@test.local',now(),'card','verify')$$, 'P0002');
select t.ok('wrong amount (50000 kobo) -> mismatch', (select r->>'result' = 'mismatch' from (select public.record_verified_payment(t.ref('A_read'),'success',50000,'NGN',700,'a@test.local',now(),'card','verify') r) s));
select t.ok('wrong currency -> mismatch', (select r->>'result' = 'mismatch' from (select public.record_verified_payment(t.ref('A_read'),'success',50763,'USD',700,'a@test.local',now(),'card','verify') r) s));
select t.ok('wrong customer email -> mismatch', (select r->>'result' = 'mismatch' from (select public.record_verified_payment(t.ref('A_read'),'success',50763,'NGN',700,'someone@else.com',now(),'card','verify') r) s));
select t.ok('after 3 mismatches: still pending, flagged mismatch, NO access', t.st('A_read') = 'pending/mismatch' and (select count(*) = 0 from public.book_access where student_id = t.a()));
select t.ok('gateway status "ongoing" does not grant access', (select r->>'result' = 'pending' from (select public.record_verified_payment(t.ref('A_read'),'ongoing',50763,'NGN',0,'a@test.local',null,null,'verify') r) s) and not exists (select 1 from public.book_access where student_id = t.a()));
select t.ok('correct verified payment -> granted', (select r->>'result' = 'granted' and r->>'purchase_type' = 'read_online' from (select public.record_verified_payment(t.ref('A_read'),'success',50763,'NGN',763,'A@Test.Local','2026-12-17T10:00:00Z','card','verify') r) s));
select t.ok('purchase is successful + verified + granted, Paystack fee recorded (7.63)', (select payment_status = 'successful' and verification_status = 'verified' and access_status = 'granted' and gateway_fee_actual = 7.63 and paid_at is not null and failure_reason is null from public.book_purchases where transaction_reference = t.ref('A_read')));
select t.ok('READ ONLINE entitlement only (no download row)', (select count(*) = 1 and bool_and(access_type = 'read_online' and status = 'active' and source = 'purchase') from public.book_access where student_id = t.a() and book_id = t.bk(1)));
select t.ok('duplicate confirmation (webhook after verify) is idempotent', (select r->>'result' = 'already_processed' from (select public.record_verified_payment(t.ref('A_read'),'success',50763,'NGN',763,'a@test.local',now(),'card','webhook') r) s));
select t.ok('still exactly one successful purchase and one access row', (select count(*) = 1 from public.book_purchases where student_id = t.a() and payment_status = 'successful') and (select count(*) = 1 from public.book_access where student_id = t.a()));
select t.ok('a late "failed" report cannot undo a successful payment', (select r->>'result' = 'already_processed' from (select public.record_verified_payment(t.ref('A_read'),'failed',50763,'NGN',0,'a@test.local',now(),'card','webhook') r) s) and t.st('A_read') = 'successful/verified');

select t.act_as(t.a());
select t.ok('A can read book 1 now', public.book_access_allowed(t.bk(1), 'read_online'));
select t.ok('A can NOT download book 1 (read purchase does not grant download)', not public.book_access_allowed(t.bk(1), 'download'));
select t.ok('PDF file paths: read.pdf allowed, download.pdf blocked', public.can_access_book_file(t.bk(1)::text || '/read.pdf') and not public.can_access_book_file(t.bk(1)::text || '/download.pdf'));
select t.expect_error('A cannot buy Read Online twice', $$select public.quote_book_payment(t.bk(1), 'read_online')$$, '23505');
select t.ok('A can still quote the Download product', (select (q->>'total')::numeric = 1015.24 from (select public.quote_book_payment(t.bk(1), 'download') q) s));

-- ===== failed payment, then a new attempt that succeeds (Download) =====
select t.act_service();
insert into t.refs select 'A_dl_1', public.create_payment_intent(t.a(), t.bk(1), 'download') ->> 'reference';
select t.ok('download total = 1015.24 on a price of 1000', (select amount = 1015.24 and price_amount = 1000 from public.book_purchases where transaction_reference = t.ref('A_dl_1')));
select t.ok('gateway "failed" -> payment failed, no access', (select r->>'result' = 'failed' from (select public.record_verified_payment(t.ref('A_dl_1'),'failed',101524,'NGN',0,'a@test.local',null,'card','verify') r) s) and t.st('A_dl_1') = 'failed/unverified' and not exists (select 1 from public.book_access where student_id = t.a() and access_type = 'download'));
insert into t.refs select 'A_dl_2', public.create_payment_intent(t.a(), t.bk(1), 'download') ->> 'reference';
select t.ok('a new attempt gets a NEW reference', t.ref('A_dl_1') <> t.ref('A_dl_2'));
select t.ok('download verified -> granted', (select r->>'result' = 'granted' from (select public.record_verified_payment(t.ref('A_dl_2'),'success',101524,'NGN',1524,'a@test.local',now(),'bank_transfer','webhook') r) s));
select t.ok('A now has two INDEPENDENT entitlements (read + download) from two purchases', (select count(*) = 2 and count(distinct access_type) = 2 and count(distinct purchase_id) = 2 from public.book_access where student_id = t.a() and book_id = t.bk(1)));
insert into t.refs select 'A_dl_x', public.create_payment_intent(t.a(), t.bk(2), 'download') ->> 'reference';
select public.mark_payment_init_failed(t.ref('A_dl_x'), 'paystack_down');
select t.ok('Paystack initialisation failure recorded as failed', t.st('A_dl_x') = 'failed/unverified');
select public.mark_payment_init_failed(t.ref('A_dl_2'), 'late');
select t.ok('mark_payment_init_failed never touches a successful payment', t.st('A_dl_2') = 'successful/verified');

-- ===== owner-pays mode =====
select t.act_as(t.adm());
select t.ok('admin switches to owner-pays', (select (x.s).fee_mode = 'owner' from (select public.admin_update_payment_settings('owner',0.015,100,2500,2000,true,false) s) x));
select t.act_as(t.b());
select t.ok('owner-pays quote: total = price, fee 0', (select (q->>'total')::numeric = 700 and (q->>'fee')::numeric = 0 and q->>'fee_mode' = 'owner' from (select public.quote_book_payment(t.bk(3), 'read_online') q) s));
select t.act_service();
insert into t.refs select 'B_read', public.create_payment_intent(t.b(), t.bk(3), 'read_online') ->> 'reference';
select t.ok('owner-pays: charged amount = price only', (select amount = 700 and fee_amount = 0 and fee_mode = 'owner' from public.book_purchases where transaction_reference = t.ref('B_read')));
select t.ok('B read verified (70000 kobo)', (select r->>'result' = 'granted' from (select public.record_verified_payment(t.ref('B_read'),'success',70000,'NGN',null,'b@test.local',now(),'card','verify') r) s));
insert into t.refs select 'B_dl', public.create_payment_intent(t.b(), t.bk(3), 'download') ->> 'reference';
select t.ok('gateway abandoned -> abandoned, no access', (select r->>'result' = 'abandoned' from (select public.record_verified_payment(t.ref('B_dl'),'abandoned',70000,'NGN',null,'b@test.local',null,null,'verify') r) s) and t.st('B_dl') = 'abandoned/unverified' and not exists (select 1 from public.book_access where student_id = t.b() and access_type = 'download'));
select t.ok('late successful payment after abandoned still verifies (Paystack is the source of truth)', (select r->>'result' = 'granted' from (select public.record_verified_payment(t.ref('B_dl'),'success',70000,'NGN',null,'b@test.local',now(),'card','verify') r) s));
select t.act_as(t.adm());
select t.ok('admin switches back to customer-pays', (select (x.s).fee_mode = 'customer' from (select public.admin_update_payment_settings('customer',0.015,100,2500,2000,true,false) s) x));

-- ===== abandoned sweep =====
select t.act_service();
insert into t.refs select 'C_dl', public.create_payment_intent(t.c(), t.bk(2), 'download') ->> 'reference';
select t.act_super();
update public.book_purchases set created_at = now() - interval '3 hours' where transaction_reference = t.ref('C_dl');
select t.act_as(t.c());
select t.ok('stale pending payment shows as abandoned in My Payments', (select (j->0->>'payment_status') = 'abandoned' from (select public.my_payments() j) s));

-- ===== immutability guards =====
select t.act_super();
select t.expect_error('amount cannot be changed after creation', $$update public.book_purchases set amount = 1, price_amount = 1 where transaction_reference = t.ref('A_read')$$, '55000');
select t.expect_error('a successful payment cannot go back to pending', $$update public.book_purchases set payment_status = 'pending' where transaction_reference = t.ref('A_read')$$, '55000');
select t.expect_error('database refuses "successful" without verification', $$update public.book_purchases set payment_status = 'successful' where transaction_reference = t.ref('C_dl')$$, '23514');
select t.expect_error('total must equal price + fee', $$insert into public.book_purchases (student_id, book_id, purchase_type, amount, price_amount, fee_amount) values (t.c(), t.bk(2), 'download', 10, 5, 1)$$, '23514');

-- ===== privacy: students only see their own payments =====
select t.act_as(t.a());
select t.ok('A sees only own purchases (4 rows)', (select count(*) = 4 and bool_and(student_id = t.a()) from public.book_purchases));
select t.ok('A my_payments lists only own rows', (select jsonb_array_length(j) = 4 and not (j::text like '%' || t.ref('B_read') || '%') from (select public.my_payments() j) s));
select t.ok('my_payments exposes status, amounts, reference, access status', (select (j->0) ?& array['reference','title','purchase_type','price','fee','amount','currency','payment_status','access_status','created_at','paid_at'] from (select public.my_payments() j) s));
select t.ok('A cannot see refunds, events or audit log', (select count(*) = 0 from public.refunds) and (select count(*) = 0 from public.payment_events) and (select count(*) = 0 from public.payment_audit_log));
select t.act_as(t.b());
select t.ok('B sees only own purchases', (select count(*) = 2 and bool_and(student_id = t.b()) from public.book_purchases));
select t.ok('B my_payments does not leak A references', (select not (j::text like '%' || t.ref('A_read') || '%') from (select public.my_payments() j) s));

-- ===== administrator payment management =====
select t.act_as(t.adm());
select t.ok('admin search: all payments (7)', (select (r->>'total')::int = 7 from (select public.admin_payments_search() r) s));
select t.ok('admin search by student name', (select (r->>'total')::int = 4 from (select public.admin_payments_search('Alpha') r) s));
select t.ok('admin search by reference', (select (r->>'total')::int = 1 and r->'rows'->0->>'student_name' = 'Student Alpha' from (select public.admin_payments_search(t.ref('A_read')) r) s));
select t.ok('admin filter by status successful (4)', (select (r->>'total')::int = 4 from (select public.admin_payments_search(null, 'successful') r) s));
select t.ok('admin filter by status failed (2)', (select (r->>'total')::int = 2 from (select public.admin_payments_search(null, 'failed') r) s));
select t.ok('admin filter by date: future range -> 0', (select (r->>'total')::int = 0 from (select public.admin_payments_search(null, null, current_date + 5, current_date + 9) r) s));
select t.ok('admin filter by date: range around today -> all 7', (select (r->>'total')::int = 7 from (select public.admin_payments_search(null, null, current_date - 1, current_date + 1) r) s));
select t.ok('search treats % as a literal, not a wildcard', (select (r->>'total')::int = 0 from (select public.admin_payments_search('%') r) s));
select t.ok('admin rows show product, type, amounts, verification', (select r->'rows'->0 ?& array['title','purchase_type','price','fee','amount','verification_status','gateway_fee_actual','payment_status'] from (select public.admin_payments_search(t.ref('A_dl_2')) r) s));
select t.ok('admin payment detail has audit trail + events + refunds', (select d ?& array['audit','events','refunds'] and jsonb_array_length(d->'audit') >= 2 from (select public.admin_payment_detail((select id from public.book_purchases where transaction_reference = t.ref('A_read'))) d) s));
select t.ok('admin has no way to mark a payment successful (no UPDATE grant, no such function)', (select count(*) = 0 from pg_proc where pronamespace = 'public'::regnamespace and proname ~ 'mark.*(paid|success)|set_payment') and not has_table_privilege('authenticated', 'public.book_purchases', 'update'));
select t.expect_error('admin cannot update a purchase directly', $$update public.book_purchases set payment_status = 'successful', verification_status = 'verified' where transaction_reference = t.ref('C_dl')$$, '42501');

-- ===== refunds (manual through the Paystack Dashboard; recorded here) =====
select t.expect_error('refund bigger than payment rejected', $$select public.admin_request_refund((select id from public.book_purchases where transaction_reference = t.ref('A_read')), 600, 'too much')$$, '22023');
select t.expect_error('refund of non-successful payment rejected', $$select public.admin_request_refund((select id from public.book_purchases where transaction_reference = t.ref('A_dl_1')), 10, 'x')$$, '55000');
select t.expect_error('refund amount must be positive', $$select public.admin_request_refund((select id from public.book_purchases where transaction_reference = t.ref('A_read')), 0, 'x')$$, '22023');
insert into t.refs select 'R1', (public.admin_request_refund((select id from public.book_purchases where transaction_reference = t.ref('A_read')), 100, 'Student request')).id::text;
select t.ok('refund request recorded as requested with original reference', (select status = 'requested' and amount = 100 and transaction_reference = t.ref('A_read') and requested_by = t.adm() from public.refunds where id = t.ref('R1')::uuid));
select t.ok('requesting a refund does NOT revoke access yet', exists (select 1 from public.book_access where student_id = t.a() and book_id = t.bk(1) and access_type = 'read_online' and status = 'active'));
select t.expect_error('cannot complete a refund without the Paystack refund reference', $$select public.admin_update_refund(t.ref('R1')::uuid, 'completed', 'done', '')$$, '22023');
select t.ok('mark processing', (select (x).status = 'processing' from (select public.admin_update_refund(t.ref('R1')::uuid, 'processing', 'sent to Paystack', null) x) s));
select t.ok('mark completed with reference', (select (x).status = 'completed' from (select public.admin_update_refund(t.ref('R1')::uuid, 'completed', 'refunded in dashboard', 'RFD-1001') x) s));
select t.ok('partial refund (100 < price 500) keeps access and status successful', (select refunded_amount = 100 and payment_status = 'successful' and access_status = 'granted' from public.book_purchases where transaction_reference = t.ref('A_read')));
select t.expect_error('a completed refund is closed', $$select public.admin_update_refund(t.ref('R1')::uuid, 'failed', null, null)$$, '55000');
select t.expect_error('total refunds cannot exceed the payment (100 + 408 > 507.63)', $$select public.admin_request_refund((select id from public.book_purchases where transaction_reference = t.ref('A_read')), 408, 'x')$$, '22023');
insert into t.refs select 'R2', (public.admin_request_refund((select id from public.book_purchases where transaction_reference = t.ref('A_read')), 400, 'Rest of the book price')).id::text;
select public.admin_update_refund(t.ref('R2')::uuid, 'completed', 'refunded in dashboard', 'RFD-1002');
select t.ok('full book price refunded -> purchase refunded, access revoked', (select payment_status = 'refunded' and access_status = 'revoked' and refunded_amount = 500 from public.book_purchases where transaction_reference = t.ref('A_read'))
  and (select status = 'revoked' from public.book_access where student_id = t.a() and book_id = t.bk(1) and access_type = 'read_online'));
select t.ok('revocation affects the refunded product only: download access of the other purchase is intact', exists (select 1 from public.book_access where student_id = t.a() and book_id = t.bk(1) and access_type = 'download' and status = 'active'));
select t.act_as(t.a());
select t.ok('A can no longer read book 1, can still download it', not public.book_access_allowed(t.bk(1), 'read_online') and public.book_access_allowed(t.bk(1), 'download'));
select t.ok('A sees the refunded status and refunded amount', (select count(*) = 1 from (select jsonb_array_elements(public.my_payments()) e) s where e->>'payment_status' = 'refunded' and (e->>'refunded_amount')::numeric = 500));
select t.act_as(t.adm());
select t.ok('refund history in payment detail (2 refunds)', (select jsonb_array_length(d->'refunds') = 2 from (select public.admin_payment_detail((select id from public.book_purchases where transaction_reference = t.ref('A_read'))) d) s));
insert into t.refs select 'R3', (public.admin_request_refund((select id from public.book_purchases where transaction_reference = t.ref('A_dl_2')), 50, 'Open request')).id::text;
select t.ok('rejecting a request leaves the payment untouched', (select (x).status = 'rejected' from (select public.admin_update_refund(t.ref('R3')::uuid, 'rejected', 'not eligible', null) x) s) and t.st('A_dl_2') = 'successful/verified');
insert into t.refs select 'R4', (public.admin_request_refund((select id from public.book_purchases where transaction_reference = t.ref('A_dl_2')), 50, 'Open request 2')).id::text;

-- refund reported by the signed Paystack webhook (made directly in the dashboard, never recorded here)
select t.act_service();
select t.ok('refund webhook for unknown reference ignored safely', (select r->>'result' = 'unknown_reference' from (select public.apply_refund_event('NOPE','processed',100,'RF') r) s));
select t.ok('refund webhook for non-paid payment refused', (select r->>'result' = 'not_refundable' from (select public.apply_refund_event(t.ref('A_dl_1'),'processed',100,'RF') r) s));
select t.ok('refund webhook larger than payment refused', (select r->>'result' = 'amount_rejected' from (select public.apply_refund_event(t.ref('B_read'),'processed',9999900,'RF') r) s));
select t.ok('refund webhook records a refund', (select r->>'result' = 'refund_recorded' from (select public.apply_refund_event(t.ref('B_read'),'processed',70000,'RFD-WH-1') r) s));
select t.ok('webhook refund is completed (source paystack_webhook) and access revoked', (select payment_status = 'refunded' and access_status = 'revoked' from public.book_purchases where transaction_reference = t.ref('B_read'))
  and (select source = 'paystack_webhook' and status = 'completed' from public.refunds where transaction_reference = t.ref('B_read')));
select t.ok('B download purchase unaffected by B read refund', t.st('B_dl') = 'successful/verified' and exists (select 1 from public.book_access where student_id = t.b() and book_id = t.bk(3) and access_type = 'download' and status = 'active'));
select t.ok('refund webhook "failed" is accepted', (select r->>'result' = 'refund_failed_recorded' from (select public.apply_refund_event(t.ref('A_dl_2'),'failed',5000,'RFD-X') r) s));
select t.ok('...and marks the open refund request failed', (select status = 'failed' from public.refunds where id = t.ref('R4')::uuid));

-- ===== webhook idempotency =====
select t.ok('first claim of an event processes it', public.claim_payment_event('charge.success:1:REF1', 'charge.success', 'REF1', '{"x":1}'));
select t.ok('duplicate delivery of the same event is NOT processed again', not public.claim_payment_event('charge.success:1:REF1', 'charge.success', 'REF1', '{"x":1}'));
select public.finish_payment_event('charge.success:1:REF1', 'processed', null);
select t.ok('after processing, duplicates are still refused', not public.claim_payment_event('charge.success:1:REF1', 'charge.success', 'REF1', '{}'));
select t.ok('event processing result recorded', (select result = 'processed' and processed_at is not null and attempts = 1 from public.payment_events where event_key = 'charge.success:1:REF1'));
select t.ok('claim a second event; it errors', public.claim_payment_event('charge.success:2:REF2', 'charge.success', 'REF2', '{}'));
select public.finish_payment_event('charge.success:2:REF2', 'error', 'paystack_unreachable');
select t.ok('an errored event is claimed again on the next delivery', public.claim_payment_event('charge.success:2:REF2', 'charge.success', 'REF2', '{}'));
select t.ok('...and the attempt counter is 2', (select attempts = 2 from public.payment_events where event_key = 'charge.success:2:REF2'));
select t.ok('a recently claimed (still processing) event is not claimed concurrently', not public.claim_payment_event('charge.success:2:REF2', 'charge.success', 'REF2', '{}'));
select t.act_as(t.adm());
select t.ok('admin can read webhook events', (select count(*) >= 2 from public.payment_events));

-- ===== statistics (real, verified records only) =====
select t.ok('stats: counts by status', (select (s->>'successful')::int = 2 and (s->>'failed')::int = 2 and (s->>'abandoned')::int = 1 and (s->>'refunded')::int = 2 and (s->>'pending')::int = 0 and (s->>'mismatch')::int = 0 from (select public.admin_payment_stats() s) x));
select t.ok('stats: collected total = verified payments (507.63+1015.24+700+700)', (select (s->>'collected_total')::numeric = 2922.87 from (select public.admin_payment_stats() s) x));
select t.ok('stats: book revenue = prices only (500+1000+700+700)', (select (s->>'book_revenue')::numeric = 2900 from (select public.admin_payment_stats() s) x));
select t.ok('stats: fees charged to students (7.63 + 15.24)', (select (s->>'fees_charged_to_students')::numeric = 22.87 from (select public.admin_payment_stats() s) x));
select t.ok('stats: Paystack fees reported (7.63 + 15.24; unreported excluded)', (select (s->>'paystack_fees_reported')::numeric = 22.87 from (select public.admin_payment_stats() s) x));
select t.ok('stats: refunded total from completed refunds (100+400+700)', (select (s->>'refunded_total')::numeric = 1200 from (select public.admin_payment_stats() s) x));
select t.ok('stats: no open refund requests', (select (s->>'refund_requests_open')::int = 0 from (select public.admin_payment_stats() s) x));
select t.ok('Phase 4 book stats count verified successful purchases (2)', (select (s->>'paid_purchases')::int = 2 from (select public.admin_book_stats() s) x));

-- ===== audit trail =====
select t.ok('audit log covers initiated, verified, duplicate, mismatch, failed, refund and settings events',
  (select count(distinct action) >= 9 from public.payment_audit_log where action in ('payment_initiated','payment_verified','duplicate_confirmation','verification_mismatch','payment_failed','refund_requested','refund_completed','refund_rejected','settings_updated','payment_init_failed')));
select t.ok('audit details contain no card or secret data', (select bool_and(details::text !~* '(authorization|card|secret|sk_)') from public.payment_audit_log));

-- ===== earlier phases still intact =====
select t.act_as(t.a());
select t.ok('Phase 4: A still sees published books of own department + ALL DEPARTMENTS', (select array_agg(title order by title) = array['All free read, paid dl','GN download only','GN fully free','GN paid both','GN read only'] from public.books));
select t.ok('Phase 4: free book still readable without payment', public.book_access_allowed(t.bk(7), 'read_online') and public.book_access_allowed(t.bk(7), 'download'));
select t.ok('Phase 4: unpaid paid book still blocked', not public.book_access_allowed(t.bk(5), 'read_online'));
select t.ok('Phase 2: student is not an admin', not public.is_admin());

reset role;
select n, case when passed then 'PASS' else 'FAIL' end as result, name, detail from t.results order by n;
select count(*) filter (where passed) as passed, count(*) filter (where not passed) as failed, count(*) as total from t.results;
