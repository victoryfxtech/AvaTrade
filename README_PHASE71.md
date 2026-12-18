# SmartTrade Phase 71 — Client Workspace Separation

## Purpose
Clarifies the client dashboard so Demo/Paper Trading and Live Assets are visibly separate.

## Changes
- Dashboard Open Account now routes to Trading Accounts instead of opening a misleading demo sign-in modal.
- Added Live Asset Workspace to the dashboard using `client_list_live_wallets()`.
- Added explicit Demo/Paper vs Live Assets mode cards.
- Updated Trading Accounts copy and comparison table.
- Added mobile-responsive Phase 71 styling.
- No live order execution is enabled; `trade.html` remains paper trading.

## Deployment
Deploy the entire project package to Vercel. No new SQL migration is required for this phase because it uses the Phase 69 live-wallet RPC already deployed.

## Validation
1. Sign in.
2. Dashboard shows Demo/Paper Trading separately from Live Assets.
3. Approved live-wallet balances appear in the Live Asset Workspace.
4. Open Account goes to Trading Accounts.
5. Demo Trade continues to show simulated funds.
6. Assets opens the live wallet/deposit/withdrawal workspace.