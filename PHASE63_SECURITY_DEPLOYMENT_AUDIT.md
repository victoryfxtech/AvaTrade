# SmartTrade Phase 63 — Final Security & Deployment Hardening

## Scope
Static security/deployment hardening applied to the Phase 62 package. Existing authentication, Supabase schema/RLS, RPCs, support chat, market-data logic, and paper-trading business logic were not rewritten.

## Changes
- Added Vercel security headers: `X-Content-Type-Options`, `X-Frame-Options`, strict referrer policy, restrictive Permissions Policy, HSTS, and CSP Report-Only.
- Pinned browser `@supabase/supabase-js` import to stable `2.115.0` instead of an unpinned `@2` CDN alias.
- Added passive security diagnostics and `target=_blank` hardening.
- Linked Phase 63 assets across all root HTML pages.
- Preserved the existing demo/paper-trading disclosure and avoided real-money/payment/execution integrations.

## Static audit results
- HTML pages checked: 25
- SQL files checked: 14
- Duplicate-ID issues: 0
- Missing local target issues: 0
- Insecure HTTP references: 0
- Phase 63 asset-link issues: 0
- Total blocking audit findings: 0

## SQL/security note
- SQL files were scanned for `service_role` references and dynamic `EXECUTE`; these are inventory signals for review, not proof of vulnerability. Existing SQL was intentionally left unchanged in this phase.

## QA diagnostics
Append `?diagnostics=1` to a page URL to display Phase 62/63 passive diagnostics. Normal visitors do not see the panels.

## Deployment note
Deploy the entire ZIP to Vercel so `vercel.json` security headers are applied. The CSP is intentionally Report-Only in this phase because the existing site uses inline scripts/styles and external Supabase ESM; enforcement should be introduced only after reviewing browser reports.