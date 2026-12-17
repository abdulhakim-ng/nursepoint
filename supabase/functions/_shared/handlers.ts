// Request handlers for the three Paystack Edge Functions. All outside access (Supabase, Paystack, secrets) is injected
// through `Deps`, so the same code runs in Supabase Edge Functions (Deno) and in the local test harness (Node).
//
// SECURITY RULES implemented here
//  * The browser only ever sends { book_id, purchase_type } or { reference }. Prices, fees, e-mail and student id are
//    taken from the database / the verified session, never from the request body.
//  * Access is granted ONLY by the database function record_verified_payment, and only with data returned by
//    Paystack's own verify API. A redirect, a query string or a webhook body alone never grants anything.
//  * The Paystack secret key comes from Edge Function secrets (env). It is never logged and never returned.

import { initializeTransaction, verifyTransaction, signatureIsValid, PaystackError } from './paystack.ts';

export interface Deps {
  env: { get(name: string): string | undefined };
  fetch: typeof fetch;
  getUser(jwt: string): Promise<{ id: string; email: string } | null>;
  rpc(name: string, args: Record<string, unknown>): Promise<{ data: any; error: { message: string; code?: string } | null }>;
}

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const REFERENCE = /^NPA-[A-Z0-9]{32}$/;
const DEFAULT_SITE = 'https://abdulhakim-ng.github.io/nursepoint';

function corsHeaders(req: Request, deps: Deps): Record<string, string> {
  const allowed = (deps.env.get('ALLOWED_ORIGINS') || 'https://abdulhakim-ng.github.io').split(',').map((s) => s.trim()).filter(Boolean);
  const origin = req.headers.get('origin') || '';
  const h: Record<string, string> = { 'Vary': 'Origin', 'Access-Control-Allow-Headers': 'authorization, apikey, content-type, x-client-info', 'Access-Control-Allow-Methods': 'POST, OPTIONS' };
  if (allowed.includes(origin)) h['Access-Control-Allow-Origin'] = origin;
  return h;
}

function json(req: Request, deps: Deps, status: number, body: Record<string, unknown>): Response {
  return new Response(JSON.stringify(body), { status, headers: { ...corsHeaders(req, deps), 'Content-Type': 'application/json', 'Cache-Control': 'no-store' } });
}

const INIT_ERRORS: Record<string, [number, string]> = {
  payments_disabled: [503, 'Online payments are not open yet.'],
  live_mode_not_approved: [403, 'Live payments have not been approved by the owner.'],
  student_not_active: [403, 'Your account is not active.'],
  book_not_available: [404, 'This book is not available to you.'],
  product_not_offered: [409, 'This option is not offered for this book.'],
  free_product: [409, 'This option is free. No payment is needed.'],
  already_owned: [409, 'You already have this access.'],
  invalid_type: [400, 'Invalid purchase type.'],
};

function mapDbError(message: string, table: Record<string, [number, string]>): [number, string] {
  for (const k of Object.keys(table)) if (message.includes(k)) return table[k];
  return [500, 'Something went wrong. Please try again.'];
}

async function authenticate(req: Request, deps: Deps) {
  const h = req.headers.get('authorization') || '';
  const m = /^Bearer\s+(.+)$/i.exec(h);
  if (!m) return null;
  return await deps.getUser(m[1].trim());
}

async function readJson(req: Request): Promise<any | null> {
  try { const t = await req.text(); if (t.length > 4000) return null; const j = JSON.parse(t); return j && typeof j === 'object' ? j : null; } catch { return null; }
}

// ---------------------------------------------------------------------------------------------------------------------
export async function handleInitialize(req: Request, deps: Deps): Promise<Response> {
  if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: corsHeaders(req, deps) });
  if (req.method !== 'POST') return json(req, deps, 405, { ok: false, error: 'method_not_allowed' });
  const user = await authenticate(req, deps);
  if (!user) return json(req, deps, 401, { ok: false, error: 'not_authenticated', message: 'Please log in again.' });

  const body = await readJson(req);
  const bookId = body && typeof body.book_id === 'string' ? body.book_id : '';
  const type = body && typeof body.purchase_type === 'string' ? body.purchase_type : '';
  if (!UUID.test(bookId) || (type !== 'read_online' && type !== 'download')) {
    return json(req, deps, 400, { ok: false, error: 'invalid_request', message: 'Invalid request.' });
  }

  const secret = deps.env.get('PAYSTACK_SECRET_KEY') || '';
  if (!/^sk_(test|live)_[A-Za-z0-9]+$/.test(secret)) {
    return json(req, deps, 503, { ok: false, error: 'payments_not_configured', message: 'Online payments are not set up yet.' });
  }

  // The database decides the price, the fee and whether this student may buy this product.
  const created = await deps.rpc('create_payment_intent', { p_student_id: user.id, p_book_id: bookId, p_type: type, p_live_key: secret.startsWith('sk_live_') });
  if (created.error) {
    const [status, message] = mapDbError(created.error.message || '', INIT_ERRORS);
    return json(req, deps, status, { ok: false, error: 'not_allowed', message });
  }
  const intent = created.data;
  if (intent.reused && intent.authorization_url) {
    return json(req, deps, 200, { ok: true, reused: true, reference: intent.reference, authorization_url: intent.authorization_url });
  }

  const site = (deps.env.get('SITE_URL') || DEFAULT_SITE).replace(/\/+$/, '');
  try {
    const tx = await initializeTransaction(deps.fetch, secret, {
      email: intent.email, amountKobo: intent.total_kobo, currency: 'NGN', reference: intent.reference,
      callbackUrl: site + '/payment-result.html?reference=' + encodeURIComponent(intent.reference),
      metadata: { purchase_type: type, book_id: bookId, student_id: user.id },
    });
    await deps.rpc('attach_payment_gateway', { p_reference: intent.reference, p_access_code: tx.access_code, p_authorization_url: tx.authorization_url });
    return json(req, deps, 200, { ok: true, reused: false, reference: intent.reference, authorization_url: tx.authorization_url });
  } catch (e) {
    const why = e instanceof PaystackError ? e.message : 'paystack_unreachable';
    await deps.rpc('mark_payment_init_failed', { p_reference: intent.reference, p_reason: why });
    return json(req, deps, 502, { ok: false, error: 'gateway_error', message: 'We could not start the payment. Please try again.' });
  }
}

// ---------------------------------------------------------------------------------------------------------------------
// Called by payment-result.html after Paystack redirects the student back. The redirect itself proves nothing:
// this function asks Paystack directly.
export async function handleVerify(req: Request, deps: Deps): Promise<Response> {
  if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: corsHeaders(req, deps) });
  if (req.method !== 'POST') return json(req, deps, 405, { ok: false, error: 'method_not_allowed' });
  const user = await authenticate(req, deps);
  if (!user) return json(req, deps, 401, { ok: false, error: 'not_authenticated', message: 'Please log in again.' });

  const body = await readJson(req);
  const reference = body && typeof body.reference === 'string' ? body.reference : '';
  if (!REFERENCE.test(reference)) return json(req, deps, 400, { ok: false, error: 'invalid_reference', message: 'Invalid payment reference.' });

  const own = await deps.rpc('payment_for_student', { p_reference: reference, p_student_id: user.id });
  if (own.error) return json(req, deps, 404, { ok: false, error: 'not_found', message: 'Payment not found.' });
  const current = own.data;
  if (current.payment_status === 'successful' || current.payment_status === 'refunded') {
    return json(req, deps, 200, { ok: true, result: 'already_processed', payment: current });
  }

  const secret = deps.env.get('PAYSTACK_SECRET_KEY') || '';
  if (!secret) return json(req, deps, 503, { ok: false, error: 'payments_not_configured', message: 'Online payments are not set up yet.' });

  let tx;
  try { tx = await verifyTransaction(deps.fetch, secret, reference); }
  catch { return json(req, deps, 502, { ok: false, error: 'gateway_error', message: 'We could not reach Paystack. Please check again in a moment.' }); }
  if (!tx) return json(req, deps, 200, { ok: true, result: 'pending', payment: current });
  if (tx.reference !== reference) return json(req, deps, 502, { ok: false, error: 'gateway_error', message: 'Unexpected response from Paystack.' });

  const rec = await deps.rpc('record_verified_payment', {
    p_reference: reference, p_gateway_status: tx.status, p_amount_kobo: tx.amount, p_currency: tx.currency, p_fees_kobo: tx.fees ?? null,
    p_email: tx.customer?.email ?? null, p_paid_at: tx.paid_at ?? null, p_channel: tx.channel ?? null, p_source: 'verify',
  });
  if (rec.error) return json(req, deps, 500, { ok: false, error: 'record_failed', message: 'Something went wrong. Please contact support with your reference.' });
  const after = await deps.rpc('payment_for_student', { p_reference: reference, p_student_id: user.id });
  return json(req, deps, 200, { ok: true, result: rec.data.result, payment: after.error ? current : after.data });
}

// ---------------------------------------------------------------------------------------------------------------------
function pick(o: any, keys: string[]) { const r: Record<string, unknown> = {}; for (const k of keys) if (o && o[k] !== undefined) r[k] = o[k]; return r; }

export async function handleWebhook(req: Request, deps: Deps): Promise<Response> {
  const plain = (status: number, body: Record<string, unknown>) => new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });
  if (req.method !== 'POST') return plain(405, { ok: false });
  const secret = deps.env.get('PAYSTACK_SECRET_KEY') || '';
  const raw = await req.text();
  if (raw.length > 100000) return plain(413, { ok: false });
  // 1. Signature first. Nothing is read from the body, logged or stored before this passes.
  if (!(await signatureIsValid(secret, raw, req.headers.get('x-paystack-signature')))) return plain(401, { ok: false, error: 'invalid_signature' });

  let evt: any;
  try { evt = JSON.parse(raw); } catch { return plain(400, { ok: false }); }
  const event: string = typeof evt.event === 'string' ? evt.event.slice(0, 60) : '';
  const data = evt.data || {};
  const reference: string = String(data.reference || data.transaction_reference || '').slice(0, 120);
  const key = `${event}:${data.id ?? ''}:${reference}`.slice(0, 200);
  if (!event) return plain(400, { ok: false });

  // 2. Idempotency: a duplicate delivery of the same event is acknowledged and skipped.
  const payload = { event, ...pick(data, ['id', 'status', 'reference', 'transaction_reference', 'refund_reference', 'amount', 'currency', 'channel', 'fees', 'paid_at']), customer_email: data.customer?.email ?? null };
  const claim = await deps.rpc('claim_payment_event', { p_key: key, p_type: event, p_reference: reference || null, p_payload: payload });
  if (claim.error) return plain(500, { ok: false });          // Paystack will retry
  if (claim.data !== true) return plain(200, { ok: true, duplicate: true });

  const finish = async (result: string, error: string | null) => { await deps.rpc('finish_payment_event', { p_key: key, p_result: result, p_error: error }); };

  try {
    if (event.startsWith('charge.') && REFERENCE.test(reference)) {
      // The webhook body is NOT trusted for the outcome: ask Paystack, then let the database decide.
      const tx = await verifyTransaction(deps.fetch, secret, reference);
      if (!tx) { await finish('ignored', 'unknown_to_paystack'); return plain(200, { ok: true }); }
      const rec = await deps.rpc('record_verified_payment', {
        p_reference: reference, p_gateway_status: tx.status, p_amount_kobo: tx.amount, p_currency: tx.currency, p_fees_kobo: tx.fees ?? null,
        p_email: tx.customer?.email ?? null, p_paid_at: tx.paid_at ?? null, p_channel: tx.channel ?? null, p_source: 'webhook',
      });
      if (rec.error) {
        if ((rec.error.message || '').includes('unknown_reference')) { await finish('ignored', 'unknown_reference'); return plain(200, { ok: true }); }
        await finish('error', 'record_failed'); return plain(500, { ok: false });
      }
      await finish('processed', rec.data?.result ?? null);
      return plain(200, { ok: true });
    }
    if (event === 'refund.processed' || event === 'refund.failed') {
      const rec = await deps.rpc('apply_refund_event', {
        p_reference: reference, p_status: event === 'refund.processed' ? 'processed' : 'failed',
        p_amount_kobo: Number.isFinite(Number(data.amount)) ? Math.round(Number(data.amount)) : null,
        p_refund_ref: String(data.refund_reference || data.id || '').slice(0, 80),
      });
      if (rec.error) { await finish('error', 'refund_failed'); return plain(500, { ok: false }); }
      await finish('processed', rec.data?.result ?? null);
      return plain(200, { ok: true });
    }
    await finish('ignored', 'event_not_used');
    return plain(200, { ok: true });
  } catch {
    await finish('error', 'exception');
    return plain(500, { ok: false });                        // Paystack retries on non-200
  }
}
