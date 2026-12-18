# SmartTrade Phase 51 — Client Sidebar Fix

Base: Phase 50 (Functionality-Safe UI Repair), which itself was rebuilt from
Phase 42 after the Phase 43–49 redesign attempt was rolled back.

## Root cause of the Phase 49 rollback (confirmed by inspection)

Phase 49's `phase49-actual-ui.js` added the `html.st49-integrated` class
unconditionally, but only built the actual sidebar/navigation if a `.app`
wrapper element was present:

```js
function add(){
  document.documentElement.classList.add('st49-integrated'); // always runs
  var app = document.querySelector('.app');
  if (!app) return; // sidebar build stops here
  ...
}
```

Only `dashboard.html` has a `.app` wrapper. On `markets.html`, `support.html`,
`client-profile.html`, `client-security.html`, and `client-verification.html`,
the theme/offset CSS (including a 250px `margin-left` reserved for the
sidebar) still activated, but no sidebar was ever inserted — leaving those
five pages with a permanent blank gutter and no navigation.

## What Phase 51 changes

- Added `assets/phase51-sidebar-fix.css` and `assets/phase51-sidebar-fix.js`.
- The script anchors to `document.body` (present on every page) instead of
  `.app`, so the sidebar builds identically on all six client pages.
- The `st51-integrated` class (which reserves layout space via CSS) is only
  added **after** the sidebar has actually been inserted into the DOM — the
  offset can never apply without real navigation filling it.
- The legacy in-flow dashboard sidebar (`.layout > aside`) is hidden once the
  fixed sidebar is in place, so navigation isn't duplicated.
- Admin pages are untouched: the script checks the page name against an
  explicit client-page whitelist and exits immediately for anything else,
  including `admin-*.html` pages that also use a `.layout > aside` structure.

## Preserved

- Everything Phase 50 preserved: Supabase auth, RLS, trading logic,
  candlestick charts, notifications, support chat + attachments, profile,
  security, verification, admin tooling.
- No existing JavaScript was replaced — Phase 51 only adds a new sidebar
  element and toggles two class names.
- No Supabase/SQL changes. No service-role/private key added.

## Client pages patched

- dashboard.html
- markets.html
- support.html
- client-profile.html
- client-security.html
- client-verification.html

Each now loads, immediately after `phase50-safe-ui.css`:
```html
<link rel="stylesheet" href="assets/phase51-sidebar-fix.css">
```
and immediately before `</body>`:
```html
<script src="assets/phase51-sidebar-fix.js"></script>
```

## Test order after deploying

1. Open `dashboard.html` — confirm one sidebar (not two), nav highlights
   "Dashboard".
2. Open `markets.html`, `support.html`, `client-profile.html`,
   `client-security.html`, `client-verification.html` — confirm each shows
   the sidebar with no blank gutter and the correct nav item highlighted.
3. Resize below 900px — confirm the fixed sidebar hides and the mobile
   bottom nav appears instead, on all six pages.
4. Confirm admin pages are unaffected (no sidebar, no offset, no console
   errors related to Phase 51 assets, since they aren't loaded there).
5. Confirm login, registration, trading, notifications, and support chat
   still function exactly as in Phase 50.