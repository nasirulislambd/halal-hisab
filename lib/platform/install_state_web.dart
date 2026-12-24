import 'dart:js_interop';

import 'package:web/web.dart' as web;

@JS('navigator.standalone')
external JSBoolean? get _iosStandalone;

/// True when the web version was opened from the Home Screen (or installed by the browser).
/// In a normal Safari tab the browser may clear a site's data after some weeks without a
/// visit, so the app asks to be added to the Home Screen.
bool get runningInstalled {
  try {
    if (web.window.matchMedia('(display-mode: standalone)').matches) return true;
    if (web.window.matchMedia('(display-mode: fullscreen)').matches) return true;
  } catch (_) {}
  try {
    return _iosStandalone?.toDart ?? false;
  } catch (_) {
    return false;
  }
}

/// iPhone or iPad (iPadOS says "Macintosh" but has touch).
bool get isIosBrowser {
  final ua = web.window.navigator.userAgent;
  if (RegExp('iPhone|iPad|iPod').hasMatch(ua)) return true;
  return ua.contains('Macintosh') && web.window.navigator.maxTouchPoints > 1;
}
