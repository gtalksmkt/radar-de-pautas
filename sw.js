// Radar de Pautas: o app abre offline com a última pauta baixada.
const VERSAO = 'radar-v2';
const BASE = ['./', 'index.html', 'manifest.webmanifest', 'logo-dark.png', 'logo-light.png', 'icons/icon-192.png', 'icons/icon-512.png',
  'https://unpkg.com/htm@3.1.1/preact/standalone.module.js'];

self.addEventListener('install', (e) => {
  e.waitUntil(caches.open(VERSAO).then((c) => Promise.all(BASE.map((u) => c.add(u).catch(() => {})))).then(() => self.skipWaiting()));
});
self.addEventListener('activate', (e) => {
  e.waitUntil(caches.keys().then((ks) => Promise.all(ks.filter((k) => k !== VERSAO).map((k) => caches.delete(k)))).then(() => self.clients.claim()));
});
self.addEventListener('fetch', (e) => {
  const req = e.request;
  if (req.method !== 'GET') return;
  const url = new URL(req.url);
  const dados = url.pathname.includes('/dados/');
  const pagina = req.mode === 'navigate';
  if (dados || pagina) {
    // rede primeiro: notícias sempre frescas; sem internet, usa a última cópia
    const chave = dados ? url.origin + url.pathname : req;
    e.respondWith(fetch(req).then((r) => { if (r.ok) { const cp = r.clone(); caches.open(VERSAO).then((c) => c.put(chave, cp)); } return r; })
      .catch(() => caches.match(chave).then((r) => r || caches.match('index.html'))));
    return;
  }
  e.respondWith(caches.match(req).then((r) => r || fetch(req).then((resp) => {
    if (resp.ok && (url.origin === location.origin || url.hostname === 'unpkg.com' || url.hostname.includes('gstatic') || url.hostname.includes('googleapis'))) {
      const cp = resp.clone(); caches.open(VERSAO).then((c) => c.put(req, cp));
    }
    return resp;
  })));
});
