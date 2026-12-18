import { createClient } from "https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.115.0/+esm";
import { SUPABASE_URL,SUPABASE_ANON_KEY } from "./config.js";
export const supabase=createClient(SUPABASE_URL,SUPABASE_ANON_KEY,{auth:{persistSession:true,autoRefreshToken:true,detectSessionInUrl:true}});


// Resolve the current persisted session without permanently caching the first result.
// A permanent promise cache can become stale after token refresh, sign-out, or a
// mobile browser suspending and restoring the page.
let __sessionCheckInFlight = null;
export async function getStableSession(timeoutMs = 8000) {
  if (__sessionCheckInFlight) return __sessionCheckInFlight;

  __sessionCheckInFlight = (async () => {
    try {
      const current = await supabase.auth.getSession();
      if (current?.data?.session) return current.data.session;

      return await new Promise(resolve => {
        let finished = false;
        let subscription = null;
        const timer = setTimeout(() => finish(null), timeoutMs);
        const finish = (session) => {
          if (finished) return;
          finished = true;
          clearTimeout(timer);
          try { subscription?.unsubscribe?.(); } catch {}
          resolve(session || null);
        };

        const result = supabase.auth.onAuthStateChange((event, session) => {
          if (event === 'INITIAL_SESSION' || event === 'SIGNED_IN' || event === 'TOKEN_REFRESHED' || event === 'SIGNED_OUT') {
            finish(session || null);
          }
        });
        subscription = result?.data?.subscription;

        // Recheck after subscribing to avoid missing a session restored between
        // getSession() and listener registration.
        supabase.auth.getSession().then(({ data, error }) => {
          if (!error && data?.session) finish(data.session);
        }).catch(() => {});
      });
    } finally {
      __sessionCheckInFlight = null;
    }
  })();

  return __sessionCheckInFlight;
}
