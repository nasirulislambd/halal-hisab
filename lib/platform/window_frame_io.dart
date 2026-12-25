import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../l10n/lang.dart';
import 'platform.dart';

/// Height of the Windows app's title bar, in logical pixels (Windows' own is about 31).
const double titleBarHeight = 40;

bool _ownTitleBar = false;

/// Windows app: hides Windows' standard title bar, so the app draws a taller one
/// ([withTitleBar]). The window keeps its border, resizing, shadow and rounded corners.
/// If anything fails, Windows' own title bar simply stays.
Future<void> setUpWindowFrame() async {
  if (!isWindows) return;
  try {
    final window = WindowManager.instance.getCurrent();
    if (window == null) return;
    window.titleBarStyle = TitleBarStyle.hidden;
    window.isWindowControlButtonsVisible = false;
    _ownTitleBar = true;
  } catch (_) {
    _ownTitleBar = false;
  }
}

/// Windows app: the title bar above every page (the lock screen too), so the window can
/// always be moved, maximized and closed. Elsewhere: the page as it is.
Widget withTitleBar(Widget child) {
  if (!_ownTitleBar) return child;
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const _TitleBar(),
      Expanded(child: child),
    ],
  );
}

/// Like Windows 11's title bar: app icon and name on the left (drag to move, double-click
/// to maximize), then minimize, maximize (with Windows 11's snap layouts) and close.
class _TitleBar extends StatefulWidget {
  const _TitleBar();

  @override
  State<_TitleBar> createState() => _TitleBarState();
}

class _TitleBarState extends State<_TitleBar> {
  ListenerId? _listener;
  bool _maximized = false;

  Window? get _window {
    try {
      return WindowManager.instance.getCurrent();
    } catch (_) {
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    try {
      _listener = WindowManager.instance.addListener(_onEvent);
    } catch (_) {}
    _maximized = _window?.isMaximized ?? false;
  }

  @override
  void dispose() {
    final id = _listener;
    if (id != null) {
      try {
        WindowManager.instance.removeListener(id);
      } catch (_) {}
    }
    super.dispose();
  }

  void _onEvent(WindowEvent event) {
    if (event is WindowMaximizedEvent || event is WindowRestoredEvent) {
      final now = _window?.isMaximized ?? false;
      if (now != _maximized && mounted) setState(() => _maximized = now);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    final scheme = theme.colorScheme;
    return Material(
      color: scheme.surface,
      child: SizedBox(
        height: titleBarHeight,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: DragToMoveArea(
                child: Row(
                  children: [
                    const SizedBox(width: 14),
                    Image.asset('assets/brand/logo.png', width: 18, height: 18, filterQuality: FilterQuality.medium),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        tr('হালাল হিসাব', 'Halal Hisab'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5, color: scheme.onSurface.withValues(alpha: 0.85)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            WindowCaptionButton.minimize(
              brightness: brightness,
              onPressed: () => _window?.minimize(),
            ),
            // Windows 11 opens its snap layouts on this button.
            MaximizeButtonArea(
              child: _maximized
                  ? WindowCaptionButton.unmaximize(brightness: brightness, onPressed: () => _window?.unmaximize())
                  : WindowCaptionButton.maximize(brightness: brightness, onPressed: () => _window?.maximize()),
            ),
            // Closes the same way as Windows' own close button (changes waiting to sync are
            // sent first, see main.dart).
            WindowCaptionButton.close(
              brightness: brightness,
              onPressed: () => _window?.close(),
            ),
          ],
        ),
      ),
    );
  }
}
