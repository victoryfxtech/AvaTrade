# SmartTrade Phase 58 — Advanced Dashboard Visualization & Client Experience

Phase 58 builds on Phase 57 and improves the client dashboard's visual decision-support layer without changing the backend.

## Included
- Portfolio allocation donut visualization derived only from current open-position values.
- Allocation legend with percentage and market value.
- 28-day completed-paper-trade activity heatmap.
- Explicit labeling that activity is not historical account-equity performance.
- Responsive visualization layouts for tablet and mobile screens.
- Existing Phase 55 live-market data status retained.
- Existing Phase 56 workspace controls retained.
- Existing Phase 57 position/order intelligence retained.

## Data integrity
No synthetic prices, fabricated returns, or invented equity history are introduced. Historical account performance is not visualized because the current client data model does not provide a stored equity time series.

## Backend safety
No changes to Supabase schema, RLS policies, RPC/functions, authentication, market-data service, or paper-trading authorization/execution logic.

## Deployment
Deploy the complete project ZIP to Vercel.