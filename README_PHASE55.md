# SmartTrade — Phase 55 Market Terminal & Live-Data UX

## Scope
Frontend market-data resilience and presentation improvements. Existing Supabase functions, tables, RLS policies, RPC functions, authentication, support system and paper-trading rules are unchanged.

## Improvements
- Added explicit live / partial / unavailable market-data states.
- Added per-market retry controls when an individual quote fails.
- Added request timeout handling for market-data requests.
- Added 30-second visible-tab refresh for the public Markets terminal.
- Preserved previously loaded market cards while refreshing instead of replacing them with a full-page skeleton.
- Added last-updated age to market cards and detailed market charts.
- Added high/low details directly to market cards for desktop and mobile.
- Improved mobile market detail presentation.
- Added dashboard market-data status and timestamp beneath the selected market quote.
- No synthetic or fallback prices are introduced; unavailable data remains clearly marked unavailable.