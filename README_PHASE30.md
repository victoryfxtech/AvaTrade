# SmartTrade Phase 30 — Risk, Compliance & Audit Center

## Included
- `admin-risk-audit.html` — administrator-only risk/compliance/audit workspace
- `admin-risk-audit.sql` — secure audit table + protected RPCs
- Updated `admin-dashboard.html` — Risk & Audit Center quick operation

## Supabase
Run `admin-risk-audit.sql` once in the Supabase SQL Editor.
Expected result: `Success. No rows returned`.

The SQL uses `support_is_admin()` and SECURITY DEFINER RPCs. No service-role key belongs in the browser.

## Deployment
Deploy the entire SmartTrade ZIP to Vercel.

## Verification
1. Admin opens Risk & Audit Center.
2. KPI/risk/compliance sections load.
3. Date/status/symbol filters update.
4. CSV export works.
5. Client direct access to `/admin-risk-audit.html` is denied.
6. Trading, Analytics, Client Management, Support and Client Dashboard remain functional.

Risk indicators are operational heuristics for this paper-trading demo and are not legal/regulatory advice.