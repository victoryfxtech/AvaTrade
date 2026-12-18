import {SUPABASE_URL,SUPABASE_ANON_KEY} from "./config.js";
export const MARKET_SYMBOLS=[
{symbol:"BTC/USD",name:"Bitcoin / US Dollar",category:"Crypto"},
{symbol:"ETH/USD",name:"Ethereum / US Dollar",category:"Crypto"},
{symbol:"SOL/USD",name:"Solana / US Dollar",category:"Crypto"},
{symbol:"AAPL",name:"Apple",category:"Stocks"},
{symbol:"TSLA",name:"Tesla",category:"Stocks"},
{symbol:"NVDA",name:"NVIDIA",category:"Stocks"},
{symbol:"EUR/USD",name:"Euro / US Dollar",category:"Forex"},
{symbol:"GBP/USD",name:"British Pound / US Dollar",category:"Forex"},
{symbol:"XAU/USD",name:"Gold / US Dollar",category:"Commodities"}];
const cache=new Map();
export async function getMarketData(symbol,options={}){
 const {force=false,timeoutMs=12000}=options||{};
 const c=cache.get(symbol);if(!force&&c&&Date.now()-c.t<10000)return c.data;
 const controller=new AbortController();
 const timer=setTimeout(()=>controller.abort(),timeoutMs);
 let r;
 try{
  r=await fetch(`${SUPABASE_URL}/functions/v1/market-data?symbol=${encodeURIComponent(symbol)}`,{headers:{apikey:SUPABASE_ANON_KEY,Authorization:`Bearer ${SUPABASE_ANON_KEY}`,Accept:"application/json"},signal:controller.signal});
 }catch(e){
  if(e?.name==='AbortError')throw new Error(`Market-data request timed out after ${Math.round(timeoutMs/1000)} seconds.`);
  throw new Error('Unable to connect to the market-data service.');
 }finally{clearTimeout(timer)}
 const raw=await r.text();let p;try{p=JSON.parse(raw)}catch{throw new Error(`Market-data service returned invalid JSON (${r.status}).`)}
 if(!r.ok||p?.success===false||p?.status==="error")throw new Error(p?.error||p?.message||`Market-data service failed (${r.status}).`);
 const d=p?.data||p,values=(Array.isArray(d?.values)?d.values:[]).map(v=>({datetime:v.datetime,open:+v.open,high:+v.high,low:+v.low,close:+v.close})).filter(v=>[v.open,v.high,v.low,v.close].every(Number.isFinite));
 if(!values.length)throw new Error(`No market data returned for ${symbol}.`);
 const latest=values[0].close,prev=values[1]?.close,change=Number.isFinite(prev)&&prev!==0?(latest-prev)/prev*100:0,data={latest,change,values,meta:d?.meta||{},fetchedAt:new Date().toISOString()};
 cache.set(symbol,{t:Date.now(),data});return data;
}
export function formatPrice(v,symbol=""){const n=+v||0;if(symbol==="EUR/USD"||symbol==="GBP/USD")return n.toFixed(4);return new Intl.NumberFormat("en-US",{style:"currency",currency:"USD",maximumFractionDigits:2}).format(n)}
export function formatChange(v){const n=+v||0;return `${n>=0?"+":""}${n.toFixed(2)}%`}
export function sparklinePath(a=[]){a=a.map(Number).filter(Number.isFinite);if(a.length<2)return"M0 24 L180 24";const min=Math.min(...a),max=Math.max(...a),r=max-min||1;return a.map((v,i)=>`${i?"L":"M"}${(i/(a.length-1)*180).toFixed(1)} ${(44-(v-min)/r*38).toFixed(1)}`).join(" ")}
export function clearMarketCache(){cache.clear()}
