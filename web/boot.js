// Runs before the app starts (web version of Halal Hisab).
'use strict';

// 1. Back from Google's sign-in page: the answer is in the address after "#". Keep it
//    for the app (it reads it once at start) and take it out of the address straight
//    away, so it is not left in the history or in a bookmark.
(function () {
  var h = location.hash;
  if (h && /(^#|&)(access_token|error)=/.test(h)) {
    try { sessionStorage.setItem('hh_oauth_answer', h.substring(1)); } catch (e) {}
    history.replaceState(null, '', location.pathname + location.search);
  }
})();

// 2. Offline: sw.js keeps a copy of the app on the device, so it opens without internet.
//    A new version is fetched in the background; it is used straight away if the app
//    has only just opened, otherwise the next time the app comes back to the front.
(function () {
  if (!('serviceWorker' in navigator)) return;
  var started = Date.now();
  var hadController = !!navigator.serviceWorker.controller;
  var reloadLater = false;
  navigator.serviceWorker.addEventListener('controllerchange', function () {
    if (!hadController) { hadController = true; return; } // the very first install
    if (Date.now() - started < 15000) location.reload();
    else reloadLater = true;
  });
  document.addEventListener('visibilitychange', function () {
    if (reloadLater && document.visibilityState === 'visible') location.reload();
  });
  window.addEventListener('load', function () {
    navigator.serviceWorker.register('sw.js').catch(function (e) {
      console.warn('Offline copy not available:', e);
    });
  });
})();

// 3. The app's own Light / Dark choice (Settings), remembered by the app in localStorage:
//    the loading screen and the phone's status bar use it from the first moment, instead
//    of flashing the phone's own theme first.
(function () {
  var t = null;
  try { t = localStorage.getItem('hh_theme'); } catch (e) {}
  if (t !== 'light' && t !== 'dark') return;
  document.documentElement.setAttribute('data-theme', t);
  var color = t === 'dark' ? '#060A08' : '#F3F6F1';
  var metas = document.querySelectorAll('meta[name="theme-color"]');
  for (var i = 0; i < metas.length; i++) {
    metas[i].setAttribute('content', color);
  }
})();

// 4. The loading screen goes once the app has drawn its first picture.
window.addEventListener('flutter-first-frame', function () {
  var s = document.getElementById('splash');
  if (s) s.remove();
});
