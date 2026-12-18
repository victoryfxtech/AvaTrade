/* Ava_ai powered automated Trade Phase 51 — Client sidebar fix
   Root cause of the Phase 49 bug: it looked up `.app` (present only on
   dashboard.html) before building the sidebar, but added the
   `html.st49-integrated` theme/offset class unconditionally. On every other
   client page the lookup failed silently, the sidebar was never inserted,
   and the page was left with a reserved-but-empty layout gutter and no
   navigation.

   Fix: anchor to document.body (present on every page) and only add the
   "integrated" class after the sidebar has actually been inserted, so the
   CSS offset can never apply without real navigation filling it.

   Existing page content, business logic, Supabase calls, trading logic and
   candlestick charts are untouched — this only inserts a nav element and
   toggles two class names. */
(function () {
  "use strict";

  var path = (location.pathname || "").split("/").pop().toLowerCase() || "dashboard.html";

  var clientPages = {
    "dashboard.html": true,
    "markets.html": true,
    "support.html": true,
    "client-profile.html": true,
    "client-security.html": true,
    "client-verification.html": true
  };
  if (!clientPages[path]) return;

  function navItems() {
    return [
      ["dashboard.html", "\u25A6", "Dashboard"],
      ["markets.html", "\u25EB", "Markets"],
      ["dashboard.html#order-card", "\u21AF", "Trade"],
      ["dashboard.html#portfolio-panel", "\u25CE", "Portfolio"],
      ["support.html", "?", "Support"],
      ["client-profile.html", "\u263A", "Profile"],
      ["client-security.html", "\u26BF", "Security"],
      ["client-verification.html", "\u2713", "Verification"]
    ];
  }

  function isActive(href) {
    return (href.split("#")[0] || "") === path;
  }

  function buildSidebar() {
    var side = document.createElement("aside");
    side.className = "st51-sidebar";

    var brand = document.createElement("a");
    brand.className = "st51-brand";
    brand.href = "index.html";
    brand.innerHTML = '<span class="st51-brand-mark">A</span><span class="st51-brand-text">Ava AI Trade</span>';
    side.appendChild(brand);

    var nav = document.createElement("nav");
    nav.className = "st51-nav";
    nav.setAttribute("aria-label", "Client navigation");
    navItems().forEach(function (item) {
      var a = document.createElement("a");
      a.href = item[0];
      a.innerHTML = '<span aria-hidden="true">' + item[1] + "</span><span>" + item[2] + "</span>";
      if (isActive(item[0])) a.classList.add("st51-active");
      nav.appendChild(a);
    });
    side.appendChild(nav);

    var footer = document.createElement("div");
    footer.className = "st51-footer";
    footer.innerHTML = "Professional trading workspace<br>Secure client portal";
    side.appendChild(footer);

    return side;
  }

  function buildMobileNav() {
    var mobile = document.createElement("nav");
    mobile.className = "st51-mobile-nav";
    mobile.setAttribute("aria-label", "Mobile navigation");
    navItems().slice(0, 5).forEach(function (item) {
      var a = document.createElement("a");
      a.href = item[0];
      a.innerHTML =
        '<div style="font-size:16px;line-height:20px">' + item[1] + "</div><div>" + item[2] + "</div>";
      if (isActive(item[0])) a.classList.add("st51-active");
      mobile.appendChild(a);
    });
    return mobile;
  }

  function init() {
    if (!document.body) return; // nothing safe to anchor to yet

    var alreadyBuilt = document.querySelector(".st51-sidebar");
    if (!alreadyBuilt) {
      document.body.insertBefore(buildSidebar(), document.body.firstChild);
    }
    // Prefer the page's own mobile bottom nav (e.g. dashboard.html) so we
    // don't stack two fixed bottom bars on small screens.
    var hasPageMobileNav = document.getElementById("mobile-bottom-nav") ||
      document.querySelector(".mobile-bottom-nav");
    if (!hasPageMobileNav && !document.querySelector(".st51-mobile-nav")) {
      document.body.appendChild(buildMobileNav());
    }

    // Hide the legacy in-flow dashboard sidebar now that the fixed one covers
    // the same navigation, so users don't see it twice.
    var legacyAside = document.querySelector(".layout > aside");
    if (legacyAside) legacyAside.style.display = "none";

    // Only now is it safe to let the CSS reserve layout space for the
    // sidebar — the sidebar is confirmed to exist in the DOM at this point.
    document.documentElement.classList.add("st51-integrated");
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", init);
  } else {
    init();
  }
})();
