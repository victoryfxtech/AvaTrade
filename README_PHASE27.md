# SmartTrade Phase 27 — Secure Admin Client & Account Management

## What changed
- Added `admin-clients.html`, a mobile-responsive administrator-only client management workspace.
- Added secure Supabase RPC migration `admin-client-management.sql`.
- Admins can review registered client email, user ID, demo account status, balance, available balance, sign-in/activity timestamps and transaction counts.
- Admins can open an individual client detail view with the demo account snapshot and up to 100 most recent transactions.
- Added Client Management to the Admin Operations Center quick actions.
- Existing Support Console, client dashboard, authentication, RLS and paper-trading behavior are preserved.

## Security design
The browser never receives a Supabase service-role key. The new RPCs are `SECURITY DEFINER`, explicitly revoke execution from `PUBLIC`, grant execution only to `authenticated`, and check the existing `public.support_is_admin()` function before returning privileged client data.

The RPCs are:
- `public.admin_list_clients()`
- `public.admin_get_client_details(uuid)`

## Required Supabase step
Before using Client Management, run the entire contents of `admin-client-management.sql` once in the Supabase SQL Editor.

Do not paste Markdown, HTML, or citation markers into the SQL Editor. Run only the SQL file contents.

## Deployment
Deploy the entire ZIP as the Vercel project root. Do not deploy `admin-clients.html` alone because it depends on the shared `assets/` directory.

## Phase 27 verification
1. Run `admin-client-management.sql` successfully.
2. Sign in with an administrator account.
3. Open Admin Operations Center → Client Management.
4. Confirm the client directory loads.
5. Search for a client email.
6. Open a client and confirm account information and recent transactions appear.
7. Sign out.
8. Sign in as a normal client and attempt `/admin-clients.html`; access must be denied.
9. Confirm Support Console and Client Dashboard still work.

This remains a paper-trading platform demo and does not implement real-money custody, withdrawals, brokerage execution, or compliance.