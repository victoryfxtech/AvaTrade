/* Navigation fix: use native links so each page opens on the first click.
   Kept as a no-op for compatibility with existing pages that include this file. */
(function () {
  // Intentionally do not intercept clicks or call location.assign().
  // Native anchor navigation avoids competing with page-specific handlers.
})();
