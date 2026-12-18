# SmartTrade Phase 70 — Withdrawal Reservation & Admin Settlement

## Scope
Phase 70 adds a live-asset withdrawal request workflow with atomic reservation and a manual custody settlement boundary.

### Client flow
1. User selects asset/network, destination address, amount and fee.
2. `client_request_live_withdrawal()` locks the live wallet, verifies available balance, subtracts the total debit from `available_balance`, creates the withdrawal, and writes one `withdrawal_reserved` ledger entry in one transaction.
3. User sees the request in withdrawal history.

### Admin flow
- `pending -> approved`: reservation remains held; operator can perform required custody/compliance checks.
- `pending -> rejected`: reservation is released atomically and a `withdrawal_released` ledger entry is written.
- `approved -> completed`: only after funds have actually been sent; requires a blockchain TxID. The total debit is removed from wallet `balance` and a `withdrawal_completed` ledger entry is written atomically.

## Security / accounting
- Client cannot directly write withdrawal or ledger tables.
- Wallet row is locked during reservation/settlement.
- Withdrawal TxID is unique when present.
- Lifecycle transitions are server-side and idempotency is protected by unique ledger indexes.
- No private keys are stored in SmartTrade.
- SmartTrade does not broadcast blockchain transactions in this phase.
- No FX conversion is performed.

## Deployment
1. Run `phase70-withdrawals.sql` in Supabase SQL Editor after Phase 69.
2. Deploy the complete Phase 70 package to Vercel.
3. Test with a controlled wallet/account before production use.

## Test checklist
- Fund a test live asset wallet.
- Request a withdrawal smaller than available balance.
- Confirm available balance decreases by amount + fee immediately.
- Confirm one `withdrawal_reserved` ledger entry exists.
- Approve the request; confirm no second reservation occurs.
- Reject a separate pending request; confirm available balance is restored exactly once and one release entry exists.
- For an approved request, send funds through the approved custody process, then mark completed with the actual blockchain TxID.
- Confirm wallet total balance decreases by amount + fee only on completion.
- Attempt a second completion; it must fail.
- Run `admin_reconcile_live_withdrawals()` and confirm every lifecycle is reconciled.

## Operational boundary
This is not an automated blockchain custody system. Before accepting production withdrawals, the operator should implement appropriate custody, authorization, sanctions/AML, address-screening, transaction-limit, approval, monitoring, reconciliation, and legal/regulatory controls.