# SmartTrade Phase 37 — Advanced Admin Verification & KYC Management Center

## What was added
- `admin-verification.html` — administrator-only Verification & KYC review workspace.
- `admin-verification.sql` — secure server-side queue, client identity/readiness data, review decisions, audit logging, and best-effort client notifications.
- `admin-dashboard.html` — added Verification & KYC quick access.

## SQL deployment
Run the **entire contents** of `admin-verification.sql` in the Supabase SQL Editor before testing the new admin page.

Do not paste HTML into the SQL editor. The website does not contain a Supabase service-role key.

## Security model
- Every admin RPC checks `support_is_admin()` server-side.
- Admin verification data is never loaded for normal clients.
- Only pending requests can be approved, rejected, or cancelled.
- Every decision is recorded in `admin_audit_log`.
- Client notification is best-effort and cannot undo a recorded decision if notification delivery fails.

## Phase 37 tests
1. Admin Verification & KYC Center loads.
2. Overview statistics and queue load.
3. Pending request details display client identity/profile readiness.
4. Approve a test verification request and confirm status changes to Approved.
5. Reject/cancel behavior works on a separate pending test request, if available.
6. Audit activity records the administrative decision.
7. Normal client access remains denied.
8. Existing client Verification Center, Support, Dashboard and other admin centers remain functional.