// Keeps the app opening fast and offline. Pages come from the network first; files with fixed names from the cache.
const V = 'seven-mxp1zn2n';
self.addEventListener('install', (e) => { self.skipWaiting(); });
self.addEventListener('activate', (e) => e.waitUntil(caches.keys().then((ks) => Promise.all(ks.filter((k) => k !== V).map((k) => caches.delete(k)))).then(() => self.clients.claim())));
self.addEventListener('fetch', (e) => {
  const u = new URL(e.request.url);
  if (e.request.method !== 'GET' || u.origin !== location.origin) return;
  const asset = /.(js|css|woff2|png|wasm|data)$/.test(u.pathname) && !u.pathname.endsWith('/config.js') && !u.pathname.endsWith('/sw.js');
  if (asset) e.respondWith(caches.open(V).then(async (c) => (await c.match(e.request)) || fetch(e.request).then((r) => { if (r.ok) c.put(e.request, r.clone()); return r; })));
  // pages always ask the server first, past the browser's own cache, so a new version is seen on the next open
  else e.respondWith(fetch(u.href, { cache: 'no-cache', credentials: 'same-origin' }).then((r) => { if (r.ok) { const c2 = r.clone(); caches.open(V).then((c) => c.put(e.request, c2)); } return r; }).catch(() => caches.match(e.request)));
});
