/* Ava_ai powered automated Trade Phase 64 — end-to-end journey validation. Passive hardening only. */
(() => {
  'use strict';
  const params = new URLSearchParams(location.search);
  const diagnostics = params.get('journey') === '1';
  const state = window.__smarttradeJourney = window.__smarttradeJourney || {
    version: '64', page: location.pathname || '/', ready: false, duplicateSubmitGuards: 0,
    missingLabels: [], unnamedControls: [], internalLinks: 0, externalLinks: 0
  };

  const textOf = el => (el.textContent || '').replace(/\s+/g, ' ').trim();
  const accessibleName = el => (el.getAttribute('aria-label') || el.getAttribute('title') || textOf(el) || '').trim();

  const auditControls = () => {
    const missing = [];
    document.querySelectorAll('input,select,textarea').forEach(el => {
      if (el.type === 'hidden') return;
      const id = el.id;
      const labelled = el.getAttribute('aria-label') || el.getAttribute('aria-labelledby') ||
        (id && document.querySelector(`label[for="${CSS.escape(id)}"]`));
      if (!labelled) missing.push(id || el.name || el.type || 'unnamed-input');
    });
    const unnamed = [];
    document.querySelectorAll('button').forEach(btn => {
      if (!accessibleName(btn)) unnamed.push(btn.id || 'unnamed-button');
    });
    state.missingLabels = [...new Set(missing)];
    state.unnamedControls = [...new Set(unnamed)];
  };

  const hardenTargetBlank = () => {
    document.querySelectorAll('a[target="_blank"]').forEach(a => {
      const rel = new Set((a.getAttribute('rel') || '').split(/\s+/).filter(Boolean));
      rel.add('noopener'); rel.add('noreferrer');
      a.setAttribute('rel', [...rel].join(' '));
    });
  };

  const classifyLinks = () => {
    let internal = 0, external = 0;
    document.querySelectorAll('a[href]').forEach(a => {
      const raw = a.getAttribute('href') || '';
      if (!raw || raw.startsWith('#') || raw.startsWith('mailto:') || raw.startsWith('tel:') || raw.startsWith('javascript:')) return;
      try { new URL(raw, location.href).origin === location.origin ? internal++ : external++; }
      catch (_) {}
    });
    state.internalLinks = internal; state.externalLinks = external;
  };

  // Prevent accidental rapid double-submits without disabling buttons or changing form handlers.
  const guardDoubleSubmit = () => {
    const last = new WeakMap();
    document.addEventListener('submit', ev => {
      const form = ev.target;
      const now = Date.now();
      const previous = last.get(form) || 0;
      if (now - previous < 900) {
        ev.preventDefault();
        ev.stopImmediatePropagation();
        state.duplicateSubmitGuards++;
        return;
      }
      last.set(form, now);
    }, true);
  };

  const renderDiagnostics = () => {
    if (!diagnostics) return;
    const panel = document.createElement('aside');
    panel.className = 'st-journey-panel';
    panel.setAttribute('aria-label', 'Ava_ai powered automated Trade Phase 64 journey diagnostics');
    panel.innerHTML = `<strong>Phase 64 journey checks</strong>
      <div class="ok">Page ready: ${state.ready ? 'Yes' : 'No'}</div>
      <div class="ok">Internal links found: ${state.internalLinks}</div>
      <div class="ok">External links found: ${state.externalLinks}</div>
      <div class="${state.missingLabels.length ? 'warn' : 'ok'}">Missing input labels: ${state.missingLabels.length}</div>
      <div class="${state.unnamedControls.length ? 'warn' : 'ok'}">Unnamed buttons: ${state.unnamedControls.length}</div>`;
    document.body.appendChild(panel);
  };

  hardenTargetBlank();
  auditControls();
  classifyLinks();
  guardDoubleSubmit();

  const ready = () => {
    state.ready = true;
    renderDiagnostics();
  };
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', ready, {once:true});
  else ready();
})();
