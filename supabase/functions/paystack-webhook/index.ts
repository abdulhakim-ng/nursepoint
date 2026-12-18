// Paystack webhook - Supabase Edge Function. Deploy with JWT verification OFF (Paystack cannot send a Supabase JWT);
// authenticity is proven by the x-paystack-signature HMAC-SHA512 check inside handleWebhook.
import { createClient } from 'npm:@supabase/supabase-js@2';
import { handleWebhook } from '../_shared/handlers.ts';

const admin = createClient(Deno.env.get('SUPABASE_URL') ?? '', Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '', { auth: { persistSession: false, autoRefreshToken: false } });

Deno.serve((req: Request) => handleWebhook(req, {
  env: { get: (k: string) => Deno.env.get(k) },
  fetch,
  getUser: async () => null,
  rpc: (name: string, args: Record<string, unknown>) => admin.rpc(name, args) as any,
}));
