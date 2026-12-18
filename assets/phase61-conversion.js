/* Phase 61 — public customer-experience layer. No auth, database, RLS or trading logic changes. */
(function(){
  'use strict';
  const file=(location.pathname.split('/').pop()||'index.html').toLowerCase();
  const publicPages=new Set(['index.html','markets.html','platforms.html','trading-accounts.html','education.html','about.html','support.html','login.html','register.html']);
  if(!publicPages.has(file)) return;

  function improveImages(){
    document.querySelectorAll('img').forEach(img=>{
      if(!img.hasAttribute('decoding')) img.setAttribute('decoding','async');
      if(!img.classList.contains('auth-logo')&&!img.hasAttribute('loading')) img.setAttribute('loading','lazy');
    });
  }

  function addCtaNotes(){
    document.querySelectorAll('.actions,.cta').forEach(group=>{
      if(group.querySelector('.st61-cta-note')) return;
      const links=[...group.querySelectorAll('a[href],button')];
      if(!links.length) return;
      const note=document.createElement('div');
      note.className='st61-cta-note';
      note.textContent=file==='login.html'||file==='register.html'
        ? 'Demo environment only — account balances and orders are simulated.'
        : 'Explore the platform first. No real-money deposits or live execution are enabled.';
      group.appendChild(note);
    });
  }

  function init(){
    document.documentElement.dataset.conversionPhase='61';
    improveImages(); addCtaNotes();
    document.querySelectorAll('a.nav-current').forEach(a=>a.setAttribute('aria-current','page'));
  }
  if(document.readyState==='loading') document.addEventListener('DOMContentLoaded',init,{once:true}); else init();
})();
