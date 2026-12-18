# Ava Trading — idle session and redirect stability update

## What this update addresses
- `assets/js/supabase-client.js` uses a short-lived in-flight session check rather than permanently caching a stale session result. It rechecks after registering an auth-state listener, helping mobile browsers restore sessions after tab suspension.
- `dashboard.html` and `portfolio.html` use `getStableSession()` for session restoration.
- `orders.html` now also waits for the stable session before requesting private order/fill data. When a session cannot be restored, it displays a sign-in link instead of treating a transient session read as a successful page navigation or silently querying private data.
- Orders and Portfolio refresh when the tab becomes visible or regains focus, and stop their timers when the page is unloaded.
- Supabase URL/publishable key, database schema, RPC names, and backend SQL are unchanged.

## Deploy
1. Back up the current Vercel deployment/project.
2. Replace the deployed project files with the contents of this ZIP, preserving the folder structure.
3. Commit and deploy the complete project to Vercel.
4. Test client and admin sign-in, then open Portfolio and Orders.
5. Leave each page idle, switch away from the browser, and return. Confirm the page remains open and reloads its data.

## Important limitation
This improves client-side session restoration and avoids treating a temporary session read as a reason to navigate away. It cannot keep a user authenticated after the Supabase refresh token is genuinely expired or revoked, and it does not replace server-side authorization/RLS.
