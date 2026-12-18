# SmartTrade — Final Release

## Status
Feature-complete cumulative release through Phase 40.

This release consolidates the successfully tested SmartTrade client and admin experience, including authentication, paper trading, market views, notifications, support chat, client profile/security/verification, and the admin operations, analytics, risk, compliance, KYC, and investigation tools.

## Important
SmartTrade is a development/demo paper-trading platform. It is not a real-money brokerage, does not provide custody of client funds, and does not claim live execution or regulated brokerage services.

## Deployment
1. Upload/deploy the entire contents of this folder to the SmartTrade Vercel project.
2. Do not deploy individual HTML files by themselves.
3. Confirm the deployed site opens from `index.html`.
4. Test one client login and one admin login after deployment.

## Supabase
The cumulative SQL files required by the project are included in this release. They have already been run and verified during the Phase 31–40 rollout. Do not rerun them on the same database unless you intentionally need to recreate/update the database objects.

If deploying to a fresh Supabase project, run the SQL files in dependency/order appropriate to the project, beginning with the existing support/auth/trading schema and then the phase-specific SQL files.

### Security rules
- Never put a Supabase service-role/private key in browser code.
- The browser may use the Supabase publishable/anon key configured in `assets/js/config.js`.
- Admin access is protected by `support_is_admin()` and database RLS/protected RPCs.
- Normal clients must not access admin pages or admin data.

## Main client pages
- `index.html` — landing page
- `login.html` — authentication
- `register.html` — registration
- `dashboard.html` — client dashboard
- `markets.html` — markets
- `support.html` — client support center
- `client-profile.html` — profile & identity
- `client-security.html` — security & sessions
- `client-verification.html` — verification center

## Main admin pages
- `admin-dashboard.html` — admin operations dashboard
- `admin-clients.html` — client/account management
- `admin-trading.html` — trading & transaction operations
- `admin-analytics.html` — analytics & reporting
- `admin-risk-audit.html` — risk, compliance & audit
- `admin-security.html` — user/role/security controls
- `admin-notifications.html` — notification center
- `admin-support.html` — support administration
- `admin-verification.html` — KYC/verification management
- `admin-compliance-ops.html` — compliance & risk operations
- `admin-compliance-cases.html` — compliance case investigation

## Final QA status
Phases 36–40 were deployed and tested successfully. Client isolation and admin access boundaries were verified. Verification, analytics, compliance operations, case management, audit activity, and CSV reporting were also verified.

## Final recommendation
Treat this package as the frozen production/demo release. Future changes should be made as separate versioned releases after a backup and regression test, rather than modifying this final package in place.

## Phase 41 — Support Chat File Attachments
See `README_PHASE41.md` and `support-chat-attachments.sql`. Both clients and authorized support administrators can securely send approved images/documents through the private Support Center chat.

## Phase 73
See `README_PHASE73.md` for the controlled spot execution engine, atomic wallet settlement, reservations, fills, and reconciliation boundary.