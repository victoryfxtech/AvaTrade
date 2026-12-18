import {supabase} from './js/supabase-client.js';
import {getMarketData,formatPrice} from './js/market-data.js';
const esc=v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const $=s=>document.querySelector(s);
const state={symbol:'BTC/USDT',side:'buy',type:'market',quote:null};
const pairs={
 'BTC/USDT':{base:'BTC',quote:'USDT'},
 'ETH/USDT':{base:'ETH',quote:'USDT'}
};
function setMessage(t,ok=false){const e=$('#phase72-message');if(e){e.textContent=t;e.className='phase72-note '+(ok?'ok':'')}}
async function quote(){try{state.quote=await getMarketData(state.symbol,{force:true});$('#phase72-price').textContent=formatPrice(state.quote.latest,'BTC/USD');calc();}catch(e){state.quote=null;$('#phase72-price').textContent='Unavailable';setMessage(e.message||'Quote unavailable.')}}
function calc(){const q=Number($('#phase72-qty')?.value||0),p=state.type==='limit'?Number($('#phase72-limit')?.value||0):Number(state.quote?.latest||0);$('#phase72-est').textContent=q&&p?`${q*p.toFixed(2)} USDT`:'—';}
async function loadOrders(){const {data,error}=await supabase.rpc('client_list_live_orders',{p_limit:50});const box=$('#phase72-orders');if(error){box.innerHTML='<div class="phase72-empty">Unable to load live order intents.</div>';return;}const rows=data||[];box.innerHTML=rows.length?rows.map(o=>`<div class="phase72-order"><div><strong>${esc(o.side.toUpperCase())} ${esc(o.symbol)}</strong><small>${esc(o.order_type)} · Qty ${esc(o.quantity)}${o.limit_price?` · Limit ${esc(o.limit_price)}`:''}</small><small>${esc(new Date(o.requested_at).toLocaleString())}</small></div><div style="text-align:right"><div class="phase72-status ${esc(o.status)}">${esc(o.status.replace('_',' '))}</div>${o.status==='pending_execution'?`<button class="st-btn secondary phase72-cancel" data-id="${esc(o.id)}" type="button">Cancel</button>`:''}${o.admin_note?`<small>${esc(o.admin_note)}</small>`:''}</div></div>`).join(''):'<div class="phase72-empty">No live order intents yet.</div>';
 box.querySelectorAll('.phase72-cancel').forEach(b=>b.onclick=async()=>{b.disabled=true;const r=await supabase.rpc('client_cancel_live_order',{p_order_id:b.dataset.id});if(r.error)setMessage(r.error.message||'Unable to cancel order.');else{setMessage('Order intent cancelled.',true);loadOrders();}})}
function wire(){
 $('#phase72-symbol').onchange=()=>{state.symbol=$('#phase72-symbol').value;quote()};
 document.querySelectorAll('[data-live-side]').forEach(b=>b.onclick=()=>{state.side=b.dataset.liveSide;document.querySelectorAll('[data-live-side]').forEach(x=>x.classList.toggle('active',x===b));});
 $('#phase72-type').onchange=()=>{state.type=$('#phase72-type').value;$('#phase72-limit-wrap').hidden=state.type!=='limit';calc()};
 ['#phase72-qty','#phase72-limit'].forEach(s=>$(s)?.addEventListener('input',calc));
 $('#phase72-refresh').onclick=quote;
 $('#phase72-form').onsubmit=async e=>{e.preventDefault();const {data:{session}}=await supabase.auth.getSession();if(!session){setMessage('Sign in is required.');return;}const qty=Number($('#phase72-qty').value),limit=Number($('#phase72-limit').value||0),ref=Number(state.quote?.latest||0);if(!(qty>0)){setMessage('Enter a valid quantity.');return;}if(state.type==='limit'&&!(limit>0)){setMessage('Enter a valid limit price.');return;}if(!(ref>0)){setMessage('A current market reference price is required.');return;}setMessage('Submitting live order intent…');const r=await supabase.rpc('client_place_live_order_intent',{p_symbol:state.symbol,p_side:state.side,p_order_type:state.type,p_quantity:qty,p_limit_price:state.type==='limit'?limit:null,p_reference_price:state.type==='market'?ref:null,p_client_note:$('#phase72-note').value.trim()||null});if(r.error){setMessage(r.error.message||'Unable to submit order intent.');return;}setMessage(`Order intent ${r.data?.id||''} submitted for execution review. Funds were reserved for execution.`,true);e.target.reset();$('#phase72-limit-wrap').hidden=true;state.type='market';$('#phase72-type').value='market';calc();loadOrders();};
}
(async()=>{if(!$('#phase72-live'))return;const {data:{session}}=await supabase.auth.getSession();if(!session){setMessage('Sign in to submit live order intents.');return;}wire();await quote();await loadOrders();})();
