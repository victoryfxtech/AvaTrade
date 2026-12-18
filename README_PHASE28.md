# SmartTrade Phase 28 — Secure Trading & Transaction Operations

## What changed
- Added `admin-trading.html`, a mobile-responsive administrator-only trading/transaction operations workspace.
- Added `admin-trading.sql`, a secure `SECURITY DEFINER` RPC for filtered transaction operations.
- Added search by client email, user ID or symbol.
- Added Buy/Sell, status, symbol and date filters.
- Added transaction counts, buy/sell value summaries and active-client counts.
- Added pagination in 100-record pages, with a 1,000-record server-side maximum per query.
- Added transaction detail view.
- Added links from Admin Operations and Client Management.
- Client Management accepts `admin-clients.html?user_id=<uuid>` for direct client drill-down.

## Security
- Browser uses only the existing Supabase publishable/anon key.
- The new RPC checks `public.support_is_admin()` before returning transaction data.
- Execution is revoked from `PUBLIC` and granted only to `authenticated`.
- No service-role key is included in any frontend file.
- Existing RLS and support authorization are preserved.

## Required Supabase step — FIXED
The first Phase 28 SQL could fail with PostgreSQL `42P13: return type mismatch in function declared to return record` if a function with the same input signature already existed with a different return type.

This fixed migration first runs:

`drop function if exists public.admin_list_transactions(text,text,text,text,timestamptz,timestamptz,integer,integer);`

and then creates the exact Phase 28 function definition.

Run the entire contents of `admin-trading.sql` once in the Supabase SQL Editor.
Run only the SQL file contents; do not paste Markdown or citation markers.

## Deployment
Deploy the entire ZIP as the Vercel project root. Do not deploy only `admin-trading.html` because it depends on the shared `assets/` directory.

## Verification
1. Run the fixed `admin-trading.sql` successfully.
2. Sign in as an administrator.
3. Open Admin Operations → Trading Operations.
4. Confirm transaction activity loads.
5. Test search, Buy/Sell, status, symbol and date filters.
6. Test Previous/Next pagination.
7. Open a transaction detail.
8. Use the client link/Client Management navigation.
9. Sign out and verify a normal client cannot access `/admin-trading.html`.
10. Confirm Support Console and Client Dashboard still work.

This remains a paper-trading platform demo and does not implement real-money execution, custody, withdrawals or brokerage compliance.