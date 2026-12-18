# SmartTrade Phase 73 — Controlled Spot Execution Engine

## What this phase adds
- Atomic live-order fund reservation at order submission.
- Reservation tracking on each live wallet with `available_balance + reserved_balance = balance`.
- Atomic controlled spot fills for BTC/USDT and ETH/USDT.
- Partial fills and average execution price.
- Quote-asset trading fees (default 10 bps, admin-configurable 0–1000 bps).
- Atomic wallet debit/credit + ledger entries + fill record + order-state update.
- Idempotent execution references to prevent duplicate fills.
- Safe cancellation/rejection that releases remaining reservations.
- Patched Phase 70 withdrawal lifecycle so withdrawal reservations participate in the same wallet accounting invariant.
- Client fill history RPC and admin fill/reconciliation RPCs.
- Admin-only controlled execution console.

## Critical boundary
This phase is **not an external exchange integration**. It does not send orders to Binance, Bybit, Coinbase, a broker, or a blockchain, and it does not store or use private keys. The admin console records a controlled internal fill and settles SmartTrade's internal live-asset wallets.

Do not describe a controlled fill as a blockchain/exchange execution unless a separately audited execution adapter has actually completed that external transaction and supplied a verifiable reference.

## Supabase deployment
Run `phase73-execution-engine.sql` in Supabase SQL Editor **after Phase 72**. The migration backfills reserved withdrawal amounts from Phase 70 and replaces the Phase 70 withdrawal RPCs so the new reservation invariant remains consistent.

## Vercel deployment
Deploy the entire Phase 73 project package, not just one HTML file.

## Controlled test sequence
1. Use a dedicated test client account with known live USDT/BTC/ETH balances.
2. Confirm a live wallet satisfies `balance = available_balance + reserved_balance`.
3. Place a BTC/USDT or ETH/USDT order from Trade → Live Spot Workspace.
4. Confirm the order is created and its reservation reduces `available_balance` while increasing `reserved_balance`.
5. Admin opens `admin-live-execution.html`, selects the order, and executes a small controlled fill.
6. Verify both asset wallets and the live ledger changed atomically.
7. Execute a second partial fill with a different execution reference; verify cumulative filled quantity and average price.
8. Reject/cancel an order with a remaining reservation and verify the reservation is released.
9. Attempt the same execution reference twice; the duplicate must fail without a second settlement.
10. Run `admin_reconcile_live_trading()` and verify zero accounting issues.
11. Run the existing withdrawal reconciliation and verify Phase 70 withdrawals remain consistent.

## Production gate
Before customer-money trading is enabled, add and independently test an external execution adapter, market/order-book safeguards, slippage limits, rate limits, KYC/AML and sanctions controls where required, operational reconciliation, monitoring/alerts, incident controls, and legal/regulatory review for the jurisdictions served.