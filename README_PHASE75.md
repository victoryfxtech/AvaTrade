# SmartTrade Phase 75 — Functional Dedicated Client Pages

The dedicated client pages now use the existing authenticated SmartTrade RPC layer instead of placeholder content.

- Portfolio: live wallet balances, open-order count and completed fills.
- Orders: live order list, execution fills and authenticated order cancellation.
- Watchlist: persistent browser watchlist, live quote refresh and Trade links.
- Notifications: server-side notifications, mark-read, mark-all-read and clear.
- Settings: authenticated profile editing and notification preference persistence, plus links to Security and Verification Centers.

The implementation does not add service-role credentials to browser code and keeps real-money wallet/order functions behind the existing Supabase RPC layer.


## Portfolio service dependency
Portfolio requires the Phase 73 database functions `client_list_live_wallets`, `client_list_live_orders`, and `client_list_live_trade_fills`. If the page reports an unavailable service, run `phase73-execution-engine.sql` in the Supabase SQL Editor after Phase 72, then refresh. The portfolio page now reports which service is unavailable instead of hiding all portfolio data.