# SmartTrade Phase 67 — Manual Crypto Deposit Audit

## Added
- Client `deposit.html` for supported crypto/network addresses and manual confirmation submissions.
- Admin `admin-deposits.html` for authorized deposit review.
- `manual-deposits.sql` with RLS, deposit address configuration, deposit records and admin review/audit RPCs.
- Deposit navigation from the client dashboard and admin operations center.

## Supported routes
- USDT / TRC20: `TFJwkcAy1ZmSkTLQWJP7nFMvLCXydCNwFD`
- USDT / ERC20: `0x8a320cd71c81fba0a8a4ea9b441d9f6e0ab86ad5`
- BTC / Bitcoin: `1DbXa7aJvTvuBUJkiQsx96PYmAmRAAmQ39`
- ETH / Ethereum / ERC20: `0x8a320cd71c81fba0a8a4ea9b441d9f6e0ab86ad5`

## Safety boundary
The Phase 67 approval RPC records verification and audit data but does **not** credit a real-money account. This prevents an unapproved production money-movement path from being introduced accidentally. A later production ledger/crediting phase should only be enabled after regulatory, custody, AML/KYC, accounting, reconciliation and operational controls are in place.

## Validation
- `vercel.json`: valid JSON
- Existing project files preserved
- New deposit pages use the existing Supabase client
- Client deposit insert is scoped by `client_id = auth.uid()` through RLS
- Admin queue/review functions require `support_is_admin()`
- TxID is unique to prevent duplicate submissions
- No browser service-role key added