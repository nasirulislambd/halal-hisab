import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/lang.dart';
import '../platform/platform.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/app_intro.dart';
import 'app_lock.dart';

/// Covers the whole app (every page) while [AppLock.locked] is true.
class LockGate extends StatelessWidget {
  const LockGate({super.key, required this.lock, required this.child});
  final AppLock lock;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final gate = ListenableBuilder(
      listenable: lock,
      builder: (context, _) => Stack(
        children: [
          // The app underneath is kept (so it is where you left it) but hidden and inactive.
          Offstage(offstage: lock.locked, child: TickerMode(enabled: !lock.locked, child: child)),
          if (lock.locked) Positioned.fill(child: LockScreen(lock: lock)),
        ],
      ),
    );
    if (!isDesktop) return gate;
    // Computer app: every mouse touch counts as use (keys: see AppLock.startDesktopAutoLock).
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => lock.activity(),
      onPointerHover: (_) => lock.activity(),
      onPointerSignal: (_) => lock.activity(),
      child: gate,
    );
  }
}

/// The PIN pad shown when the app is locked. Fingerprint / phone lock button when allowed.
class LockScreen extends StatefulWidget {
  const LockScreen({super.key, required this.lock, this.onUnlocked, this.title});
  final AppLock lock;

  /// Instead of unlocking the app (used to confirm before changing the lock settings).
  final VoidCallback? onUnlocked;
  final String? title;

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  String _pin = '';
  String? _msg;
  bool _deviceOk = false;
  Timer? _wait;

  @override
  void initState() {
    super.initState();
    _checkDevice();
    _showWait();
  }

  /// After many wrong passwords: say how long to wait, and clear it when the time is up.
  void _showWait() {
    final w = widget.lock.waitUntil;
    if (w == null) return;
    final secs = w.difference(DateTime.now()).inSeconds + 1;
    _msg = tr('অনেকবার ভুল। ${nd(secs)} সেকেন্ড অপেক্ষা করুন।', 'Too many wrong tries. Wait $secs seconds.');
    _wait?.cancel();
    _wait = Timer(w.difference(DateTime.now()), () {
      if (mounted) setState(() => _msg = null);
    });
  }

  Future<void> _checkDevice() async {
    if (!widget.lock.useDevice) return;
    final ok = await widget.lock.deviceCanUnlock();
    if (!mounted) return;
    setState(() => _deviceOk = ok);
    // Ask for the fingerprint straight away when the lock screen appears.
    if (ok) _askDevice();
  }

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  void _done() {
    if (widget.onUnlocked != null) {
      widget.onUnlocked!();
    } else {
      widget.lock.unlock();
    }
  }

  Future<void> _askDevice() async {
    if (await widget.lock.askDevice()) _done();
  }

  void _press(String d) {
    if (widget.lock.waitUntil != null) return;
    HapticFeedback.selectionClick();
    setState(() {
      _msg = null;
      if (_pin.length < widget.lock.pinLength) _pin += d;
    });
    // Checks by itself as soon as all the digits are typed.
    if (_pin.length == widget.lock.pinLength) _tryPin();
  }

  void _tryPin() {
    final ok = widget.lock.checkPin(_pin);
    if (ok) {
      _done();
      return;
    }
    HapticFeedback.heavyImpact();
    setState(() {
      _pin = '';
      _msg = tr('পাসওয়ার্ড ভুল', 'Wrong password');
      _showWait();
    });
  }

  void _back() {
    if (_pin.isEmpty) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    return Material(
      color: AppColors.logoGreen,
      child: Padding(
        padding: EdgeInsets.only(top: mq.padding.top + 24, bottom: mq.padding.bottom + 16),
        child: Column(
          children: [
            const Spacer(),
            Image.asset(AppIntro.logoAsset, height: 72),
            const SizedBox(height: 14),
            Text(
              tr('হালাল হিসাব', 'Halal Hisab'),
              style: const TextStyle(
                fontFamily: AppTheme.brandFont,
                fontWeight: FontWeight.w800,
                fontSize: 24,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 22),
            Text(
              widget.title ?? tr('পাসওয়ার্ড দিন', 'Enter your password'),
              style: const TextStyle(color: Colors.white70, fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < widget.lock.pinLength; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    margin: const EdgeInsets.symmetric(horizontal: 7),
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i < _pin.length ? AppColors.logoLime : Colors.transparent,
                      border: Border.all(color: AppColors.logoLime, width: 2),
                    ),
                  ),
              ],
            ),
            SizedBox(
              height: 30,
              child: Center(
                child: Text(
                  _msg ?? '',
                  style: const TextStyle(color: AppColors.brandGold, fontWeight: FontWeight.w600),
                ),
              ),
            ),
            const Spacer(),
            _pad(),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Widget _pad() {
    Widget key(Widget child, VoidCallback? onTap, {String? semantics}) => Padding(
      padding: const EdgeInsets.all(8),
      child: Semantics(
        button: true,
        label: semantics,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Container(
            width: 74,
            height: 74,
            alignment: Alignment.center,
            decoration: onTap == null
                ? null
                : BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: 0.08)),
            child: child,
          ),
        ),
      ),
    );
    Widget digit(String d) => key(
      Text(nd(d), style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w600)),
      () => _press(d),
      semantics: d,
    );
    return Column(
      children: [
        for (final row in const [
          ['1', '2', '3'],
          ['4', '5', '6'],
          ['7', '8', '9'],
        ])
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [for (final d in row) digit(d)]),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _deviceOk
                ? key(
                    const Icon(Icons.fingerprint_rounded, color: AppColors.logoLime, size: 34),
                    _askDevice,
                    semantics: tr('ফিঙ্গারপ্রিন্ট', 'Fingerprint'),
                  )
                : key(const SizedBox(), null),
            digit('0'),
            key(
              const Icon(Icons.backspace_outlined, color: Colors.white70, size: 26),
              _back,
              semantics: tr('মুছুন', 'Delete'),
            ),
          ],
        ),
      ],
    );
  }
}
