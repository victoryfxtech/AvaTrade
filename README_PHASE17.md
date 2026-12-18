# SmartTrade Phase 17 — Security & Production Readiness

## Phase 17.1 Admin Route Fail-Closed Fix

This build preserves the working Phase 16 frontend and database configuration while hardening the Support Admin route.

### What changed
- The Support Admin console is hidden until `support_is_admin()` confirms administrator access.
- Normal clients now see an explicit **Access denied** screen instead of the admin dashboard shell.
- Unauthenticated visitors are sent back to Login.
- Verification failures fail closed: no support data or admin controls are exposed.
- No service-role key was added.
- No RLS policies were changed in this package.
- Existing client Support, notifications, markets, portfolio, orders, and settings are preserved.

### Database hardening already completed
`public.support_touch_conversation()` now has EXECUTE privileges only for `postgres` and `service_role`; PUBLIC, anon, and authenticated execution were revoked.

### Deployment
Deploy the entire ZIP to the existing Vercel project.

### Required security test after deployment
1. Log in with a normal client account.
2. Open the Admin Support URL directly.
3. Confirm the admin console is NOT shown.
4. Confirm the page displays **Access denied**.
5. Return to the client dashboard.
6. Confirm Support Center still works.
7. Log in with the real support-admin account and confirm the Admin Support console still works.


## Client Support routing fix
- Normal clients clicking **Support Center** from the dashboard open `support.html`.
- If a normal client reaches `admin-support.html` directly, the admin guard redirects them to `support.html` instead of displaying the admin console.
- Admin authorization remains enforced by `support_is_admin()` and the existing Supabase RLS policies.