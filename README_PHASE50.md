# SmartTrade Phase 50 — Functionality-Safe UI Repair

This package is rebuilt from the last known working Phase 42 Candlestick Charts package.

### Safety
- Existing HTML, JavaScript, Supabase client, authentication, RLS-facing behavior, trading logic, candlestick charts, notifications, support chat, attachments, profile, security and verification are preserved.
- Added only `assets/phase50-safe-ui.css`.
- Added only a static stylesheet reference to the HTML pages.
- No new JavaScript.
- No existing JavaScript replaced.
- No Supabase SQL changes.
- No service-role/private key added.
- Phase 47/49 runtime integration layers are not included.

### Deployment
1. Do not deploy Phase 49.
2. Deploy this complete ZIP as a new Vercel deployment.
3. Test login, registration, dashboard, markets/candles, order actions, notifications, support chat, profile, security and verification.