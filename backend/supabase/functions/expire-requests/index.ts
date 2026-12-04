// Optional scheduled Edge Function — expire contact requests after 14 days.
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

Deno.serve(async () => {
  const url = Deno.env.get('SUPABASE_URL')!;
  const key = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
  const supabase = createClient(url, key);
  const { data, error } = await supabase.rpc('expire_stale_requests');
  if (error) {
    return new Response(JSON.stringify({ error: error.message }), { status: 500 });
  }
  return new Response(JSON.stringify({ expired: data }), {
    headers: { 'Content-Type': 'application/json' },
  });
});
