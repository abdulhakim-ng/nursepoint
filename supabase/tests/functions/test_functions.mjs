// Tests the Paystack Edge Function handlers end to end against:
//   * a real local PostgreSQL with the real migrations 0001-0012 (+ a test-only stub of Supabase auth/storage; NOT Supabase)
//   * a FAKE in-memory Paystack (NOT Paystack test mode, NOT live mode)
// Nothing here talks to Supabase or Paystack over the network.
import { execFileSync } from 'node:child_process';
import { writeFileSync } from 'node:fs';
import { handleInitialize, handleVerify, handleWebhook } from '../../functions/_shared/handlers.ts';
import { hmacSha512Hex } from '../../functions/_shared/paystack.ts';

const SECRET = 'sk_test_' + 'abcdef0123456789ABCDEF'.repeat(2);
const LIVE_SECRET = 'sk_live_' + 'zyxwvu9876543210ZYXWVU'.repeat(2);
const A = 'a0000000-0000-0000-0000-00000000000a', B = 'b0000000-0000-0000-0000-00000000000b', C = 'c0000000-0000-0000-0000-00000000000c';
const bk = (n) => '20000000-0000-0000-0000-00000000000' + n;
const USERS = { 'jwt-a': { id: A, email: 'a@test.local' }, 'jwt-b': { id: B, email: 'b@test.local' }, 'jwt-c': { id: C, email: 'c@test.local' } };

// ---- database access ---------------------------------------------------------------------------------------------
function psql(q) { return execFileSync('psql', ['-qAtX', '-v', 'ON_ERROR_STOP=1', '-c', q], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] }).trim(); }
const sql = (q) => psql(q);
const lit = (v) => v === null || v === undefined ? 'null' : typeof v === 'number' ? String(v) : typeof v === 'boolean' ? String(v)
  : typeof v === 'object' ? `'${JSON.stringify(v).replace(/'/g, "''")}'::jsonb` : `'${String(v).replace(/'/g, "''")}'`;
const VOID = new Set(['attach_payment_gateway', 'mark_payment_init_failed', 'finish_payment_event']);
async function rpc(name, args) {
  const named = Object.entries(args).map(([k, v]) => `${k} => ${lit(v)}`).join(', ');
  const call = `public.${name}(${named})`;
  try {
    const out = psql(`set role service_role; ${VOID.has(name) ? `select ${call}` : `select to_jsonb(${call})`}`);
    return { data: VOID.has(name) ? null : JSON.parse(out), error: null };
  } catch (e) {
    const m = /ERROR:\s+(.*)/.exec(String(e.stderr || e.message));
    return { data: null, error: { message: m ? m[1] : 'db_error' } };
  }
}

// ---- fake Paystack -----------------------------------------------------------------------------------------------
function makePaystack() {
  const tx = new Map(); const st = { calls: [], failInit: false, unreachable: false, key: SECRET };
  st.tx = tx;
  st.fetch = async (url, init) => {
    const u = new URL(url); const method = init.method; const auth = init.headers.Authorization;
    st.calls.push({ path: u.pathname, method, auth, body: init.body ? JSON.parse(init.body) : null });
    const res = (status, obj) => new Response(JSON.stringify(obj), { status, headers: { 'Content-Type': 'application/json' } });
    if (auth !== 'Bearer ' + st.key) return res(401, { status: false, message: 'Invalid key' });
    if (u.pathname === '/transaction/initialize' && method === 'POST') {
      if (st.failInit) return res(500, { status: false, message: 'server error' });
      const b = JSON.parse(init.body); const code = 'ac_' + Math.random().toString(36).slice(2, 12);
      tx.set(b.reference, { status: 'abandoned', reference: b.reference, amount: b.amount, currency: b.currency, email: b.email, fees: null, channel: null, paid_at: null, callback_url: b.callback_url, metadata: b.metadata });
      return res(200, { status: true, data: { authorization_url: 'https://checkout.paystack.com/' + code, access_code: code, reference: b.reference } });
    }
    if (u.pathname.startsWith('/transaction/verify/') && method === 'GET') {
      if (st.unreachable) throw new TypeError('network down');
      const ref = decodeURIComponent(u.pathname.split('/').pop()); const t = tx.get(ref);
      if (!t) return res(404, { status: false, message: 'Transaction reference not found' });
      return res(200, { status: true, data: { status: t.status, reference: t.reference, amount: t.amount, currency: t.currency, fees: t.fees, paid_at: t.paid_at, channel: t.channel, customer: { email: t.email } } });
    }
    return res(404, { status: false });
  };
  st.pay = (ref, o = {}) => { const t = tx.get(ref); Object.assign(t, { status: 'success', fees: 763, channel: 'card', paid_at: new Date().toISOString() }, o); };
  return st;
}
const paystack = makePaystack();
let env = { PAYSTACK_SECRET_KEY: SECRET, SITE_URL: 'https://abdulhakim-ng.github.io/nursepoint' };
const deps = { env: { get: (k) => env[k] }, fetch: paystack.fetch, getUser: async (jwt) => USERS[jwt] ?? null, rpc };

// ---- helpers -------------------------------------------------------------------------------------------------------
const call = async (handler, { method = 'POST', jwt, body, headers = {}, raw } = {}) => {
  const h = { ...headers }; if (jwt) h.authorization = 'Bearer ' + jwt;
  const r = await handler(new Request('https://fn.test/', { method, headers: h, body: method === 'GET' || method === 'OPTIONS' ? undefined : (raw ?? JSON.stringify(body ?? {})) }), deps);
  const text = await r.text(); let j = null; try { j = JSON.parse(text); } catch { /* none */ }
  return { status: r.status, json: j, text, headers: r.headers };
};
const init = (jwt, book, type, extra = {}) => call(handleInitialize, { jwt, body: { book_id: book, purchase_type: type, ...extra } });
const verify = (jwt, reference) => call(handleVerify, { jwt, body: { reference } });
const webhook = async (event, { secret = SECRET, tamper = false, sig } = {}) => {
  const raw = JSON.stringify(event); const signature = sig !== undefined ? sig : await hmacSha512Hex(secret, raw);
  return call(handleWebhook, { raw: tamper ? raw.replace('success', 'sucess_') : raw, headers: signature === null ? {} : { 'x-paystack-signature': signature } });
};
const row = (ref) => sql(`select payment_status || '/' || verification_status || '/' || access_status from public.book_purchases where transaction_reference = '${ref}'`);
const accessRows = (student, book) => sql(`select coalesce(string_agg(access_type || ':' || status, ',' order by access_type), '') from public.book_access where student_id = '${student}' and book_id = '${book}'`);
const count = (q) => Number(sql(q));
const results = [];
const check = (name, cond, detail = '') => { results.push({ name, ok: !!cond, detail: cond ? '' : String(detail) }); };
const initCalls = () => paystack.calls.filter((c) => c.path === '/transaction/initialize').length;

// ==================================================================================================================
// 1. Initialization
// ==================================================================================================================
let r = await call(handleInitialize, { body: { book_id: bk(1), purchase_type: 'read_online' } });
check('init: no Authorization header -> 401', r.status === 401, r.text);
r = await init('jwt-bad', bk(1), 'read_online'); check('init: invalid session token -> 401', r.status === 401, r.text);
r = await call(handleInitialize, { method: 'GET', jwt: 'jwt-a' }); check('init: GET -> 405', r.status === 405);
r = await call(handleInitialize, { method: 'OPTIONS', headers: { origin: 'https://abdulhakim-ng.github.io' } });
check('init: CORS preflight allowed for the GitHub Pages origin', r.status === 204 && r.headers.get('access-control-allow-origin') === 'https://abdulhakim-ng.github.io');
r = await call(handleInitialize, { method: 'OPTIONS', headers: { origin: 'https://evil.example' } });
check('init: CORS not granted to other origins', !r.headers.get('access-control-allow-origin'));
r = await init('jwt-a', 'not-a-uuid', 'read_online'); check('init: invalid book id -> 400', r.status === 400, r.text);
r = await init('jwt-a', bk(1), 'both'); check('init: invalid purchase type -> 400', r.status === 400, r.text);
r = await call(handleInitialize, { jwt: 'jwt-a', raw: '{broken' }); check('init: malformed JSON -> 400', r.status === 400);

env = { ...env, PAYSTACK_SECRET_KEY: undefined };
r = await init('jwt-a', bk(1), 'read_online'); check('init: missing secret key -> 503 and nothing recorded', r.status === 503 && count(`select count(*) from public.book_purchases`) === 0, r.text);
env = { ...env, PAYSTACK_SECRET_KEY: 'not-a-paystack-key' };
r = await init('jwt-a', bk(1), 'read_online'); check('init: malformed secret key -> 503', r.status === 503);
env = { ...env, PAYSTACK_SECRET_KEY: SECRET };

sql(`update public.payment_settings set payments_enabled = false`);
r = await init('jwt-a', bk(1), 'read_online'); check('init: payments switched off by the owner -> 503', r.status === 503 && /not open/i.test(r.json.message), r.text);
sql(`update public.payment_settings set payments_enabled = true`);

// live key guard (student C, book 2 download 700)
env = { ...env, PAYSTACK_SECRET_KEY: LIVE_SECRET }; paystack.key = LIVE_SECRET;
r = await init('jwt-c', bk(2), 'download'); check('init: LIVE key refused while live mode is not approved -> 403, nothing sent to Paystack', r.status === 403 && count(`select count(*) from public.book_purchases`) === 0 && initCalls() === 0, r.text);
sql(`update public.payment_settings set live_mode_approved = true`);
r = await init('jwt-c', bk(2), 'download'); check('init: LIVE key accepted once the owner approved live mode', r.status === 200 && paystack.calls.at(-1).auth === 'Bearer ' + LIVE_SECRET, r.text);
const liveRef = r.json?.reference;
sql(`update public.payment_settings set live_mode_approved = false`);
env = { ...env, PAYSTACK_SECRET_KEY: SECRET }; paystack.key = SECRET;
sql(`update public.book_purchases set payment_status = 'abandoned' where transaction_reference = '${liveRef}'`);   // tidy: this attempt was only for the guard test

// main happy path: hostile extra fields in the body are ignored
const before = initCalls();
r = await init('jwt-a', bk(1), 'read_online', { amount: 1, price: 1, total: 1, email: 'evil@x.com', student_id: B, fee: 0 });
const A_READ = r.json?.reference;
check('init: success returns a Paystack checkout URL and a reference', r.status === 200 && r.json.ok && /^https:\/\/checkout\.paystack\.com\//.test(r.json.authorization_url) && /^NPA-[A-Z0-9]{32}$/.test(A_READ), r.text);
const sent = paystack.calls.filter((c) => c.path === '/transaction/initialize').at(-1);
check('init: amount sent to Paystack is the DATABASE total in kobo (50763), not the browser value', sent.body.amount === 50763, JSON.stringify(sent.body));
check('init: e-mail sent to Paystack is the logged-in student\'s, not the one in the request', sent.body.email === 'a@test.local');
check('init: currency NGN, reference matches, callback URL points to payment-result.html', sent.body.currency === 'NGN' && sent.body.reference === A_READ && sent.body.callback_url === `https://abdulhakim-ng.github.io/nursepoint/payment-result.html?reference=${A_READ}`);
check('init: Paystack was called with the secret key in the Authorization header (server side)', sent.auth === 'Bearer ' + SECRET);
check('init: pending record = price 500 + fee 7.63 = 507.63, owned by the session user (not student_id from body)', sql(`select student_id || '/' || price_amount || '/' || fee_amount || '/' || amount || '/' || payment_status from public.book_purchases where transaction_reference = '${A_READ}'`) === `${A}/500.00/7.63/507.63/pending`);
check('init: no access exists yet', accessRows(A, bk(1)) === '');
check('init: response never contains the secret key', !r.text.includes(SECRET) && !r.text.includes('sk_'));
r = await init('jwt-a', bk(1), 'read_online');
check('init: second click re-uses the same pending payment (no duplicate, no second Paystack call)', r.status === 200 && r.json.reused === true && r.json.reference === A_READ && initCalls() === before + 1, r.text);
check('init: only one pending row for that item', count(`select count(*) from public.book_purchases where student_id='${A}' and book_id='${bk(1)}' and purchase_type='read_online' and payment_status='pending'`) === 1);

r = await init('jwt-b', bk(1), 'read_online'); check('init: student of another department -> 404', r.status === 404, r.text);
r = await init('jwt-a', bk(7), 'download'); check('init: free book -> 409 (no payment)', r.status === 409, r.text);
r = await init('jwt-a', bk(2), 'read_online'); check('init: free Read Online of a paid-download book -> 409', r.status === 409, r.text);
r = await init('jwt-a', bk(4), 'read_online'); check('init: draft book -> 404', r.status === 404, r.text);
r = await init('jwt-a', bk(5), 'download'); check('init: product not offered -> 409', r.status === 409, r.text);
r = await init('jwt-a', '99999999-9999-4999-8999-999999999999', 'read_online'); check('init: unknown book -> 404', r.status === 404, r.text);

paystack.failInit = true;
r = await init('jwt-a', bk(1), 'download'); check('init: Paystack outage -> 502 with a friendly message', r.status === 502 && !r.text.includes(SECRET), r.text);
check('init: the failed attempt is recorded as failed (not left pending)', count(`select count(*) from public.book_purchases where student_id='${A}' and book_id='${bk(1)}' and purchase_type='download' and payment_status='failed'`) === 1);
paystack.failInit = false;

sql(`update public.payment_settings set fee_mode = 'owner'`);
r = await init('jwt-b', bk(3), 'read_online');
const B_READ = r.json?.reference;
check('init (owner pays): amount sent to Paystack = book price only (70000 kobo)', r.status === 200 && paystack.calls.filter((c) => c.path === '/transaction/initialize').at(-1).body.amount === 70000, r.text);
check('init (owner pays): fee recorded as 0', sql(`select fee_amount || '/' || amount from public.book_purchases where transaction_reference = '${B_READ}'`) === '0.00/700.00');
sql(`update public.payment_settings set fee_mode = 'customer'`);

// ==================================================================================================================
// 2. Verification (student returns from Paystack)
// ==================================================================================================================
r = await call(handleVerify, { body: { reference: A_READ } }); check('verify: no session -> 401', r.status === 401);
r = await verify('jwt-a', 'NPA-short'); check('verify: malformed reference -> 400', r.status === 400);
r = await verify('jwt-b', A_READ); check('verify: another student\'s reference -> 404 (no information leak)', r.status === 404 && !r.text.includes('507'), r.text);
r = await verify('jwt-a', 'NPA-' + 'Z'.repeat(32)); check('verify: well-formed but unknown reference -> 404', r.status === 404);

// FAKE SUCCESS REDIRECT: student opens payment-result.html?reference=... without paying
r = await verify('jwt-a', A_READ);
check('verify: fake success redirect (never paid) is rejected: Paystack says abandoned -> no access', r.status === 200 && r.json.result === 'abandoned' && row(A_READ) === 'abandoned/unverified/pending' && accessRows(A, bk(1)) === '', r.text);

// Next attempt: a fresh reference. First an amount-tampering scenario.
r = await init('jwt-a', bk(1), 'read_online'); const A_READ2 = r.json.reference;
check('verify: a new attempt after an abandoned one gets a new reference', A_READ2 !== A_READ);
paystack.pay(A_READ2, { amount: 50000 });
r = await verify('jwt-a', A_READ2);
check('verify: Paystack amount (500.00) lower than expected (507.63) -> mismatch, no access', r.json.result === 'mismatch' && accessRows(A, bk(1)) === '' && row(A_READ2) === 'pending/mismatch/pending', r.text);
paystack.pay(A_READ2, { amount: 50763, currency: 'USD' });
r = await verify('jwt-a', A_READ2); check('verify: wrong currency -> mismatch', r.json.result === 'mismatch' && accessRows(A, bk(1)) === '');
paystack.pay(A_READ2, { amount: 50763, currency: 'NGN', email: 'other@x.com' });
r = await verify('jwt-a', A_READ2); check('verify: payment made for a different customer e-mail -> mismatch', r.json.result === 'mismatch' && accessRows(A, bk(1)) === '');
paystack.pay(A_READ2, { amount: 50763, currency: 'NGN', email: 'a@test.local' });
r = await verify('jwt-a', A_READ2);
check('verify: genuine successful payment -> granted', r.status === 200 && r.json.result === 'granted' && r.json.payment.payment_status === 'successful', r.text);
check('verify: record is successful/verified/granted with Paystack\'s fee stored', row(A_READ2) === 'successful/verified/granted' && sql(`select gateway_fee_actual from public.book_purchases where transaction_reference='${A_READ2}'`) === '7.63');
check('verify: READ ONLINE entitlement only', accessRows(A, bk(1)) === 'read_online:active');
const vcalls = () => paystack.calls.filter((c) => c.path === '/transaction/verify/' + A_READ2).length; const vb = vcalls();
r = await verify('jwt-a', A_READ2); check('verify: repeating verification is idempotent (already_processed, still one entitlement)', r.json.result === 'already_processed' && accessRows(A, bk(1)) === 'read_online:active');
check('verify: no further call to Paystack once the payment is final', vcalls() === vb);

// Download purchase of the same book = separate reference, separate entitlement
r = await init('jwt-a', bk(1), 'download'); const A_DL = r.json.reference;
check('init: download of the same book is charged the DOWNLOAD price (1000 + 15.24)', paystack.calls.filter((c) => c.path === '/transaction/initialize').at(-1).body.amount === 101524);
paystack.pay(A_DL, { fees: 1524, channel: 'bank_transfer' });
r = await verify('jwt-a', A_DL);
check('verify: download granted; A now holds two independent entitlements', r.json.result === 'granted' && accessRows(A, bk(1)) === 'download:active,read_online:active', accessRows(A, bk(1)));
check('verify: each purchase has its own record', count(`select count(distinct purchase_id) from public.book_access where student_id='${A}' and book_id='${bk(1)}'`) === 2);

// Paystack unreachable during verify
r = await init('jwt-c', bk(2), 'download'); const C_DL = r.json.reference;
paystack.unreachable = true;
r = await verify('jwt-c', C_DL); check('verify: Paystack unreachable -> 502, payment stays pending, no access', r.status === 502 && row(C_DL) === 'pending/unverified/pending' && accessRows(C, bk(2)) === '', r.text);
paystack.unreachable = false;

// student B pays read (owner-pays) and verifies
paystack.pay(B_READ, { fees: 1050 }); r = await verify('jwt-b', B_READ);
check('verify (owner pays): 700.00 verified and granted', r.json.result === 'granted' && accessRows(B, bk(3)) === 'read_online:active', r.text);

// ==================================================================================================================
// 3. Webhook
// ==================================================================================================================
paystack.pay(C_DL, { fees: 1050 });
const evSuccess = (ref, id) => ({ event: 'charge.success', data: { id, status: 'success', reference: ref, amount: 70000, currency: 'NGN', customer: { email: 'c@test.local' } } });
r = await webhook(evSuccess(C_DL, 9001), { secret: 'sk_test_wrongwrongwrongwrongwrong' });
check('webhook: signature made with the wrong key -> 401', r.status === 401);
r = await webhook(evSuccess(C_DL, 9001), { sig: null }); check('webhook: missing signature -> 401', r.status === 401);
r = await webhook(evSuccess(C_DL, 9001), { sig: 'abc123' }); check('webhook: garbage signature -> 401', r.status === 401);
r = await webhook(evSuccess(C_DL, 9001), { tamper: true }); check('webhook: body altered after signing -> 401', r.status === 401);
check('webhook: rejected requests granted nothing and stored nothing', accessRows(C, bk(2)) === '' && count(`select count(*) from public.payment_events`) === 0);
env = { ...env, PAYSTACK_SECRET_KEY: undefined };
r = await webhook(evSuccess(C_DL, 9001)); check('webhook: with no secret configured every request is refused', r.status === 401);
env = { ...env, PAYSTACK_SECRET_KEY: SECRET };
r = await call(handleWebhook, { method: 'GET' }); check('webhook: GET -> 405', r.status === 405);

r = await webhook(evSuccess(C_DL, 9001));
check('webhook: valid signed charge.success -> 200 and access granted after server-side verification', r.status === 200 && accessRows(C, bk(2)) === 'download:active' && row(C_DL) === 'successful/verified/granted', r.text);
check('webhook: it called Paystack verify (did not trust the body)', paystack.calls.some((c) => c.path === '/transaction/verify/' + C_DL && c.method === 'GET'));
check('webhook: processing result recorded', sql(`select result || '/' || attempts from public.payment_events where event_key = 'charge.success:9001:${C_DL}'`) === 'processed/1');
r = await webhook(evSuccess(C_DL, 9001));
check('webhook: duplicate delivery acknowledged but NOT processed again', r.status === 200 && r.json.duplicate === true && count(`select count(*) from public.book_access where student_id='${C}'`) === 1 && sql(`select attempts from public.payment_events where event_key = 'charge.success:9001:${C_DL}'`) === '1');
check('webhook: still exactly one successful purchase for C', count(`select count(*) from public.book_purchases where student_id='${C}' and payment_status='successful'`) === 1);

// forged webhook: signed with the real secret?? (only Paystack has it) - but even a legitimately signed event must not be trusted blindly
r = await init('jwt-b', bk(3), 'download'); const B_DL = r.json.reference;     // never paid at Paystack (status abandoned)
r = await webhook(evSuccess(B_DL, 9002));
check('webhook: "success" claim for a payment Paystack reports as unpaid grants nothing', r.status === 200 && row(B_DL) === 'abandoned/unverified/pending' && accessRows(B, bk(3)) === 'read_online:active', row(B_DL));
r = await init('jwt-b', bk(3), 'download'); const B_DL2 = r.json.reference;
paystack.pay(B_DL2, { amount: 100 });
r = await webhook(evSuccess(B_DL2, 9003));
check('webhook: amount mismatch at Paystack -> flagged, no access', r.status === 200 && row(B_DL2) === 'pending/mismatch/pending' && accessRows(B, bk(3)) === 'read_online:active', row(B_DL2));
r = await webhook(evSuccess('NPA-' + 'Q'.repeat(32), 9004)); check('webhook: reference unknown to Paystack and to us -> ignored (200)', r.status === 200 && sql(`select result from public.payment_events where event_key like 'charge.success:9004:%'`) === 'ignored');
paystack.tx.set('NPA-' + 'R'.repeat(32), { status: 'success', reference: 'NPA-' + 'R'.repeat(32), amount: 100, currency: 'NGN', email: 'a@test.local' });
r = await webhook(evSuccess('NPA-' + 'R'.repeat(32), 9005)); check('webhook: reference known to Paystack but not to our database -> ignored (200), nothing created', r.status === 200 && count(`select count(*) from public.book_purchases where transaction_reference = 'NPA-${'R'.repeat(32)}'`) === 0);
r = await webhook(evSuccess('bad-ref', 9006)); check('webhook: malformed reference -> ignored', r.status === 200 && sql(`select result from public.payment_events where event_key like 'charge.success:9006:%'`) === 'ignored');

// Paystack down while a genuine webhook arrives (this re-uses the earlier mismatched pending payment, price 700 + fee 10.67): ask Paystack to retry (500), then it succeeds
r = await init('jwt-b', bk(3), 'download'); const B_DL3 = r.json.reference;
paystack.pay(B_DL3, { amount: 71067 }); paystack.unreachable = true;
r = await webhook(evSuccess(B_DL3, 9007));
check('webhook: Paystack unreachable -> 500 so that Paystack retries, event marked error, no access', r.status === 500 && sql(`select result from public.payment_events where event_key = 'charge.success:9007:${B_DL3}'`) === 'error' && accessRows(B, bk(3)) === 'read_online:active', r.text);
paystack.unreachable = false;
r = await webhook(evSuccess(B_DL3, 9007));
check('webhook: the retry is processed (attempts = 2) and grants Download only for that purchase', r.status === 200 && accessRows(B, bk(3)) === 'download:active,read_online:active' && sql(`select result || '/' || attempts from public.payment_events where event_key = 'charge.success:9007:${B_DL3}'`) === 'processed/2', r.status + ' ' + accessRows(B, bk(3)) + ' ' + sql(`select result || '/' || attempts from public.payment_events where event_key = 'charge.success:9007:${B_DL3}'`) + ' ' + row(B_DL3) + ' same-as-DL2:' + (B_DL3 === B_DL2));

// refund webhook (refund made manually in the Paystack Dashboard)
r = await webhook({ event: 'refund.processed', data: { id: 777, status: 'processed', transaction_reference: A_READ2, refund_reference: 'RFD-DASH-1', amount: 50000, currency: 'NGN' } });
check('webhook: refund.processed recorded, purchase refunded, ONLY that product revoked', r.status === 200 && row(A_READ2) === 'refunded/verified/revoked' && accessRows(A, bk(1)) === 'download:active,read_online:revoked', row(A_READ2) + ' ' + accessRows(A, bk(1)));
check('webhook: refund row has the original reference and source paystack_webhook', sql(`select transaction_reference = '${A_READ2}' and source = 'paystack_webhook' and status = 'completed' and amount = 500 from public.refunds where transaction_reference = '${A_READ2}'`) === 't');
r = await webhook({ event: 'refund.processed', data: { id: 777, status: 'processed', transaction_reference: A_READ2, refund_reference: 'RFD-DASH-1', amount: 50000, currency: 'NGN' } });
check('webhook: duplicate refund event not applied twice', r.json.duplicate === true && count(`select count(*) from public.refunds where transaction_reference = '${A_READ2}'`) === 1);
r = await webhook({ event: 'transfer.success', data: { id: 5, reference: 'x' } }); check('webhook: unrelated event types are acknowledged and ignored', r.status === 200 && sql(`select result from public.payment_events where event_key like 'transfer.success:5:%'`) === 'ignored');
r = await call(handleWebhook, { raw: 'not json', headers: { 'x-paystack-signature': await hmacSha512Hex(SECRET, 'not json') } }); check('webhook: signed but non-JSON body -> 400', r.status === 400);

// ==================================================================================================================
// 4. Secrets and privacy
// ==================================================================================================================
check('secret key appears nowhere in the database (purchases, events, audit)', count(`select (select count(*) from public.payment_events where payload::text like '%sk_%') + (select count(*) from public.payment_audit_log where details::text like '%sk_%') + (select count(*) from public.book_purchases where authorization_url like '%sk_%')`) === 0);
check('stored webhook payloads hold no card or bank details', count(`select count(*) from public.payment_events where payload::text ~* '(authorization|card|bin|last4|account_number)'`) === 0);
check('final: every access row of every student has a matching successful/refunded purchase (no entitlement without payment)', count(`select count(*) from public.book_access a where a.source = 'purchase' and not exists (select 1 from public.book_purchases p where p.id = a.purchase_id and p.verification_status = 'verified')`) === 0);

// ---- report ---------------------------------------------------------------------------------------------------------
const lines = results.map((x, i) => `${String(i + 1).padStart(3)} | ${x.ok ? 'PASS' : 'FAIL'} | ${x.name}${x.ok ? '' : '  <-- ' + x.detail}`);
const passed = results.filter((x) => x.ok).length;
const summary = `\npassed ${passed} / failed ${results.length - passed} / total ${results.length}`;
console.log(lines.join('\n') + summary);
writeFileSync('/tmp/function-test-results.txt', lines.join('\n') + summary + '\n');
process.exit(passed === results.length ? 0 : 1);
