
/* Ava_ai powered automated Trade Phase 52 — safe UI helpers. No database/trading logic. */
(() => {
  const path = location.pathname.toLowerCase();
  const isPublic = /(^|\/)(index|markets|platforms|trading-accounts|pricing|education|about)\.html$/.test(path);
  const isAuth = /\/(login|register)\.html$/.test(path);
  if (isPublic || isAuth) {
    const anchor = document.querySelector('.wrap, main.card, body');
    if (anchor && !document.querySelector('.demo-strip')) {
      const strip = document.createElement('div');
      strip.className = 'demo-strip';
      strip.innerHTML = '<strong>AI Automated Trade</strong><span>Account activity and execution status are shown in your workspace.</span>';
      if (anchor.classList.contains('wrap')) {
        const nav = anchor.querySelector('.pnav,.nav');
        nav ? nav.insertAdjacentElement('afterend', strip) : anchor.prepend(strip);
      } else {
        anchor.prepend(strip);
      }
    }
  }
  // Generic button protection against accidental double-submit.
  document.addEventListener('submit', e => {
    const form=e.target;
    if (!(form instanceof HTMLFormElement)) return;
    const btn=form.querySelector('button[type="submit"],button:not([type])');
    if (!btn || btn.dataset.stNoLock==='true') return;
    if (btn.disabled) return;
    setTimeout(() => { if (btn.dataset.stLocked !== 'done') { btn.dataset.stLocked='auto'; } }, 0);
  }, true);
})();
