{{flutter_js}}
{{flutter_build_config}}

// No Flutter service worker (deprecated): web/sw.js keeps the offline copy instead.
// canvasKitVariant "full": the same renderer files on every browser, so the offline copy
// only needs one set of them (and nothing is loaded from Google's CDN).
_flutter.loader.load({
  config: {
    canvasKitVariant: 'full',
  },
});
