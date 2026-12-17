// Small, dependency-free Paystack helpers. They take `fetch` as a parameter so they can be tested without the network.
// The secret key is passed in by the caller (read from Edge Function secrets) and is never logged or returned.

const API = 'https://api.paystack.co';

export interface PaystackTransaction {
  status: string;            // 'success' | 'failed' | 'abandoned' | 'ongoing' | 'pending' | 'queued' | 'reversed'
  reference: string;
  amount: number;            // kobo
  currency: string;
  fees?: number | null;      // kobo, the fee Paystack actually charged
  paid_at?: string | null;
  channel?: string | null;
  customer?: { email?: string | null } | null;
}

export class PaystackError extends Error {
  httpStatus: number;
  constructor(message: string, httpStatus: number) { super(message); this.httpStatus = httpStatus; }
}

async function call(fetchFn: typeof fetch, secret: string, path: string, init: { method: string; body?: string }) {
  const res = await fetchFn(API + path, {
    method: init.method,
    headers: { Authorization: 'Bearer ' + secret, 'Content-Type': 'application/json' },
    body: init.body,
  });
  let json: any = null;
  try { json = await res.json(); } catch { /* non-JSON body */ }
  return { httpStatus: res.status, json };
}

export async function initializeTransaction(fetchFn: typeof fetch, secret: string, p: {
  email: string; amountKobo: number; currency: string; reference: string; callbackUrl: string; metadata: Record<string, unknown>;
}): Promise<{ authorization_url: string; access_code: string; reference: string }> {
  const { httpStatus, json } = await call(fetchFn, secret, '/transaction/initialize', {
    method: 'POST',
    body: JSON.stringify({ email: p.email, amount: p.amountKobo, currency: p.currency, reference: p.reference, callback_url: p.callbackUrl, metadata: p.metadata }),
  });
  if (!json || json.status !== true || !json.data || !json.data.authorization_url || !json.data.access_code) {
    throw new PaystackError('initialize_failed', httpStatus);
  }
  if (json.data.reference && json.data.reference !== p.reference) throw new PaystackError('reference_mismatch', httpStatus);
  return { authorization_url: String(json.data.authorization_url), access_code: String(json.data.access_code), reference: p.reference };
}

// Returns null when Paystack does not know the reference (customer never reached the checkout page).
export async function verifyTransaction(fetchFn: typeof fetch, secret: string, reference: string): Promise<PaystackTransaction | null> {
  const { httpStatus, json } = await call(fetchFn, secret, '/transaction/verify/' + encodeURIComponent(reference), { method: 'GET' });
  if (httpStatus === 404) return null;
  if (!json) throw new PaystackError('verify_unreachable', httpStatus);
  if (json.status !== true || !json.data) {
    if (httpStatus >= 500) throw new PaystackError('verify_unreachable', httpStatus);
    return null;
  }
  const d = json.data;
  return {
    status: String(d.status), reference: String(d.reference), amount: Number(d.amount), currency: String(d.currency),
    fees: d.fees === null || d.fees === undefined ? null : Number(d.fees), paid_at: d.paid_at ?? null, channel: d.channel ?? null,
    customer: d.customer ? { email: d.customer.email ?? null } : null,
  };
}

// Paystack signs the RAW request body with HMAC-SHA512 using the secret key; the hex digest is in x-paystack-signature.
export async function hmacSha512Hex(secret: string, body: string): Promise<string> {
  const enc = new TextEncoder();
  const key = await crypto.subtle.importKey('raw', enc.encode(secret), { name: 'HMAC', hash: 'SHA-512' }, false, ['sign']);
  const sig = new Uint8Array(await crypto.subtle.sign('HMAC', key, enc.encode(body)));
  return Array.from(sig).map((b) => b.toString(16).padStart(2, '0')).join('');
}

export function timingSafeEqualStr(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

export async function signatureIsValid(secret: string, rawBody: string, header: string | null): Promise<boolean> {
  if (!secret || !header) return false;
  const expected = await hmacSha512Hex(secret, rawBody);
  return timingSafeEqualStr(expected, header.trim().toLowerCase());
}
