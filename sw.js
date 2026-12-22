// Keeps the app opening fast and offline. Pages come from the network first; files with fixed names from the cache.
const V = 'seven-mxyiz6yr';
self.addEventListener('install', (e) => { self.skipWaiting(); });
self.addEventListener('activate', (e) => e.waitUntil(caches.keys().then((ks) => Promise.all(ks.filter((k) => k !== V).map((k) => caches.delete(k)))).then(() => self.clients.claim())));
self.addEventListener('fetch', (e) => {
  const u = new URL(e.request.url);
  if (e.request.method !== 'GET' || u.origin !== location.origin || u.pathname.endsWith('.apk')) return;
  const asset = /.(js|css|woff2|png|wasm|data)$/.test(u.pathname) && !u.pathname.endsWith('/config.js') && !u.pathname.endsWith('/sw.js');
  if (asset) e.respondWith(caches.open(V).then(async (c) => (await c.match(e.request)) || fetch(e.request).then((r) => { if (r.ok) c.put(e.request, r.clone()); return r; })));
  // pages ask the server first, past the browser's own cache, so a new version is seen on the next open. On a slow
  // network the copy kept on the phone opens after 3.5 seconds instead of a white screen; the fresh one is kept for next time.
  // A page the server has moved to a new address is never shown under the old one (Safari refuses that) and never kept:
  // the browser is sent to the new address instead.
  else {
    const nav = e.request.mode === 'navigate';
    const net = fetch(u.href, { cache: 'no-cache', credentials: 'same-origin' }).then(async (r) => {
      if (r.redirected) return nav ? Response.redirect(r.url, 302) : r;
      if (r.ok) await (await caches.open(V)).put(e.request, r.clone());
      return r;
    });
    e.waitUntil(net.catch(() => {}));
    e.respondWith(caches.match(e.request).then((kept) => kept && !kept.redirected ? Promise.race([net.catch(() => kept), new Promise((r) => setTimeout(() => r(kept), 3500))]) : net));
  }
});
// Notifications on the phone: show it, set the number on the app icon, and open the right screen when tapped.
self.addEventListener('push', (e) => {
  let d = {}; try { d = e.data ? e.data.json() : {}; } catch { d = { body: e.data ? e.data.text() : '' }; }
  const jobs = [self.registration.showNotification(d.title || 'Seven Air', { body: d.body || '', icon: 'icon-192.png', badge: 'icon-192.png', tag: d.tag, data: { url: d.url || '#/alerts' }, dir: 'rtl', lang: 'ar' })];
  if (d.badge != null && self.navigator && self.navigator.setAppBadge) jobs.push(self.navigator.setAppBadge(d.badge).catch(() => {}));
  e.waitUntil(Promise.all(jobs));
});
self.addEventListener('notificationclick', (e) => {
  e.notification.close();
  const url = new URL(e.notification.data && e.notification.data.url || '#/alerts', self.registration.scope).href;
  e.waitUntil(self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then((cs) => {
    const c = cs.find((x) => x.url.startsWith(self.registration.scope));
    if (c) { c.postMessage({ type: 'open', url }); return c.focus(); }
    return self.clients.openWindow(url);
  }));
});
