/* Phase 71 — live asset visibility; paper trading remains separate. */
(async function(){
  const panel=document.getElementById('phase71-live-panel');
  const grid=document.getElementById('phase71-wallet-grid');
  const state=document.getElementById('phase71-wallet-state');
  if(!panel||!grid) return;
  try{
    const client=window.supabase;
    if(!client){state.textContent='Wallet service unavailable';return;}
    const {data:{session}}=await client.auth.getSession();
    if(!session){state.textContent='Sign in required';grid.innerHTML='<div class="phase71-wallet-empty">Sign in to view your verified portfolio assets and USD valuation.</div>';return;}
    const {data,error}=await client.rpc('client_list_live_wallets');
    if(error){console.warn('Phase 71 wallet load:',error);state.textContent='Temporarily unavailable';grid.innerHTML='<div class="phase71-wallet-empty">Live asset balances could not be loaded. Your account is unchanged. Try refreshing or open Assets.</div>';return;}
    const rows=Array.isArray(data)?data:[];
    state.textContent=rows.length?`${rows.length} asset wallet${rows.length===1?'':'s'}`:'No funded assets';
    const esc=v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
    grid.innerHTML=rows.length?rows.map(w=>`<article class="phase71-wallet-card"><span>${esc(w.asset)} · Available</span><strong>${esc(w.available_balance)}</strong><small>Total ${esc(w.balance)} · ${esc(w.status||'active')}</small></article>`).join(''):'<div class="phase71-wallet-empty">No verified portfolio assets yet. Approved account balances will appear here..</div>';
  }catch(err){console.warn('Phase 71 workspace error:',err);state.textContent='Unavailable';grid.innerHTML='<div class="phase71-wallet-empty">Unable to load live asset information right now.</div>';}
})();
