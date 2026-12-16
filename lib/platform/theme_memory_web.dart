import 'package:web/web.dart' as web;

/// "light", "dark" or "system": read by web/boot.js at the next start, and applied to the
/// browser's status-bar colour straight away.
void rememberThemeForStart(String mode) {
  try {
    web.window.localStorage.setItem('hh_theme', mode);
    final color = switch (mode) {
      'dark' => '#060A08',
      'light' => '#F3F6F1',
      _ => null,
    };
    if (color == null) return;
    final metas = web.document.querySelectorAll('meta[name="theme-color"]');
    for (var i = 0; i < metas.length; i++) {
      (metas.item(i) as web.Element?)?.setAttribute('content', color);
    }
  } catch (_) {}
}
