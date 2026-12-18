/* Phase 60 — passive platform-wide quality layer. Does not alter auth, RLS, RPC or trading logic. */
(function(){
  'use strict';
  const path=(location.pathname.split('/').pop()||'index.html').toLowerCase();
  const samePage=(href)=>{try{const u=new URL(href,location.href);return u.origin===location.origin&&u.pathname===location.pathname&&u.hash;}catch{return false}};

  function addSkipLink(){
    if(document.querySelector('.quality-skip-link')) return;
    const target=document.querySelector('main, [role="main"], #main-content')||document.body;
    if(!target.id) target.id='main-content';
    const a=document.createElement('a'); a.className='quality-skip-link'; a.href='#'+target.id; a.textContent='Skip to main content';
    document.body.prepend(a);
  }

  function addOfflineNotice(){
    if(document.querySelector('.quality-offline')) return;
    const el=document.createElement('div'); el.className='quality-offline'; el.setAttribute('role','status'); el.setAttribute('aria-live','polite'); el.textContent='You are offline. Live data and account actions may be unavailable.'; document.body.appendChild(el);
    const sync=()=>el.classList.toggle('show',!navigator.onLine);
    window.addEventListener('online',sync,{passive:true}); window.addEventListener('offline',sync,{passive:true}); sync();
  }

  function addProgress(){
    if(document.querySelector('.quality-page-progress')) return;
    const el=document.createElement('div'); el.className='quality-page-progress'; el.setAttribute('aria-hidden','true'); document.body.appendChild(el);
    window.__smarttradeQualityProgress=(on)=>el.classList.toggle('show',!!on);
  }

  function markCurrentNav(){
    const current=location.pathname.split('/').pop()||'index.html';
    document.querySelectorAll('nav a[href]').forEach(a=>{
      if(a.target==='_blank') return;
      let href=''; try{href=new URL(a.href,location.href).pathname.split('/').pop()||'index.html';}catch{return;}
      if(href===current && !a.hash){a.setAttribute('aria-current','page');a.classList.add('nav-current');}
    });
  }

  function protectNavigation(){
    document.addEventListener('click',e=>{
      const a=e.target.closest?.('a[href]'); if(!a)return;
      if(e.defaultPrevented||a.target==='_blank'||a.hasAttribute('download')||a.getAttribute('aria-disabled')==='true')return;
      const href=a.getAttribute('href')||'';
      if(!href||href.startsWith('#')||/^(mailto:|tel:|javascript:)/i.test(href)||samePage(href))return;
      let u;try{u=new URL(a.href,location.href);}catch{return;}
      if(u.origin!==location.origin)return;
      document.body.classList.add('quality-nav-pending'); window.__smarttradeQualityProgress?.(true);
      setTimeout(()=>{document.body.classList.remove('quality-nav-pending');window.__smarttradeQualityProgress?.(false)},7000);
    },true);
    window.addEventListener('pageshow',()=>{document.body.classList.remove('quality-nav-pending');window.__smarttradeQualityProgress?.(false);},{passive:true});
  }

  function imageRecovery(){
    document.querySelectorAll('img').forEach(img=>img.addEventListener('error',()=>img.classList.add('quality-broken-image'),{once:true}));
  }

  function restoreScroll(){
    if('scrollRestoration' in history) history.scrollRestoration='manual';
    window.addEventListener('pageshow',e=>{if(e.persisted) window.scrollTo(0,0);},{passive:true});
  }

  function init(){
    document.documentElement.dataset.qualityPhase='60';
    addSkipLink(); addOfflineNotice(); addProgress(); markCurrentNav(); protectNavigation(); imageRecovery(); restoreScroll();
    document.body.classList.add('quality-ready');
    if(path==='dashboard.html') document.body.setAttribute('data-platform-quality','dashboard');
  }
  if(document.readyState==='loading') document.addEventListener('DOMContentLoaded',init,{once:true}); else init();
})();
