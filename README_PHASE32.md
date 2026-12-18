# SmartTrade Phase 32 — Secure Notification & Announcement Center

## What this phase adds
- Admin-only `admin-notifications.html` notification center.
- Secure server-side `user_notifications` inbox.
- Send a notification to one user by UUID or broadcast to all authenticated users.
- Notification types: General, System, Market, Security, Support, Orders.
- Client-side notification RPCs for listing, read state and clearing server notifications.
- Admin notification statistics and latest 100 notification records.
- Every admin send is recorded through the existing `admin_record_audit_event()` audit trail.
- Admin Operations quick link updated.

## Supabase SQL
Run `admin-notifications.sql` once in the Supabase SQL Editor.
Expected result: **Success. No rows returned.**

Do not paste HTML into the SQL editor and do not use a service-role key in browser files.

## Deployment
Deploy the complete Phase 32 ZIP to Vercel after running the SQL.

## Security
- Browser uses the existing Supabase publishable/anon key only.
- Clients can only read/update/delete their own notification records through RLS/RPC authorization.
- Admin delivery is protected by `support_is_admin()` in a `SECURITY DEFINER` RPC.
- Broadcast delivery is server-side; the browser never receives a service-role key.