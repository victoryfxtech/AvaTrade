# SmartTrade Phase 69 — Verified Balance Credit

## What changed
- Added `live_wallets` for asset-denominated live balances, separate from demo/paper `accounts`.
- Added `live_wallet_ledger` with a unique `deposit_id` idempotency guard.
- Replaced `admin_review_crypto_deposit(...)` with an atomic approval workflow.
- Approval now:
  1. locks the deposit;
  2. requires the deposit to be `under_review`;
  3. creates/locks the user's asset wallet;
  4. credits exactly the verified crypto amount;
  5. writes one immutable ledger credit;
  6. marks the deposit approved;
  7. records the review/audit event;
  8. commits everything as one transaction.
- Added `client_list_live_wallets()` for authenticated read-only wallet display.
- Added `admin_reconcile_deposit_credits()` for reconciliation.
- Updated the admin deposit screen to clearly report when an approval creates a live-wallet credit.
- Updated `wallet.html` to display verified live asset balances without mixing them into paper-trading balances.

## Important accounting boundary
No USD/crypto conversion is performed. A verified 100 USDT deposit credits **100 USDT**, not $100 USD or any other currency. This avoids inventing an exchange rate inside the deposit approval function.

## Deployment order
1. Run `phase69-verified-balance-credit.sql` in Supabase SQL Editor.
2. Verify the SQL transaction completes successfully.
3. Deploy the complete SmartTrade Phase 69 package to Vercel.
4. Use a controlled test deposit and verify the wallet/ledger/reconciliation results before accepting production funds.

## Existing approved deposits
Phase 69 intentionally does **not** retroactively credit existing Phase 68 approved deposits. Reconcile those records first. Do not manually add credits without a matching ledger entry.

## Test sequence
- Submit deposit -> `pending`.
- Move to `under_review`.
- Approve with verified amount + confirmations + note.
- Confirm one `live_wallet_ledger` row exists for the deposit.
- Confirm the user's live asset wallet increased by exactly the verified amount.
- Confirm the deposit is `approved`.
- Attempt a second approval; it must fail.
- Run `admin_reconcile_deposit_credits()` and confirm `is_reconciled = true`.
- Reject a separate deposit and confirm no ledger credit is created.