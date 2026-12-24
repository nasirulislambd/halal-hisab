// Offline copy of the Halal Hisab web app. tool/web_finish.py fills in the version and
// the file list after every build, so a new build is a new cache.
//
// Only the app's own files are kept here. The user's data is not: it lives in the
// browser's database for this site, and Google Drive calls always go to the network.
'use strict';

const VERSION = '__VERSION__';
const FILES = __FILES__;
const CACHE = 'halal-hisab-' + VERSION;

self.addEventListener('install', (event) => {
  event.waitUntil(
    caches.open(CACHE).then((c) =>
      // "reload": straight from the site, not from the browser's own HTTP cache.
      c.addAll(FILES.map((f) => new Request(f, { cache: 'reload' }))))
      .then(() => self.skipWaiting()),
  );
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys()
      .then((keys) => Promise.all(keys
        .filter((k) => k.startsWith('halal-hisab-') && k !== CACHE)
        .map((k) => caches.delete(k))))
      .then(() => self.clients.claim()),
  );
});

self.addEventListener('fetch', (event) => {
  const req = event.request;
  if (req.method !== 'GET') return;
  const url = new URL(req.url);
  if (url.origin !== self.location.origin) return; // Google Drive etc.: never cached
  if (url.pathname.endsWith('/sw.js')) return;

  // The About and Privacy Policy pages, robots.txt and the sitemap are plain files, not
  // the app: always from the site (otherwise opening them would show the app).
  if (/^\/(about|privacy)(\.html|\/)?$/.test(url.pathname)) return;
  if (/^\/(robots\.txt|sitemap\.xml)$/.test(url.pathname)) return;

  // Opening the app (any address of it): the start page from the copy.
  if (req.mode === 'navigate') {
    event.respondWith(
      caches.open(CACHE)
        .then((c) => c.match('./'))
        .then((r) => r || fetch(req)),
    );
    return;
  }

  // Everything else: from the copy, otherwise from the site (and kept for next time).
  event.respondWith(
    caches.open(CACHE).then((c) =>
      c.match(req, { ignoreSearch: true }).then((hit) => hit || fetch(req).then((res) => {
        if (res.ok && res.type === 'basic') c.put(req, res.clone());
        return res;
      }))),
  );
});
