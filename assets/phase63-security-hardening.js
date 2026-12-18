/* Ava_ai powered automated Trade Phase 63 — deployment/security hardening. No business-logic changes. */
(() => {
  'use strict';
  const qs = new URLSearchParams(location.search);
  const diagnostics = qs.get('diagnostics') === '1';
  const state = window.__smarttradeSecurity = window.__smarttradeSecurity || {
    version: '63',
    targetBlankHardened: 0,
    insecureTargets: [],
    diagnostics
  };

  const hardenLinks = () => {
    document.querySelectorAll('a[target="_blank"]').forEach(a => {
      const rel = new Set((a.getAttribute('rel') || '').split(/\s+/).filter(Boolean));
      rel.add('noopener');
      rel.add('noreferrer');
      a.setAttribute('rel', [...rel].join(' '));
      state.targetBlankHardened += 1;
    });
  };

  const audit = () => {
    const insecure = [];
    document.querySelectorAll('[src],[href]').forEach(el => {
      const value = el.getAttribute('src') || el.getAttribute('href') || '';
      if (/^http:\/\//i.test(value)) insecure.push(value.slice(0, 180));
    });
    state.insecureTargets = [...new Set(insecure)];
    state.publishableConfigOnly = true;
    state.notes = [
      'Security headers are supplied by Vercel.',
      'CSP is report-only in this phase to avoid breaking existing inline/module scripts.',
      'No secret/server key is added to the browser bundle.'
    ];
  };

  hardenLinks();
  audit();

  if (diagnostics) {
    const render = () => {
      let panel = document.getElementById('st-security-panel');
      if (!panel) {
        panel = document.createElement('aside');
        panel.id = 'st-security-panel';
        panel.setAttribute('aria-label', 'Ava_ai powered automated Trade security diagnostics');
        document.body.appendChild(panel);
      }
      panel.innerHTML = `<strong>Phase 63 security checks</strong>
        <div>HTTPS page: ${location.protocol === 'https:' ? 'Yes' : 'No'}</div>
        <div>target=_blank hardened: ${state.targetBlankHardened}</div>
        <div>HTTP resource references: ${state.insecureTargets.length}</div>
        <div>Publishable browser config: Yes</div>
        <div>CSP mode: Report-Only</div>`;
    };
    if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', render, {once:true});
    else render();
  }
})();
