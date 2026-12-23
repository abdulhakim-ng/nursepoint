// email-webhook - Supabase Edge Function. Secrets (EMAIL_PROVIDER, EMAIL_API_KEY, EMAIL_FROM_ADDRESS, EMAIL_FROM_NAME, EMAIL_WEBHOOK_SECRET, SITE_URL, ALLOWED_ORIGINS) come from
// Edge Function secrets. SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are injected by Supabase itself; they never appear in the website or in GitHub.
import { createClient } from 'npm:@supabase/supabase-js@2';
import { handleWebhook } from '../_shared/email.ts';

const admin = createClient(Deno.env.get('SUPABASE_URL') ?? '', Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '', { auth: { persistSession: false, autoRefreshToken: false } });

Deno.serve((req: Request) => handleWebhook(req, {
  env: { get: (k: string) => Deno.env.get(k) },
  fetch,
  getUser: async (jwt: string) => {
    const { data, error } = await admin.auth.getUser(jwt);
    return error || !data.user ? null : { id: data.user.id, email: data.user.email ?? '' };
  },
  rpc: (name: string, args: Record<string, unknown>) => admin.rpc(name, args) as any,
}));
