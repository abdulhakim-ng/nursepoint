// E-mail notifications for results release control. Server side only: the provider key (EMAIL_API_KEY) lives in Edge Function secrets and never reaches
// the browser or GitHub. All outside access is injected through `EmailDeps`, so the same code runs in Supabase (Deno) and in the local test harness (Node).
//
// RULES
//  * Only an active administrator (checked in the database with the verified JWT) can start sending. Recipients, subjects and message bodies come from the
//    database queue (public.email_notifications), never from the request, so the endpoint cannot be used to send arbitrary mail.
//  * "sent" means the provider ACCEPTED the message and gave a message id. "delivered" / "bounced" are set ONLY from the provider's own webhook events.
//  * Temporary failures (network, HTTP 429/5xx) go back to the queue with backoff (2, 4, 8, 16 min); other 4xx are permanent. After 5 tries a row is "failed".

export interface EmailDeps {
  env: { get(name: string): string | undefined };
  fetch: typeof fetch;
  getUser(jwt: string): Promise<{ id: string; email: string } | null>;
  rpc(name: string, args: Record<string, unknown>): Promise<{ data: any; error: { message: string; code?: string } | null }>;
}

const DEFAULT_SITE = 'https://abdulhakim-ng.github.io/nursepoint';
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function cors(req: Request, deps: EmailDeps): Record<string, string> {
  const allowed = (deps.env.get('ALLOWED_ORIGINS') || 'https://abdulhakim-ng.github.io').split(',').map((s) => s.trim()).filter(Boolean);
  const origin = req.headers.get('origin') || '';
  const h: Record<string, string> = { 'Vary': 'Origin', 'Access-Control-Allow-Headers': 'authorization, apikey, content-type, x-client-info', 'Access-Control-Allow-Methods': 'POST, OPTIONS' };
  if (allowed.includes(origin)) h['Access-Control-Allow-Origin'] = origin;
  return h;
}
function json(req: Request, deps: EmailDeps, status: number, body: Record<string, unknown>): Response {
  return new Response(JSON.stringify(body), { status, headers: { ...cors(req, deps), 'Content-Type': 'application/json', 'Cache-Control': 'no-store' } });
}

// ---------------------------------------------------------------------------------------------------------
// Templates
// ---------------------------------------------------------------------------------------------------------
export const esc = (s: unknown): string => String(s ?? '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;').replace(/'/g, '&#39;');

export function fmtWhen(v: unknown): string {
  if (!v) return 'not set';
  const d = new Date(String(v));
  if (isNaN(d.getTime())) return 'not set';
  return new Intl.DateTimeFormat('en-GB', { timeZone: 'Africa/Lagos', day: 'numeric', month: 'long', year: 'numeric', hour: 'numeric', minute: '2-digit', hour12: true }).format(d) + ' (Nigeria time, WAT)';
}

export interface Rendered { subject: string; html: string; text: string }

export function renderEmail(kind: string, payload: Record<string, any>, studentName: string, siteUrl: string): Rendered | null {
  const site = siteUrl.replace(/\/+$/, '');
  const link = site + '/dashboard.html';
  const exam = String(payload.exam_title || 'your examination');
  let subject = '', heading = '', paras: string[] = [], rows: [string, string][] = [], note = '', button = 'Open my dashboard';
  if (kind === 'schedule_changed') {
    subject = `Results release date changed: ${exam}`; heading = 'Results release date changed';
    paras = [`The date and time when the results of <strong>${esc(exam)}</strong> will be released has been changed.`];
    rows = [['Examination', exam], ['Previous release', fmtWhen(payload.previous_release_at)], ['New release', fmtWhen(payload.new_release_at)]];
    if (payload.reason) paras.push(`Reason: ${esc(payload.reason)}`);
    note = 'Your results are not available yet. You will be able to see them in your dashboard from the new release time.';
  } else if (kind === 'results_released') {
    subject = `Your results are now available: ${exam}`; heading = 'Your results are now available';
    paras = [`The results of <strong>${esc(exam)}</strong> have been released earlier than planned and are now available in your student dashboard.`];
    rows = [['Examination', exam]]; button = 'View my results';
  } else if (kind === 'announcement') {
    const title = String(payload.title || 'Announcement');
    subject = `Announcement: ${title}`; heading = title;
    paras = esc(payload.message).split(/\n{2,}/).map((p) => p.replace(/\n/g, '<br>'));
    rows = [['Regarding', exam]];
    note = 'Important: this announcement does NOT mean that examination results have been released. Results are released separately and you will be notified.';
  } else return null;
  const text = [`NURSEPOINT ACADEMY`, '', `Hello ${studentName || 'student'},`, '', heading, '',
    ...paras.map((p) => p.replace(/<br>/g, '\n').replace(/<[^>]+>/g, '')), '', ...rows.map(([k, v]) => `${k}: ${v}`), '', note, '', `${button}: ${link}`, '',
    'You are receiving this because you are registered on NURSEPOINT ACADEMY.'].filter((l, i, a) => !(l === '' && a[i - 1] === '')).join('\n');
  const rowsHtml = rows.map(([k, v]) => `<tr><td style="padding:6px 0;color:#5b6b85;font-size:14px;width:38%;vertical-align:top">${esc(k)}</td><td style="padding:6px 0;color:#0a2a5e;font-size:14px;font-weight:600">${esc(v)}</td></tr>`).join('');
  const noteHtml = note ? `<div style="margin:18px 0;padding:12px 14px;background:#fff7dc;border-left:4px solid #f7b900;color:#0a2a5e;font-size:14px;line-height:1.5">${esc(note)}</div>` : '';
  const html = `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${esc(subject)}</title></head>
<body style="margin:0;padding:0;background:#eef2f7;font-family:Arial,Helvetica,sans-serif">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#eef2f7"><tr><td align="center" style="padding:16px 8px">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:600px;background:#ffffff;border-radius:8px;overflow:hidden">
<tr><td style="background:#0a2a5e;padding:20px 24px"><div style="color:#ffffff;font-size:20px;font-weight:700;letter-spacing:.5px">NURSEPOINT ACADEMY</div><div style="color:#f7b900;font-size:12px;margin-top:2px">Knowledge &bull; Skills &bull; Excellence</div></td></tr>
<tr><td style="height:4px;background:#0f7a3d;font-size:0;line-height:0">&nbsp;</td></tr>
<tr><td style="padding:24px"><p style="margin:0 0 6px;color:#5b6b85;font-size:14px">Hello ${esc(studentName || 'student')},</p>
<h1 style="margin:0 0 14px;color:#0a2a5e;font-size:22px;line-height:1.3">${esc(heading)}</h1>
${paras.map((p) => `<p style="margin:0 0 12px;color:#1d2b44;font-size:15px;line-height:1.6">${p}</p>`).join('')}
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="margin:10px 0;border-top:1px solid #e3e8ef;border-bottom:1px solid #e3e8ef">${rowsHtml}</table>
${noteHtml}
<p style="margin:22px 0"><a href="${esc(link)}" style="display:inline-block;background:#0f7a3d;color:#ffffff;text-decoration:none;font-weight:700;font-size:15px;padding:12px 22px;border-radius:6px">${esc(button)}</a></p>
<p style="margin:0;color:#8895a9;font-size:12px;line-height:1.5">If the button does not work, copy this address into your browser:<br>${esc(link)}</p></td></tr>
<tr><td style="background:#f6f8fb;padding:14px 24px;color:#8895a9;font-size:12px">You are receiving this e-mail because you are registered on NURSEPOINT ACADEMY.</td></tr>
</table></td></tr></table></body></html>`;
  return { subject, html, text };
}

// ---------------------------------------------------------------------------------------------------------
// Providers (Brevo or Resend; chosen by the EMAIL_PROVIDER secret)
// ---------------------------------------------------------------------------------------------------------
export interface SendResult { ok: boolean; messageId?: string; temporary?: boolean; error?: string }

export function providerConfig(deps: EmailDeps): { provider: string; key: string; from: string; fromName: string } | null {
  const provider = (deps.env.get('EMAIL_PROVIDER') || '').toLowerCase(), key = deps.env.get('EMAIL_API_KEY') || '', from = deps.env.get('EMAIL_FROM_ADDRESS') || '';
  if (!['brevo', 'resend'].includes(provider) || !key || !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(from)) return null;
  return { provider, key, from, fromName: deps.env.get('EMAIL_FROM_NAME') || 'NURSEPOINT ACADEMY' };
}

export async function sendOne(deps: EmailDeps, cfg: NonNullable<ReturnType<typeof providerConfig>>, to: { email: string; name: string }, msg: Rendered, idemKey: string): Promise<SendResult> {
  try {
    let res: Response;
    if (cfg.provider === 'brevo') {
      res = await deps.fetch('https://api.brevo.com/v3/smtp/email', { method: 'POST', headers: { 'api-key': cfg.key, 'content-type': 'application/json', accept: 'application/json' },
        body: JSON.stringify({ sender: { name: cfg.fromName, email: cfg.from }, to: [{ email: to.email, name: to.name || undefined }], subject: msg.subject, htmlContent: msg.html, textContent: msg.text }) });
    } else {
      res = await deps.fetch('https://api.resend.com/emails', { method: 'POST', headers: { Authorization: 'Bearer ' + cfg.key, 'content-type': 'application/json', 'Idempotency-Key': idemKey },
        body: JSON.stringify({ from: `${cfg.fromName} <${cfg.from}>`, to: [to.email], subject: msg.subject, html: msg.html, text: msg.text }) });
    }
    let body: any = null; try { body = await res.json(); } catch { /* no body */ }
    if (res.ok) {
      const id = cfg.provider === 'brevo' ? body?.messageId : body?.id;
      if (!id) return { ok: false, temporary: true, error: 'provider accepted the request but returned no message id' };
      return { ok: true, messageId: String(id) };
    }
    const why = `HTTP ${res.status}${body?.message ? ': ' + String(body.message).slice(0, 200) : ''}`;
    return { ok: false, temporary: res.status === 429 || res.status >= 500, error: why };
  } catch (e) {
    return { ok: false, temporary: true, error: 'network error: ' + String((e as Error)?.message || e).slice(0, 150) };
  }
}

// ---------------------------------------------------------------------------------------------------------
// POST /send-notifications   (admin only)  body: { exam_id?: uuid }
// ---------------------------------------------------------------------------------------------------------
export async function handleSend(req: Request, deps: EmailDeps): Promise<Response> {
  if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: cors(req, deps) });
  if (req.method !== 'POST') return json(req, deps, 405, { error: 'method_not_allowed' });
  const m = /^Bearer\s+(.+)$/i.exec(req.headers.get('authorization') || '');
  const user = m ? await deps.getUser(m[1].trim()) : null;
  if (!user) return json(req, deps, 401, { error: 'not_signed_in' });
  const adm = await deps.rpc('email_is_admin', { p_uid: user.id });
  if (adm.error || adm.data !== true) return json(req, deps, 403, { error: 'not_authorized' });
  let exam: string | null = null;
  try { const t = await req.text(); if (t.length > 1000) return json(req, deps, 400, { error: 'invalid_request' }); const b = t ? JSON.parse(t) : {}; if (b?.exam_id != null) { if (!UUID.test(String(b.exam_id))) return json(req, deps, 400, { error: 'invalid_request' }); exam = String(b.exam_id); } } catch { return json(req, deps, 400, { error: 'invalid_request' }); }
  const cfg = providerConfig(deps);
  if (!cfg) return json(req, deps, 503, { error: 'email_not_configured', message: 'E-mail sending is not set up yet. The e-mails stay queued and will be sent once it is configured.' });
  const site = deps.env.get('SITE_URL') || DEFAULT_SITE;
  let sent = 0, retry = 0, failed = 0, processed = 0;
  for (let round = 0; round < 3; round++) {   // at most ~120 e-mails per call; the admin can press the button again for more
    const claim = await deps.rpc('email_claim_batch', { p_limit: 40, p_exam: exam });
    if (claim.error) return json(req, deps, 500, { error: 'queue_error' });
    const rows: any[] = claim.data || [];
    if (!rows.length) break;
    for (const r of rows) {
      processed++;
      const msg = renderEmail(r.kind, r.payload || {}, r.student_name || '', site);
      const res = msg ? await sendOne(deps, cfg, { email: r.email, name: r.student_name || '' }, msg, r.id) : { ok: false, temporary: false, error: 'unknown notification type' } as SendResult;
      const st = await deps.rpc('email_mark_result', { p_id: r.id, p_ok: res.ok, p_provider: cfg.provider, p_message_id: res.messageId ?? null, p_error: res.error ?? null, p_temporary: res.temporary ?? true });
      const s = st.data;
      if (res.ok) sent++; else if (s === 'pending') retry++; else failed++;
    }
  }
  return json(req, deps, 200, { processed, sent, will_retry: retry, failed });
}

// ---------------------------------------------------------------------------------------------------------
// POST /email-webhook?secret=...   (provider -> us: delivered / bounced)
// ---------------------------------------------------------------------------------------------------------
function safeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let d = 0; for (let i = 0; i < a.length; i++) d |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return d === 0;
}

export function mapProviderEvent(b: any): { id: string; event: 'delivered' | 'bounced' } | null {
  if (!b || typeof b !== 'object') return null;
  if (typeof b.type === 'string' && b.data?.email_id) {   // Resend
    if (b.type === 'email.delivered') return { id: String(b.data.email_id), event: 'delivered' };
    if (b.type === 'email.bounced' || b.type === 'email.complained') return { id: String(b.data.email_id), event: 'bounced' };
    return null;
  }
  const id = b['message-id'] ?? b.messageId;   // Brevo
  if (typeof b.event === 'string' && id) {
    if (b.event === 'delivered') return { id: String(id), event: 'delivered' };
    if (['hard_bounce', 'blocked', 'invalid_email', 'spam'].includes(b.event)) return { id: String(id), event: 'bounced' };
  }
  return null;
}

// Svix signature check (Resend signs every webhook with Svix). Secret looks like "whsec_<base64>".
// signed content = `${svix-id}.${svix-timestamp}.${raw body}`, HMAC-SHA256, base64; header holds "v1,<sig> v1,<sig>".
export async function verifySvix(rawBody: string, headers: Headers, secret: string, nowSec = Math.floor(Date.now() / 1000), toleranceSec = 300): Promise<boolean> {
  const id = headers.get('svix-id') || '', ts = headers.get('svix-timestamp') || '', sigHeader = headers.get('svix-signature') || '';
  if (!id || !ts || !sigHeader || !secret) return false;
  const t = Number(ts); if (!Number.isFinite(t) || Math.abs(nowSec - t) > toleranceSec) return false;
  let keyBytes: Uint8Array;
  try { const raw = secret.startsWith('whsec_') ? secret.slice(6) : secret; keyBytes = Uint8Array.from(atob(raw), (c) => c.charCodeAt(0)); } catch { return false; }
  if (keyBytes.length < 16) return false;
  const key = await crypto.subtle.importKey('raw', keyBytes, { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  const mac = new Uint8Array(await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(`${id}.${ts}.${rawBody}`)));
  let bin = ''; for (const b of mac) bin += String.fromCharCode(b);
  const expected = btoa(bin);
  let ok = false;
  for (const part of sigHeader.split(' ')) { const [ver, sig] = part.split(','); if (ver === 'v1' && sig && safeEqual(sig, expected)) ok = true; }
  return ok;
}

export async function handleWebhook(req: Request, deps: EmailDeps): Promise<Response> {
  if (req.method !== 'POST') return json(req, deps, 405, { error: 'method_not_allowed' });
  const provider = (deps.env.get('EMAIL_PROVIDER') || '').toLowerCase();
  let raw: string; try { raw = await req.text(); } catch { return json(req, deps, 400, { error: 'invalid_request' }); }
  if (raw.length > 20000) return json(req, deps, 400, { error: 'invalid_request' });
  if (provider === 'resend') {
    // Resend: real provider signature (Svix). The URL secret is not accepted as a substitute.
    const sec = deps.env.get('RESEND_WEBHOOK_SECRET') || '';
    if (sec.length < 16) return json(req, deps, 503, { error: 'webhook_not_configured' });
    if (!(await verifySvix(raw, req.headers, sec))) return json(req, deps, 401, { error: 'unauthorized' });
  } else {
    // Brevo does not sign webhooks: long random secret in the URL, compared in constant time.
    const want = deps.env.get('EMAIL_WEBHOOK_SECRET') || '';
    if (want.length < 16) return json(req, deps, 503, { error: 'webhook_not_configured' });
    const got = new URL(req.url).searchParams.get('secret') || '';
    if (!safeEqual(got, want)) return json(req, deps, 401, { error: 'unauthorized' });
  }
  let body: any; try { body = JSON.parse(raw); } catch { return json(req, deps, 400, { error: 'invalid_request' }); }
  const ev = mapProviderEvent(body);
  if (!ev) return json(req, deps, 200, { ignored: true });
  const r = await deps.rpc('email_apply_event', { p_message_id: ev.id, p_event: ev.event });
  if (r.error) return json(req, deps, 500, { error: 'db_error' });
  return json(req, deps, 200, { updated: r.data });
}
