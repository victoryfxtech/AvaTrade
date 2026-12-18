/* Ava_ai powered automated Trade Phase 62 — passive production-readiness diagnostics/hardening. */
(() => {
  'use strict';
  const diagnosticMode = new URLSearchParams(location.search).get('diagnostics') === '1';
  const state = window.__smarttradeAudit = window.__smarttradeAudit || {
    route: location.pathname || '/', online: navigator.onLine, errors: [], checks: {}
  };
  const noteError = (type, detail) => {
    state.errors.push({type, detail: String(detail || '').slice(0, 240), at: new Date().toISOString()});
    if (state.errors.length > 20) state.errors.shift();
  };
  window.addEventListener('online', () => { state.online = true; render(); });
  window.addEventListener('offline', () => { state.online = false; render(); });
  window.addEventListener('error', e => { noteError('runtime', e.message || 'Script error'); render(); });
  window.addEventListener('unhandledrejection', e => { noteError('promise', e.reason || 'Unhandled rejection'); render(); });

  function runChecks() {
    const duplicateIds = [];
    const seen = new Set();
    document.querySelectorAll('[id]').forEach(el => {
      if (seen.has(el.id)) duplicateIds.push(el.id); else seen.add(el.id);
    });
    const unnamedControls = [...document.querySelectorAll('button, input, select, textarea, [role="button"]')].filter(el => {
      if (el.hidden || el.disabled) return false;
      if (el.matches('input[type="hidden"]')) return false;
      const label = el.getAttribute('aria-label') || el.getAttribute('title') || el.labels?.[0]?.textContent || el.textContent;
      return !String(label || '').trim();
    }).length;
    const localLinks = [...document.querySelectorAll('a[href]')].filter(a => {
      const href = a.getAttribute('href') || '';
      return href && !href.startsWith('#') && !href.startsWith('mailto:') && !href.startsWith('tel:') && !/^https?:\/\//i.test(href);
    }).length;
    state.checks = {
      duplicateIds, unnamedControls, localLinks,
      forms: document.forms.length,
      buttons: document.querySelectorAll('button').length,
      inputs: document.querySelectorAll('input,select,textarea').length,
      supabaseClient: !!window.supabase,
      online: navigator.onLine
    };
    return state.checks;
  }

  // Safe hardening: links opened in a new browsing context must not retain an opener.
  document.addEventListener('click', e => {
    const a = e.target.closest?.('a[target="_blank"]');
    if (a) {
      const rel = new Set((a.getAttribute('rel') || '').split(/\s+/).filter(Boolean));
      rel.add('noopener'); rel.add('noreferrer'); a.setAttribute('rel', [...rel].join(' '));
    }
  }, true);

  function render() {
    if (!diagnosticMode || !document.body) return;
    const c = runChecks();
    let panel = document.getElementById('st-audit-panel');
    if (!panel) {
      panel = document.createElement('aside'); panel.id = 'st-audit-panel'; panel.setAttribute('aria-label','Ava_ai powered automated Trade production diagnostics');
      document.body.appendChild(panel);
    }
    const ok = c.duplicateIds.length === 0 && c.unnamedControls === 0 && state.errors.length === 0;
    panel.innerHTML = `<h3>Ava_ai powered automated Trade diagnostics</h3>
      <div><b>Route:</b> <code>${escapeHtml(state.route)}</code></div>
      <div><b>Network:</b> ${state.online ? 'Online' : 'Offline'}</div>
      <div><b>DOM:</b> ${c.buttons} buttons · ${c.inputs} form controls · ${c.forms} forms</div>
      <div><b>Duplicate IDs:</b> ${c.duplicateIds.length ? escapeHtml(c.duplicateIds.join(', ')) : 'None'}</div>
      <div><b>Unnamed controls:</b> ${c.unnamedControls}</div>
      <div><b>Runtime errors:</b> ${state.errors.length}</div>
      <div><b>Supabase global:</b> ${c.supabaseClient ? 'Present' : 'Not exposed globally'}</div>
      <div class="${ok ? 'st-audit-ok' : 'st-audit-bad'}">${ok ? 'Baseline checks passed' : 'Review diagnostics before release'}</div>
      <button type="button" id="st-audit-refresh">Refresh checks</button>`;
    panel.querySelector('#st-audit-refresh')?.addEventListener('click', render, {once:true});
  }
  function escapeHtml(value) { return String(value).replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c])); }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', render, {once:true}); else render();
})();
