// Tests the e-mail Edge Function handlers (supabase/functions/_shared/email.ts) against a real local PostgreSQL with the real migrations (+ test-only Supabase stub; NOT Supabase)
// and a FAKE in-memory e-mail provider (SIMULATED: NO real e-mail is sent, NO real delivery is proven by these tests).
import { execFileSync } from 'node:child_process';
import { handleSend, handleWebhook, renderEmail, providerConfig, mapProviderEvent } from '../../functions/_shared/email.ts';

const A = 'a0000000-0000-0000-0000-00000000000a', ADM = 'd0000000-0000-0000-0000-0000000000ad';
const USERS = { 'jwt-a': { id: A, email: 'a@test.local' }, 'jwt-adm': { id: ADM, email: 'admin@test.local' } };
function psql(q) { return execFileSync('psql', ['-qAtX', '-v', 'ON_ERROR_STOP=1', '-c', q], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] }).trim(); }
const lit = (v) => v === null || v === undefined ? 'null' : typeof v === 'number' || typeof v === 'boolean' ? String(v) : `'${String(v).replace(/'/g, "''")}'`;
async function rpc(name, args) {
  const named = Object.entries(args).map(([k, v]) => `${k} => ${lit(v)}`).join(', ');
  try { return { data: JSON.parse(psql(`set role service_role; select to_jsonb(public.${name}(${named}))`)), error: null }; }
  catch (e) { const m = /ERROR:\s+(.*)/.exec(String(e.stderr || e.message)); return { data: null, error: { message: m ? m[1] : 'db_error' } }; }
}
const count = (q) => Number(psql(q));

// ---- fake provider (Brevo-shaped and Resend-shaped) -----------------------------------------------------------------
function fakeProvider() {
  const st = { calls: [], mode: 'ok', failFor: new Set(), n: 0 };
  st.fetch = async (url, init) => {
    const u = new URL(url); const body = JSON.parse(init.body);
    const to = u.host === 'api.brevo.com' ? body.to[0].email : body.to[0];
    st.calls.push({ host: u.host, to, subject: body.subject, html: body.htmlContent || body.html, text: body.textContent || body.text, auth: init.headers['api-key'] || init.headers.Authorization, idem: init.headers['Idempotency-Key'] });
    if (st.mode === 'down') throw new TypeError('network down');
    const res = (s, o) => new Response(JSON.stringify(o), { status: s, headers: { 'Content-Type': 'application/json' } });
    if (st.failFor.has(to)) return res(st.mode === 'badaddr' ? 400 : 503, { message: st.mode === 'badaddr' ? 'invalid address' : 'unavailable' });
    if (st.mode === 'ratelimit') return res(429, { message: 'too many' });
    if (st.mode === 'nomsgid') return res(201, {});
    st.n++;
    return u.host === 'api.brevo.com' ? res(201, { messageId: `<msg${st.n}@brevo>` }) : res(200, { id: 'rs_' + st.n });
  };
  return st;
}
let prov = fakeProvider();
const env = { EMAIL_PROVIDER: 'brevo', EMAIL_API_KEY: 'xkeysib-FAKE-SECRET-KEY-123', EMAIL_FROM_ADDRESS: 'no-reply@nursepoint.test', EMAIL_WEBHOOK_SECRET: 'whsecret-0123456789abcdef', SITE_URL: 'https://site.test/nursepoint' };
const deps = () => ({ env: { get: (k) => env[k] }, fetch: prov.fetch, getUser: async (jwt) => USERS[jwt] || null, rpc });
const req = (path, o = {}) => new Request('https://fn.test' + path, { method: 'POST', ...o });
const send = (jwt, body = {}) => handleSend(req('/send-notifications', { headers: { Authorization: jwt ? 'Bearer ' + jwt : '', origin: 'https://abdulhakim-ng.github.io', 'content-type': 'application/json' }, body: JSON.stringify(body) }), deps());

const results = []; const check = (name, ok, detail = '') => results.push({ name, ok: !!ok, detail });

// ---- fixtures: one closed exam, 3 students with results ---------------------------------------------------------------
const EX = psql(`select (select id from public.exams where title = 'Mail exam')`);
const sid = (e) => psql(`select id from public.profiles where email = '${e}'`);

// 1. templates ---------------------------------------------------------------------------------------------------------
const sc = renderEmail('schedule_changed', { exam_title: 'Anatomy <b>I</b>', previous_release_at: '2026-12-25T10:00:00Z', new_release_at: '2026-12-28T10:00:00Z', reason: 'Marking <script>x</script>' }, 'Ada', 'https://site.test/nursepoint/');
check('schedule-changed template: academy, exam, previous, new, reason, dashboard link', /NURSEPOINT ACADEMY/.test(sc.html) && /Anatomy &lt;b&gt;I&lt;\/b&gt;/.test(sc.html) && /25 December 2026/.test(sc.html) && /28 December 2026/.test(sc.html) && /Marking &lt;script&gt;/.test(sc.html) && sc.html.includes('https://site.test/nursepoint/dashboard.html') && /WAT/.test(sc.html));
check('template escapes HTML (no injected tags)', !/<script>|<b>I/.test(sc.html) && !/<script>/.test(sc.text));
check('template is responsive (viewport meta, max-width table) and plain-text version exists', /name="viewport"/.test(sc.html) && /max-width:600px/.test(sc.html) && sc.text.includes('Previous release') && sc.text.includes('dashboard.html'));
const rr = renderEmail('results_released', { exam_title: 'Anatomy I' }, 'Ada', 'https://site.test');
check('release template: academy, exam, "now available", dashboard link', /NURSEPOINT ACADEMY/.test(rr.html) && /now available/i.test(rr.subject) && /Anatomy I/.test(rr.html) && rr.html.includes('/dashboard.html'));
const an = renderEmail('announcement', { exam_title: 'Anatomy I', title: 'Venue changed', message: 'Line one.\n\nLine two <i>x</i>' }, 'Ada', 'https://site.test');
check('announcement template: title, message, explicit "does NOT mean results released", dashboard link', /Venue changed/.test(an.html) && /Line two &lt;i&gt;x&lt;\/i&gt;/.test(an.html) && /does NOT mean that examination results have been released/.test(an.html) && /does NOT mean that examination results have been released/.test(an.text) && an.html.includes('/dashboard.html'));
check('unknown notification kind renders nothing', renderEmail('x', {}, 'a', 'https://s') === null);
check('provider config requires provider, key and a valid from address', providerConfig({ env: { get: (k) => env[k] } }) !== null && providerConfig({ env: { get: (k) => k === 'EMAIL_PROVIDER' ? 'brevo' : undefined } }) === null && providerConfig({ env: { get: (k) => ({ ...env, EMAIL_PROVIDER: 'smtp' })[k] } }) === null);

// 2. permissions -------------------------------------------------------------------------------------------------------
let r = await send(null); check('no token: 401', r.status === 401);
r = await send('jwt-bad'); check('invalid token: 401', r.status === 401);
r = await send('jwt-a'); check('student cannot trigger sending: 403', r.status === 403 && prov.calls.length === 0);
r = await handleSend(req('/send-notifications', { method: 'GET' }), deps()); check('GET refused: 405', r.status === 405);
r = await send('jwt-adm', { exam_id: 'not-a-uuid' }); check('malformed exam id refused: 400', r.status === 400);
r = await handleSend(req('/send-notifications', { headers: { Authorization: 'Bearer jwt-adm' }, body: '{bad' }), deps()); check('malformed JSON refused: 400', r.status === 400);

// 3. not configured ----------------------------------------------------------------------------------------------------
const saved = env.EMAIL_API_KEY; delete env.EMAIL_API_KEY;
r = await send('jwt-adm'); let j = await r.json();
check('no provider key: 503 email_not_configured, nothing sent, queue untouched', r.status === 503 && j.error === 'email_not_configured' && prov.calls.length === 0 && count(`select count(*) from public.email_notifications where status = 'pending' and attempts = 0`) === 4);
env.EMAIL_API_KEY = saved;

// 4. sending (Brevo-shaped) -----------------------------------------------------------------------------------------------
r = await send('jwt-adm', { exam_id: EX }); j = await r.json();
check('admin send: 200 and 4 messages accepted', r.status === 200 && j.sent === 4 && j.failed === 0 && prov.calls.length === 4, JSON.stringify(j));
check('each recipient got exactly one e-mail with the provider key only in the header', new Set(prov.calls.map((c) => c.to)).size === 4 && prov.calls.every((c) => c.auth === env.EMAIL_API_KEY));
check('rows are "sent" with provider message ids (not "delivered")', count(`select count(*) from public.email_notifications where status = 'sent' and provider_message_id like '<msg%@brevo>' and provider = 'brevo'`) === 4 && count(`select count(*) from public.email_notifications where status = 'delivered'`) === 0);
check('the API key is not stored anywhere in the database', count(`select count(*) from public.email_notifications where (error || payload::text || coalesce(provider_message_id,'')) like '%xkeysib%'`) === 0);
r = await send('jwt-adm', { exam_id: EX }); j = await r.json();
check('pressing send again sends nothing (no duplicate e-mails)', j.processed === 0 && prov.calls.length === 4);
const dupCall = await rpc('email_claim_batch', { p_limit: 50, p_exam: EX });
check('claim returns nothing for already sent rows', dupCall.data.length === 0);

// 5. failure handling and retry ----------------------------------------------------------------------------------------------
psql(`select private.enqueue_emails('announcement', '${EX}', 'ann-test-1', 'all', '{"exam_title":"Mail exam","title":"Test notice","message":"Hello everyone, please read."}')`);
const total = count(`select count(*) from public.email_notifications where ref_id = 'ann-test-1'`);
check('announcement queued for all 6 eligible students', total === 6, String(total));
prov.mode = 'down';
r = await send('jwt-adm', { exam_id: EX }); j = await r.json();
check('provider down: nothing lost, all 6 go back to pending with error recorded', j.sent === 0 && j.will_retry === 6 && count(`select count(*) from public.email_notifications where ref_id = 'ann-test-1' and status = 'pending' and attempts = 1 and error like 'network error%' and next_attempt_at > now()`) === 6, JSON.stringify(j));
r = await send('jwt-adm', { exam_id: EX }); j = await r.json();
check('backed-off rows are not retried immediately', j.processed === 0);
psql(`update public.email_notifications set next_attempt_at = now() where ref_id = 'ann-test-1'`);
prov.mode = 'ok'; prov.failFor = new Set(['b@test.local']); prov.mode = 'ok';
const before = prov.calls.length;
// b fails temporarily (503) while others succeed
const origFetch = prov.fetch; prov.fetch = async (u, i) => { const b = JSON.parse(i.body); if (b.to[0].email === 'b@test.local') return new Response('{"message":"unavailable"}', { status: 503 }); return origFetch(u, i); };
r = await send('jwt-adm', { exam_id: EX }); j = await r.json();
check('after recovery: 5 sent, the one with a temporary 503 waits for another retry', j.sent === 5 && j.will_retry === 1 && j.failed === 0, JSON.stringify(j));
psql(`update public.email_notifications set next_attempt_at = now() where ref_id = 'ann-test-1'`);
prov.fetch = async (u, i) => { const b = JSON.parse(i.body); if (b.to[0].email === 'b@test.local') return new Response('{"message":"invalid address"}', { status: 400 }); return origFetch(u, i); };
r = await send('jwt-adm', { exam_id: EX }); j = await r.json();
check('permanent error (HTTP 400): marked FAILED at once, others untouched', j.failed === 1 && j.sent === 0 && count(`select count(*) from public.email_notifications where ref_id = 'ann-test-1' and status = 'failed' and error like 'HTTP 400%'`) === 1, JSON.stringify(j));
prov.fetch = origFetch; prov.failFor = new Set();

// admin puts failed e-mails back in the queue (direct SQL; the admin RPC was removed by migration 0022)
const asAdmin = (q) => psql(`select set_config('request.jwt.claims', '{"sub":"${ADM}","role":"authenticated"}', false); set role authenticated; ${q}`).split('\n').pop();
const requeued = Number(psql(`with u as (update public.email_notifications set status = 'pending', attempts = 0, next_attempt_at = now(), updated_at = now() where exam_id = '${EX}' and status = 'failed' returning 1) select count(*) from u`).split('\n').pop());
check('admin "retry failed" re-queues exactly the failed e-mail', requeued === 1 && count(`select count(*) from public.email_notifications where ref_id = 'ann-test-1' and status = 'pending'`) === 1);
r = await send('jwt-adm', { exam_id: EX }); j = await r.json();
check('retried e-mail is sent; every student has now received the announcement exactly once', j.sent === 1 && count(`select count(*) from public.email_notifications where ref_id = 'ann-test-1' and status = 'sent'`) === 6 && count(`select count(distinct student_id) from public.email_notifications where ref_id = 'ann-test-1'`) === 6);
check('the retry used the stored message, the announcement text reached the provider', prov.calls.filter((c) => /Test notice/.test(c.subject)).length >= 6 && prov.calls.some((c) => /does NOT mean that examination results have been released/.test(c.html)));
// five temporary failures end as failed
psql(`select private.enqueue_emails('announcement', '${EX}', 'ann-test-2', 'all', '{"exam_title":"Mail exam","title":"Second","message":"Second notice body text."}')`);
prov.fetch = async () => new Response('{"message":"busy"}', { status: 429 });
for (let k = 0; k < 5; k++) { psql(`update public.email_notifications set next_attempt_at = now() where ref_id = 'ann-test-2'`); await send('jwt-adm', { exam_id: EX }); }
check('429 rate limit is treated as temporary and stops as FAILED after 5 attempts (no endless loop)', count(`select count(*) from public.email_notifications where ref_id = 'ann-test-2' and status = 'failed' and attempts = 5 and error like 'HTTP 429%'`) === 6);
prov.fetch = async () => new Response('{}', { status: 201, headers: { 'Content-Type': 'application/json' } });
psql(`update public.email_notifications set status = 'pending', attempts = 0, next_attempt_at = now() where ref_id = 'ann-test-2'`);
r = await send('jwt-adm', { exam_id: EX }); j = await r.json();
check('provider reply without a message id is NOT counted as sent', j.sent === 0 && count(`select count(*) from public.email_notifications where ref_id = 'ann-test-2' and status = 'sent'`) === 0);
prov.fetch = origFetch;

// 6. Resend adapter -------------------------------------------------------------------------------------------------------
env.EMAIL_PROVIDER = 'resend'; prov = fakeProvider();
psql(`delete from public.email_notifications where ref_id = 'ann-test-2'; select private.enqueue_emails('announcement', '${EX}', 'ann-test-3', 'all', '{"exam_title":"Mail exam","title":"Third","message":"Third notice body text."}')`);
r = await send('jwt-adm', { exam_id: EX }); j = await r.json();
check('Resend adapter: 6 accepted, Bearer key, idempotency key = queue id, message ids stored', j.sent === 6 && prov.calls.every((c) => c.host === 'api.resend.com' && c.auth === 'Bearer ' + env.EMAIL_API_KEY && /^[0-9a-f-]{36}$/.test(c.idem)) && count(`select count(*) from public.email_notifications where ref_id = 'ann-test-3' and provider = 'resend' and provider_message_id like 'rs_%'`) === 6);
env.EMAIL_PROVIDER = 'brevo';

// 7. delivery webhook -------------------------------------------------------------------------------------------------------
const hook = (qs, body) => handleWebhook(req('/email-webhook' + qs, { body: JSON.stringify(body) }), deps());
const mid = psql(`select provider_message_id from public.email_notifications where ref_id = 'ann-test-3' order by id limit 1`);
r = await hook('', { type: 'email.delivered', data: { email_id: mid } }); check('webhook without secret: 401', r.status === 401);
r = await hook('?secret=wrong-secret-value-xx', { type: 'email.delivered', data: { email_id: mid } }); check('webhook with wrong secret: 401 and nothing changed', r.status === 401 && count(`select count(*) from public.email_notifications where status = 'delivered'`) === 0);
r = await hook('?secret=' + env.EMAIL_WEBHOOK_SECRET, { type: 'email.delivered', data: { email_id: mid } }); j = await r.json();
check('Resend "delivered" event: status delivered with timestamp', r.status === 200 && j.updated === 1 && count(`select count(*) from public.email_notifications where provider_message_id = '${mid}' and status = 'delivered' and delivered_at is not null`) === 1);
const mid2 = psql(`select provider_message_id from public.email_notifications where ref_id = 'ann-test-3' and status = 'sent' order by id limit 1`);
r = await hook('?secret=' + env.EMAIL_WEBHOOK_SECRET, { event: 'hard_bounce', 'message-id': mid2 }); j = await r.json();
check('Brevo "hard_bounce" event: status bounced', j.updated === 1 && count(`select count(*) from public.email_notifications where provider_message_id = '${mid2}' and status = 'bounced'`) === 1);
r = await hook('?secret=' + env.EMAIL_WEBHOOK_SECRET, { event: 'opened', 'message-id': mid2 }); j = await r.json(); check('irrelevant events (opened) are ignored', j.ignored === true);
r = await hook('?secret=' + env.EMAIL_WEBHOOK_SECRET, { type: 'email.delivered', data: { email_id: 'unknown-id' } }); j = await r.json(); check('event for an unknown message id changes nothing', j.updated === 0);
delete env.EMAIL_WEBHOOK_SECRET; r = await hook('?secret=x', {}); check('webhook disabled until a secret is configured: 503', r.status === 503); env.EMAIL_WEBHOOK_SECRET = 'whsecret-0123456789abcdef';
check('event mapping: soft bounces are not final', mapProviderEvent({ event: 'soft_bounce', 'message-id': 'x' }) === null && mapProviderEvent({ event: 'delivered', 'message-id': 'x' }).event === 'delivered');

// 7b. Resend / Svix signature ------------------------------------------------------------------------------------------------
{
  const { createHmac, randomBytes } = await import('node:crypto');
  const keyRaw = randomBytes(24); const whsec = 'whsec_' + keyRaw.toString('base64');
  env.EMAIL_PROVIDER = 'resend'; env.RESEND_WEBHOOK_SECRET = whsec;
  const sign = (id, ts, body, k = keyRaw) => 'v1,' + createHmac('sha256', k).update(`${id}.${ts}.${body}`).digest('base64');
  const svixHook = (body, h) => handleWebhook(req('/email-webhook', { body, headers: h }), deps());
  const now = () => String(Math.floor(Date.now() / 1000));
  const m3 = psql(`select provider_message_id from public.email_notifications where ref_id = 'ann-test-3' and status = 'sent' order by id limit 1`);
  const b = JSON.stringify({ type: 'email.delivered', data: { email_id: m3 } });
  let ts = now();
  r = await svixHook(b, {}); check('Svix: no signature headers -> 401', r.status === 401);
  r = await handleWebhook(req('/email-webhook?secret=' + env.EMAIL_WEBHOOK_SECRET, { body: b }), deps()); check('Svix: URL secret is NOT accepted for Resend', r.status === 401);
  r = await svixHook(b, { 'svix-id': 'msg_1', 'svix-timestamp': ts, 'svix-signature': sign('msg_1', ts, b, randomBytes(24)) }); check('Svix: signature from a wrong key -> 401, nothing changed', r.status === 401 && count(`select count(*) from public.email_notifications where provider_message_id = '${m3}' and status = 'delivered'`) === 0);
  r = await svixHook(b + ' ', { 'svix-id': 'msg_1', 'svix-timestamp': ts, 'svix-signature': sign('msg_1', ts, b) }); check('Svix: tampered body -> 401', r.status === 401);
  const old = String(Math.floor(Date.now() / 1000) - 3600);
  r = await svixHook(b, { 'svix-id': 'msg_1', 'svix-timestamp': old, 'svix-signature': sign('msg_1', old, b) }); check('Svix: stale timestamp (replay) -> 401', r.status === 401);
  r = await svixHook(b, { 'svix-id': 'msg_1', 'svix-timestamp': 'abc', 'svix-signature': 'v1,xx' }); check('Svix: malformed timestamp -> 401', r.status === 401);
  r = await svixHook(b, { 'svix-id': 'msg_1', 'svix-timestamp': ts, 'svix-signature': 'v1,' + 'A'.repeat(10) + ' ' + sign('msg_1', ts, b) }); j = await r.json();
  check('Svix: valid signature (among several) -> accepted, status delivered', r.status === 200 && j.updated === 1 && count(`select count(*) from public.email_notifications where provider_message_id = '${m3}' and status = 'delivered'`) === 1);
  delete env.RESEND_WEBHOOK_SECRET; r = await svixHook(b, { 'svix-id': 'msg_1', 'svix-timestamp': ts, 'svix-signature': sign('msg_1', ts, b) }); check('Svix: no signing secret configured -> 503', r.status === 503);
  env.EMAIL_PROVIDER = 'brevo';
}

// 8. privacy ---------------------------------------------------------------------------------------------------------------
check('no e-mail contains another student address (one recipient per message)', prov.calls.every((c) => typeof c.to === 'string' && !/,/.test(c.to)) && prov.calls.every((c) => !/@test\.local/.test(c.html.replace(c.to, ''))));
check('students cannot see the queue (RLS) even with a direct query', Number(psql(`select set_config('request.jwt.claims', '{"sub":"${A}","role":"authenticated"}', false); set role authenticated; select count(*) from public.email_notifications`).split('\n').pop()) === 0);

// ---- report ---------------------------------------------------------------------------------------------------------------
const lines = results.map((x, i) => `${String(i + 1).padStart(3)} | ${x.ok ? 'PASS' : 'FAIL'} | ${x.name}${x.ok ? '' : '  <-- ' + x.detail}`);
const passed = results.filter((x) => x.ok).length;
console.log(lines.join('\n') + `\npassed ${passed} / failed ${results.length - passed} / total ${results.length}`);
process.exit(passed === results.length ? 0 : 1);
