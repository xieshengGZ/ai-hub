/* AI 中枢 · service worker：只缓存壳，不缓存数据 */
const CACHE = 'aihub-v146';
const SHELL = ['./', 'index.html', 'app.css?v=76', 'app.js?v=166', 'icon-180.png', 'icon-192.png', 'icon-512.png', 'manifest.webmanifest'];

self.addEventListener('install', (e) => {
  e.waitUntil(caches.open(CACHE).then(c => c.addAll(SHELL).catch(() => {})).then(() => self.skipWaiting()));
});
self.addEventListener('activate', (e) => {
  e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k !== CACHE).map(k => caches.delete(k))))
    .then(() => self.clients.claim()));
});
self.addEventListener('message', (e) => {
  if (e.data === 'SKIP_WAITING') self.skipWaiting();
});
self.addEventListener('fetch', (e) => {
  const u = new URL(e.request.url);
  if (e.request.method !== 'GET' || u.pathname.includes('/api/')) return;
  if (!u.pathname.startsWith('/hub/')) return;
  // 导航和静态资源都绕开 HTTP 缓存，避免旧入口一直命中浏览器缓存
  const req = (e.request.mode === 'navigate' || u.pathname.endsWith('.js') || u.pathname.endsWith('.css'))
    ? new Request(e.request.url, {cache: 'no-store', credentials: 'same-origin'})
    : e.request;
  e.respondWith(
    fetch(req).then(r => {
      const copy = r.clone();
      caches.open(CACHE).then(c => c.put(e.request, copy)).catch(() => {});
      return r;
    }).catch(() => caches.match(e.request).then(m => m || caches.match('index.html')))
  );
});
