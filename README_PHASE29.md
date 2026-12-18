# SmartTrade Phase 29 — Advanced Admin Analytics & Reporting

## What was added
- `admin-analytics.html` — administrator-only analytics dashboard.
- `admin-analytics.sql` — protected Supabase RPC for aggregated analytics.
- Admin Operations quick link to Analytics & Reporting.
- Date presets: 7 days, 30 days, 90 days, 12 months, all available, plus custom start/end dates.
- KPIs for transaction count, total volume, active clients and buy/sell volume.
- Daily trading-volume trend.
- Top-symbol ranking.
- Completed/pending/cancelled status health.
- Client-side CSV export of the displayed analytics report.
- Fail-closed admin authorization using the existing `support_is_admin()` function.

## Database setup
Run `admin-analytics.sql` once in the Supabase SQL Editor. It uses `SECURITY DEFINER`, `set search_path = public, auth`, checks `support_is_admin()`, revokes PUBLIC execution, and grants execution only to authenticated users.

Do not add a service-role key to browser code.

## Deployment
Upload the full ZIP to Vercel as a new deployment, preserving the existing project files.

## Verification
1. Log in as an admin.
2. Open Admin Operations → Analytics & Reporting.
3. Confirm KPIs and charts load.
4. Change date presets and apply a custom date range.
5. Confirm top symbols and status health update.
6. Click Export CSV and confirm the report downloads.
7. Log in as a normal client and directly open `/admin-analytics.html`; access must be denied and no analytics data loaded.
8. Confirm Client Dashboard, Support Center, Admin Support and Trading Operations still work.