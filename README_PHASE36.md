# SmartTrade Phase 36 — Advanced Client Account & Verification Center

## SQL
Run `client-verification.sql` in Supabase SQL Editor first. Expected result: `Success. No rows returned`.

## Deployment
Deploy the complete ZIP to Vercel after SQL succeeds.

## Features
- Client-only verification readiness center
- Email confirmation and profile completeness indicators
- Secure verification request submission
- Verification request history
- Server-side client scoping and RLS
- Admins can review/update verification requests through database permissions
- No service-role key in browser

## Test sequence
1. Client can open Verification Center.
2. Readiness and account details load.
3. Client can submit one pending verification request.
4. Pending request persists after refresh/login.
5. A second pending request is blocked.
6. Another client cannot see the first client's verification history.