# SmartTrade Phase 35 — Advanced Client Profile & Identity Center

## SQL
Run `client-profile.sql` in Supabase SQL Editor first. Expected result: `Success. No rows returned`.

## Deploy
Deploy the complete package to Vercel after SQL succeeds.

## Client verification
1. Sign in as a normal client.
2. Open Account & Settings → Open Identity Center.
3. Confirm account identity information loads.
4. Edit display name/phone/country/time zone and save.
5. Refresh and confirm values persist.
6. Sign out/in and confirm the values remain.

## Security
- Client profile rows are protected by RLS and scoped to `auth.uid()`.
- Client read/update RPCs are authenticated and user-scoped.
- No service-role key is used in browser code.