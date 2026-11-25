import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/lang.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';

/// Opening and closing animation around the home screen.
///
/// Opening: while the app starts, Android shows the logo on dark green
/// (`android/app/src/main/res/drawable*/launch_background.xml` and the
/// Android 12+ splash in `values-v31`). This widget starts from exactly that
/// picture: the logo lifts a little, a ring spreads out, the app name slides in
/// below it, then everything fades into the home screen. Tap to skip.
///
/// Closing: the back button on the home screen plays it in reverse (the home
/// screen shrinks under the green cover, the logo and name fade) and then
/// closes the app.
class AppIntro extends StatefulWidget {
  const AppIntro({super.key, required this.child, this.playOpening = true});
  final Widget child;

  /// false: start straight on the home screen (the closing animation still works).
  final bool playOpening;

  static const logoAsset = 'assets/brand/logo_mark.png';

  /// Logo height on the Android start screen (splash_icon.png: 128dp inside 288dp).
  static const logoHeight = 128.0;

  @override
  State<AppIntro> createState() => _AppIntroState();
}

class _AppIntroState extends State<AppIntro> with TickerProviderStateMixin {
  late final _open = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));
  late final _close = AnimationController(vsync: this, duration: const Duration(milliseconds: 850));
  bool _started = false;
  bool _closing = false;
  Timer? _reset;

  @override
  void initState() {
    super.initState();
    if (!widget.playOpening) _open.value = 1;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (_open.isCompleted) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _open.value = 1;
      return;
    }
    // Keep Android's start screen up until the logo picture is ready, so the
    // switch from it to this animation is not visible.
    final binding = WidgetsBinding.instance;
    binding.deferFirstFrame();
    var released = false;
    void go() {
      if (released) return;
      released = true;
      binding.allowFirstFrame();
      if (mounted && !_closing) _open.forward();
    }

    precacheImage(const AssetImage(AppIntro.logoAsset), context, onError: (_, _) => go()).whenComplete(go);
    // Never hold the app longer than this, whatever happens.
    Future.delayed(const Duration(milliseconds: 800), go);
  }

  @override
  void dispose() {
    _reset?.cancel();
    _open.dispose();
    _close.dispose();
    super.dispose();
  }

  void _skip() {
    if (_closing) return;
    if (_open.value < 0.78) _open.value = 0.78;
    if (!_open.isAnimating) _open.forward();
  }

  Future<void> _closeApp() async {
    if (_closing) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      await SystemNavigator.pop();
      return;
    }
    _open.stop();
    _open.value = 1;
    setState(() => _closing = true);
    await _close.forward(from: 0);
    await SystemNavigator.pop();
    // If Android keeps the app in memory, show the home screen when it comes back.
    if (!mounted) return;
    _reset = Timer(const Duration(seconds: 1), () {
      _close.value = 0;
      setState(() => _closing = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closeApp();
      },
      child: AnimatedBuilder(
        animation: Listenable.merge([_open, _close]),
        child: widget.child,
        builder: (context, home) {
          final f = _closing ? _Frame.closing(_close.value) : _Frame.opening(_open.value);
          return Stack(
            fit: StackFit.expand,
            children: [
              f.homeScale == 1 ? home! : Transform.scale(scale: f.homeScale, child: home),
              if (f.cover > 0)
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _skip,
                    child: Opacity(
                      opacity: f.cover,
                      child: Transform.scale(scale: f.coverScale, child: _SplashPicture(f)),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Everything that moves, for one moment of the animation.
class _Frame {
  const _Frame({
    required this.cover,
    this.coverScale = 1,
    this.homeScale = 1,
    this.logoScale = 1,
    this.logoLift = 0,
    this.logoOpacity = 1,
    this.text = 0,
    this.ring = 0,
  });

  /// Opacity of the green cover over the home screen.
  final double cover;
  final double coverScale;
  final double homeScale;
  final double logoScale;
  final double logoLift;
  final double logoOpacity;

  /// 0 = name hidden, 1 = name in place.
  final double text;

  /// 0..1 progress of the spreading ring (0 or 1 = not shown).
  final double ring;

  static const _endScale = 0.72;
  static const _endLift = 46.0;

  static double _part(double t, double from, double to) => ((t - from) / (to - from)).clamp(0.0, 1.0);

  factory _Frame.opening(double t) {
    final lift = Curves.easeOutCubic.transform(_part(t, 0.08, 0.40));
    final out = Curves.easeInOutCubic.transform(_part(t, 0.78, 1));
    return _Frame(
      cover: 1 - out,
      coverScale: 1 + 0.12 * out,
      homeScale: 0.94 + 0.06 * out,
      logoScale: 1 + (_endScale - 1) * lift,
      logoLift: _endLift * lift,
      text: Curves.easeOutCubic.transform(_part(t, 0.28, 0.62)),
      ring: _part(t, 0.12, 0.62),
    );
  }

  factory _Frame.closing(double t) {
    final inn = Curves.easeOutCubic.transform(_part(t, 0, 0.42));
    final out = Curves.easeInCubic.transform(_part(t, 0.45, 1));
    return _Frame(
      cover: inn,
      coverScale: 1.12 - 0.12 * inn,
      homeScale: 1 - 0.06 * inn,
      logoScale: _endScale - 0.22 * out,
      logoLift: _endLift * (1 - out),
      logoOpacity: 1 - out,
      text: 1 - out,
    );
  }
}

class _SplashPicture extends StatelessWidget {
  const _SplashPicture(this.f);
  final _Frame f;

  @override
  Widget build(BuildContext context) {
    final ring = Curves.easeOutCubic.transform(f.ring);
    final ringSize = 110 + 230 * ring;
    return ColoredBox(
      color: AppColors.logoGreen,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (f.ring > 0 && f.ring < 1)
            Transform.translate(
              offset: Offset(0, -f.logoLift),
              child: Container(
                width: ringSize,
                height: ringSize,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.logoLime.withValues(alpha: 0.5 * (1 - ring)), width: 2.5),
                ),
              ),
            ),
          Transform.translate(
            offset: Offset(0, -f.logoLift),
            child: Opacity(
              opacity: f.logoOpacity,
              child: Transform.scale(
                scale: f.logoScale,
                child: Image.asset(
                  AppIntro.logoAsset,
                  height: AppIntro.logoHeight,
                  filterQuality: FilterQuality.medium,
                  gaplessPlayback: true,
                ),
              ),
            ),
          ),
          if (f.text > 0)
            Transform.translate(
              offset: Offset(0, 52 + 16 * (1 - f.text)),
              child: Opacity(
                opacity: f.text,
                child: Text(
                  tr('হালাল হিসাব', 'Halal Hisab'),
                  style: const TextStyle(
                    fontFamily: AppTheme.brandFont,
                    fontFamilyFallback: AppTheme.fontFallback,
                    fontSize: 32,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.4,
                    color: AppColors.white,
                    decoration: TextDecoration.none,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
