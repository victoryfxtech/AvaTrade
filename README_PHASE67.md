# SmartTrade Phase 67 — Manual Crypto Deposit Foundation

Adds a secure manual crypto-deposit submission and administrator verification workflow.

## Supported routes
- USDT — TRC20 — TFJwkcAy1ZmSkTLQWJP7nFMvLCXydCNwFD
- USDT — ERC20 — 0x8a320cd71c81fba0a8a4ea9b441d9f6e0ab86ad5
- BTC — Bitcoin — 1DbXa7aJvTvuBUJkiQsx96PYmAmRAAmQ39
- ETH — Ethereum / ERC20 — 0x8a320cd71c81fba0a8a4ea9b441d9f6e0ab86ad5

## Workflow
Client selects a supported route, sends funds externally, and submits amount + TxID + optional sender address. The submission is pending until an authorized administrator reviews it.

Admin can move a submission through Pending / Under Review / Approved / Rejected and record verified amount, confirmations and notes.

## Important activation boundary
This phase intentionally **does not credit a real-money trading balance**. The approval RPC records the verified deposit and audit event only. A production money-movement/ledger credit path should be enabled only after the applicable regulatory, custody, AML/KYC, accounting and operational controls are established and tested.

## Supabase
Run `manual-deposits.sql` in the Supabase SQL Editor before using the pages.


## Deposit confirmation form update
- Prominent required warnings were added to `deposit.html`.
- Confirmation fields now include authenticated SmartTrade Username / Account ID, cryptocurrency, network, amount sent, mandatory TxID, date & time sent, and optional transaction screenshot.
- Screenshots are stored privately in the `deposit-proofs` Supabase Storage bucket with per-user/admin access policies and a 5 MB image limit.
- Admin review shows the submitted date/time and provides a temporary signed screenshot link when available.
- The authenticated account identity is derived from the current session; the client cannot choose another `client_id`.
- Deposit approval still does **not** credit a real-money balance.