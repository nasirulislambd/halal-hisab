import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'l10n/lang.dart';
import 'platform/window_frame.dart';
import 'security/app_lock.dart';
import 'security/lock_screen.dart';
import 'screens/home_screen.dart';
import 'state/app_state.dart';
import 'theme/app_theme.dart';
import 'widgets/app_intro.dart';
import 'widgets/undo_snack.dart';

final _snackCloser = SnackBarCloser();

class HalalHisabApp extends StatelessWidget {
  const HalalHisabApp({super.key, required this.state, this.home, this.intro = true});
  final AppState state;

  /// Play the opening animation (off in screenshot tests)
  final bool intro;

  /// Only for tests/screenshots: show another screen first
  final Widget? home;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: state,
      child: ListenableBuilder(
        listenable: state,
        builder: (context, _) => MaterialApp(
          title: tr('হালাল হিসাব', 'Halal Hisab'),
          debugShowCheckedModeBanner: false,
          scaffoldMessengerKey: appMessengerKey,
          navigatorObservers: [_snackCloser],
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: state.themeMode,
          // Calendar pickers etc. also follow the chosen language
          locale: Lang.locale,
          supportedLocales: const [Locale('bn'), Locale('en')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          builder: (context, child) {
            final dark = Theme.of(context).brightness == Brightness.dark;
            return AnnotatedRegion<SystemUiOverlayStyle>(
              value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
                statusBarColor: Colors.transparent,
                systemNavigationBarColor: Colors.transparent,
                systemNavigationBarContrastEnforced: false,
              ),
              // The app lock covers every page, not only the first one. The Windows app's
              // title bar stays above it, so the window can still be moved and closed.
              child: _BanglaSize(
                child: withTitleBar(LockGate(lock: AppLock.of(state.db), child: child!)),
              ),
            );
          },
          home: home ?? AppIntro(playOpening: intro, child: const HomeScreen()),
        ),
      ),
    );
  }
}

/// Bangla letters look smaller than English ones at the same size (Hind Siliguri), so in
/// Bangla every text is drawn 6% larger, on top of the phone's own font size setting.
class _BanglaSize extends StatelessWidget {
  const _BanglaSize({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!Lang.isBn) return child;
    final mq = MediaQuery.of(context);
    final factor = mq.textScaler.scale(100) / 100;
    return MediaQuery(
      data: mq.copyWith(textScaler: TextScaler.linear(factor * 1.06)),
      child: child,
    );
  }
}
