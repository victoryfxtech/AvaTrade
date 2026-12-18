# SmartTrade Phase 72 — Live Order Management & Execution Queue

## Purpose
Adds a separate live spot order-management surface while keeping demo/paper trading intact.

## Supported live order pairs
- BTC/USDT
- ETH/USDT

## Included
- Authenticated client live-order intent form.
- Server-side validation of symbol, side, type, quantity and current reference price.
- Server-side validation of the relevant live wallet and available balance.
- Client order history and cancellation before execution submission.
- Admin order queue RPCs.
- Admin transition from `pending_execution` to `submitted` or `rejected`.
- Execution reference and optional execution TxID capture.
- Mobile-responsive live trading section.

## Safety boundary
This release does **not** execute trades, reserve/debit customer funds, match orders, or connect private keys to an exchange. A live execution adapter must be integrated and independently tested before an order can be treated as filled.

## Supabase
Run `phase72-live-orders.sql` in SQL Editor after Phase 69/70 migrations.

## Vercel
Deploy the entire Phase 72 project package.

## Test
1. Sign in with a controlled account.
2. Ensure a funded live wallet exists.
3. Open Trade → Live Spot Workspace.
4. Submit BTC/USDT or ETH/USDT order intent.
5. Confirm it appears as `pending_execution`.
6. Cancel it and confirm it becomes `cancelled`.
7. Admin can submit it for execution review or reject it.
8. Confirm no wallet balance or ledger entry changes from this Phase 72 flow.
9. Continue using the existing Demo/Paper ticket separately.