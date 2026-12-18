# SmartTrade — Phase 26 Admin Operations Center

## What changed
- Added `admin-dashboard.html`, a dedicated administrator Operations Center.
- Added secure fail-closed administrator verification using the existing `support_is_admin()` RPC.
- Added support/client operations overview using the existing `support_list_conversations()` RPC and existing RLS.
- Added client conversation search and Open/Closed filtering.
- Added unique-client and open-conversation operational metrics.
- Added read-only market pulse using the existing `market-data` Edge Function and publishable/anon key.
- Added platform health/access indicators.
- Added quick navigation between Operations, Support Console, client dashboard, markets, landing page and authentication.
- Updated administrator login routing so authorized administrators land on `admin-dashboard.html` first.
- Added an Operations link to the existing Support Admin console.
- Preserved existing Supabase authentication, RLS, RPCs, support tables, realtime support and client functionality.

## Security notes
- No service-role key or private Supabase credential was added.
- No RLS policy was weakened or bypassed.
- The Operations Center remains hidden until the existing administrator authorization check succeeds.
- Client financial/account data is intentionally not exposed through new browser-side privilege. A future secure admin RPC can be added separately if full financial operations monitoring is required.

## Deployment
Deploy the entire ZIP as a new Vercel deployment. Do not deploy only one HTML file.

## Test checklist
1. Deploy the ZIP.
2. Sign in with the administrator account.
3. Confirm login opens `admin-dashboard.html`.
4. Confirm Operations shows support conversation metrics and queue.
5. Search and filter the client operations queue.
6. Open Support Console and confirm live support still works.
7. Confirm market pulse loads where the existing market-data service is available.
8. Sign out and sign in as a normal client.
9. Confirm the normal client opens `dashboard.html`.
10. As a normal client, directly opening `admin-dashboard.html` must not reveal operations data and must end at the client dashboard/denied gate.
11. As a normal client, `admin-support.html` must remain protected by its existing fail-closed admin gate.


### Hotfix
- Fixed `admin-dashboard.html` admin authorization check to correctly read the Supabase RPC boolean from `data`.