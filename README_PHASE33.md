# SmartTrade Phase 33 — Advanced Client Notification & Alert Preferences

Phase 33 adds secure, account-level notification preferences while preserving the existing server-side notification inbox.

## Included
- `notification-preferences.sql` — creates the per-user preference table and secure client/admin RPCs.
- Updated `dashboard.html` — adds six notification preference controls and synchronizes them with Supabase.
- Existing Phase 32 admin notification center and server notification system are preserved.

## Security
- No service-role/private key is used in browser code.
- Client preference reads/writes are scoped to `auth.uid()` through SECURITY DEFINER RPCs.
- Direct table RLS is enabled and scoped to the signed-in user.
- Admin preference summary is protected by `support_is_admin()`.

## SQL installation
Run **only** `notification-preferences.sql` in Supabase SQL Editor.
Expected result: `Success. No rows returned`.

## Client preferences
The dashboard now supports:
- Order notifications
- Support notifications
- Security notifications
- System notifications
- Market notifications
- General notifications
- Compact mode (device-local)

Disabled notification categories are hidden from the client notification center, while server-side records remain available to preserve the inbox/audit architecture.

## Testing
1. Sign in as a client and open Dashboard → Preferences & security.
2. Toggle a notification category off and refresh the page; the preference should persist.
3. From the admin Notification Center, send a notification of the disabled type; it should not appear in the client's visible notification center.
4. Re-enable the category and refresh; the notification should become visible again.
5. Toggle Compact mode and verify it remains device-local.