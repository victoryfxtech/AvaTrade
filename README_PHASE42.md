# SmartTrade Phase 42 — Candlestick Chart Standardization

Phase 42 updates SmartTrade market price visualizations so market charts consistently use OHLC candlesticks.

## Changes
- Replaced the dashboard's static area/line price chart with a live-data candlestick chart.
- Dashboard candlesticks update when the selected BTC/USD, ETH/USD, AAPL, or TSLA market changes.
- Replaced market-card line sparklines with compact candlestick previews.
- Preserved the existing Markets detail candlestick chart and timeframe controls.
- Preserved market-data service, trading logic, Supabase authentication, RLS, Support Chat, and Phase 41 file attachments.
- No service-role/private Supabase key was added to browser code.

## Deployment
1. Use the full Phase 42 ZIP for Vercel deployment.
2. No new Supabase SQL is required for this UI-only chart update.
3. Test the dashboard chart first, then the Markets page.

## Test order
1. Dashboard: confirm BTC/USD displays candlesticks.
2. Dashboard: switch to ETH/USD, AAPL, and TSLA; confirm the candles update.
3. Markets: confirm each market card uses a compact candlestick preview.
4. Markets: open a market and confirm the detailed candlestick chart and 1W/1M/3M/6M/1Y controls still work.
5. Confirm paper trading and Support Chat remain unchanged.