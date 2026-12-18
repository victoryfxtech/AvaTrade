# SmartTrade Phase 16 — Account & Settings

Frontend-first account/settings upgrade based on the successful Phase 14.3 build.

## Included
- Responsive Account & Settings section on dashboard
- Signed-in email, account type, status, and currency display
- Device-local notification preferences
- Device-local compact dashboard preference
- Supabase password-reset email action using the existing authenticated client
- Safe sign-out action
- Existing notification bell, trading, support, authentication, and RLS logic preserved

## Deployment
Deploy the entire ZIP to the same Vercel project. No SQL migration is required.