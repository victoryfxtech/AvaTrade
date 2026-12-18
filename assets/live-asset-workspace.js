/* Ava_ai powered automated Trade Live Asset Workspace — USD valuation from live market quotes. */
import { supabase, getStableSession } from './js/supabase-client.js';
import { getMarketData } from './js/market-data.js';

const QUOTE_INTERVAL = 15000;
const ASSET_SYMBOL = { BTC:'BTC/USD', ETH:'ETH/USD', SOL:'SOL/USD' };
const money = n => Number.isFinite(n) ? new Intl.NumberFormat('en-US',{style:'currency',currency:'USD',maximumFractionDigits:2}).format(n) : '—';
const amount = n => new Intl.NumberFormat('en-US',{maximumFractionDigits:8}).format(Number(n||0));
const esc = v => String(v ?? '').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const coinLabel = asset => ({BTC:'₿',ETH:'◆',SOL:'S',USDT:'₮',USDC:'$'}[asset] || asset.slice(0,2));

async function loadLiveAssets(){
  const grid=document.getElementById('live-asset-grid');
  const totalEl=document.getElementById('live-total-usd');
  const countEl=document.getElementById('live-asset-count');
  const stateEl=document.getElementById('live-asset-state');
  const updatedEl=document.getElementById('live-asset-updated');
  if(!grid)return;
  try{
    const session=await getStableSession();
    if(!session){
      stateEl.textContent='Sign in required';
      grid.innerHTML='<div class="live-asset-empty">Sign in to view your live asset balances.</div>';
      return;
    }
    const {data,error}=await supabase.rpc('client_list_live_wallets');
    if(error)throw error;
    const wallets=Array.isArray(data)?data:[];
    const symbols=[...new Set(wallets.map(w=>String(w.asset||'').toUpperCase()).filter(a=>a && a!=='USDT' && a!=='USDC' && ASSET_SYMBOL[a]))];
    const quotes={USDT:1,USDC:1};
    await Promise.all(symbols.map(async asset=>{
      try{const q=await getMarketData(ASSET_SYMBOL[asset],{force:true,timeoutMs:9000});quotes[asset]=Number(q.latest);}catch(e){console.warn('USD quote unavailable for',asset,e);}
    }));
    let total=0;
    const valued=wallets.map(w=>{
      const asset=String(w.asset||'').toUpperCase();
      const price=quotes[asset];
      const bal=Number(w.balance||0), avail=Number(w.available_balance||0);
      const totalUsd=Number.isFinite(price)?bal*price:null;
      if(Number.isFinite(totalUsd))total+=totalUsd;
      return {...w,asset,price,totalUsd};
    });
    const known=valued.filter(x=>Number.isFinite(x.totalUsd)).length;
    totalEl.textContent=money(total);
    countEl.textContent=String(wallets.length);
    stateEl.textContent=wallets.length?`${wallets.length} asset wallet${wallets.length===1?'':'s'} · USD valuation live`:'No funded assets';
    updatedEl.textContent=`Quotes refreshed ${new Date().toLocaleTimeString([], {hour:'2-digit',minute:'2-digit',second:'2-digit'})}`;
    grid.innerHTML=wallets.length?valued.map(w=>`<article class="live-asset-card"><div class="live-asset-card-head"><div class="live-asset-identity"><span class="live-asset-coin" data-asset="${esc(w.asset)}" aria-hidden="true">${esc(coinLabel(w.asset))}</span><div><strong>${esc(w.asset)}</strong><small>${esc(w.status||'active')}</small></div></div><div class="live-asset-usd">${Number.isFinite(w.totalUsd)?money(w.totalUsd):'Quote unavailable'}</div></div><div class="live-asset-row"><span>Balance</span><strong>${amount(w.balance)} ${esc(w.asset)}</strong></div><div class="live-asset-row"><span>USD rate</span><strong>${Number.isFinite(w.price)?money(w.price):'—'}</strong></div></article>`).join(''):'<div class="live-asset-empty">No verified live crypto assets are currently funded.</div>';
    if(wallets.length && known<wallets.length)stateEl.textContent+=' · some assets need a live quote';
  }catch(e){
    console.warn('Live asset workspace:',e);
    stateEl.textContent='Temporarily unavailable';
    grid.innerHTML='<div class="live-asset-empty">Live asset balances could not be loaded. Refresh to try again.</div>';
  }
}

function hideDemoDashboard(){
  ['#dashboard-demo-banner','.phase71-mode-grid','#order-card','#positions-panel','#orders-panel','#history-panel','#analytics-panel','#dashboard-command-center','#workspace-toolbar','.mobile-quick-actions'].forEach(sel=>document.querySelectorAll(sel).forEach(el=>el.hidden=true));
  const notice=document.querySelector('aside .notice');
  if(notice)notice.innerHTML='<strong>Live Asset Workspace</strong> Verified crypto assets are valued in USD using current market quotes. Deposits, withdrawals and settlement remain subject to account controls.';
  const hero=document.querySelector('.hero[data-face="dashboard"]');
  if(hero){const h=hero.querySelector('h1'),p=hero.querySelector('p');if(h)h.textContent='Welcome to Ava_ai powered automated Trade';if(p)p.textContent='Monitor your live portfolio, and current market conditions from one workspace.';}
  const type=document.getElementById('settings-account-type');if(type)type.textContent='Crypto Asset Account';
  const modalNotice=document.querySelector('#modal .notice');if(modalNotice)modalNotice.textContent='Secure account sign-in.';
}

hideDemoDashboard();
loadLiveAssets();
setInterval(loadLiveAssets,QUOTE_INTERVAL);
window.addEventListener('focus',loadLiveAssets);
