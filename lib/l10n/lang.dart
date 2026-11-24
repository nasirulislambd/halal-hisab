/// অ্যাপের ভাষা: বাংলা বা ইংরেজি। বাংলায় সংখ্যাও বাংলা (০১২৩) হতে পারে,
/// আবার চাইলে বাংলা লেখার সাথে ইংরেজি সংখ্যা (0123) রাখা যায়।
///
/// কোডে যেকোনো লেখা দেখাতে: `tr('বাংলা লেখা', 'English text')`।
/// সংখ্যা দেখাতে: `nd(123)` (বাংলা সংখ্যা চালু থাকলে ১২৩)।
library;

import 'package:flutter/widgets.dart';

enum AppLanguage { bn, en }

class Lang {
  Lang._();

  static AppLanguage language = AppLanguage.bn;

  /// শুধু বাংলা ভাষায় কাজ করে
  static bool bnDigits = true;

  static bool get isBn => language == AppLanguage.bn;
  static bool get useBnDigits => isBn && bnDigits;
  static Locale get locale => Locale(isBn ? 'bn' : 'en');

  /// ভাষা বদলানোর পর পুরো স্ক্রিন আবার আঁকা (const উইজেটসহ)।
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

/// ইংরেজি সংখ্যা -> বাংলা সংখ্যা (সেটিং চালু থাকলে)। বাকি অক্ষর একই থাকে।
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
