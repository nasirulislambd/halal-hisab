/// App language: Bangla or English. In Bangla the digits can be Bangla too (০১২৩),
/// or Bangla text can be kept with English digits (0123).
///
/// To show any text in code: `tr('Bangla text', 'English text')`.
/// To show a number: `nd(123)` (Bangla digits when that setting is on).
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

enum AppLanguage { bn, en }

class Lang {
  Lang._();

  /// English on a new install; Bangla can be chosen in Settings.
  static AppLanguage language = AppLanguage.en;

  /// Only matters for the Bangla language
  static bool bnDigits = true;

  static bool get isBn => language == AppLanguage.bn;
  static bool get useBnDigits => isBn && bnDigits;
  static Locale get locale => Locale(isBn ? 'bn' : 'en');

  /// Redraw every screen after a language change (const widgets too).
  static void rebuildEverything() {
    final root = WidgetsBinding.instance.rootElement;
    if (root == null) return;
    void mark(Element e) {
      e.markNeedsBuild();
      e.visitChildren(mark);
    }

    root.visitChildren(mark);
  }
}

String tr(String bn, String en) => Lang.isBn ? bn : en;

const _bnDigits = '০১২৩৪৫৬৭৮৯';

/// English digits -> Bangla digits (when the setting is on). Other characters stay the same.
String nd(Object value) {
  final s = value.toString();
  if (!Lang.useBnDigits) return s;
  final b = StringBuffer();
  for (final c in s.codeUnits) {
    if (c >= 48 && c <= 57) {
      b.write(_bnDigits[c - 48]);
    } else {
      b.writeCharCode(c);
    }
  }
  return b.toString();
}

/// "১২টি লেনদেন" / "12 transactions"
String txnCount(int n) => tr('${nd(n)}টি লেনদেন', n == 1 ? '1 transaction' : '$n transactions');

/// "1 loan" / "3 loans"
String loanCount(int n) => tr('${nd(n)}টি ধার', n == 1 ? '1 loan' : '$n loans');

/// A computer with a mouse (the Windows app, or the web version opened on a computer):
/// texts say "Click" there instead of "Tap".
bool get usesMouse => switch (defaultTargetPlatform) {
  TargetPlatform.windows || TargetPlatform.macOS || TargetPlatform.linux => true,
  _ => false,
};

/// "Tap" on a phone, "Click" on a computer, for texts that tell the person what to press.
String tapTr(String bnTap, String enTap, String bnClick, String enClick) =>
    usesMouse ? tr(bnClick, enClick) : tr(bnTap, enTap);
