{{flutter_js}}
{{flutter_build_config}}

// Bump this query whenever the web release changes so installed PWAs cannot
// keep executing an older main.dart.js from the browser cache.
function startMaslakiFlutter() {
  _flutter.loader.load({
    entrypointUrl: 'main.dart.js?v=1.0.18+63-web-20261113-session-stability',
  });
}

const cacheCleanup = window.__MASLAKI_WEB_CACHE_CLEANUP__;
if (cacheCleanup && typeof cacheCleanup.then === 'function') {
  Promise.race([
    cacheCleanup,
    new Promise((resolve) => setTimeout(resolve, 2000)),
  ]).then(startMaslakiFlutter, startMaslakiFlutter);
} else {
  startMaslakiFlutter();
}
