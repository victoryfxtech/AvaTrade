# SmartTrade Phase 31 — Admin User, Role & Security Control Center

## What this phase adds
- Admin-only Security & Access Center (`admin-security.html`)
- Administrator directory and current-session security posture
- Secure user lookup by email or UUID
- Server-side admin role grant/revoke RPCs
- Self-lockout prevention: an administrator cannot revoke their own access
- Recent administrative audit events
- Updated Admin Operations quick links

## Supabase SQL
Run `admin-security.sql` once in the Supabase SQL Editor.
Expected result: **Success. No rows returned**.

Do not paste HTML into the SQL editor and do not use a service-role key in the browser.

## Deployment
Deploy the complete Phase 31 ZIP to Vercel.

## Security notes
All privileged actions use `SECURITY DEFINER` RPCs protected by `support_is_admin()`. Browser code never receives a service-role key.