/// Money is kept in paisa (whole numbers), so sums never get decimal errors.
/// 1 taka = 100 paisa.
library;

import '../l10n/lang.dart';

const String taka = '৳';

/// Bangladeshi format: 2860785 taka -> "28,60,785".
/// With paisa, two decimals are shown: "1,234.50".
String formatMoney(int paisa, {bool withSymbol = false, bool showPlus = false}) {
  final negative = paisa < 0;
  final abs = paisa.abs();
  final whole = abs ~/ 100;
  final frac = abs % 100;
  final grouped = _groupIndian(whole.toString());
  final body = frac == 0 ? grouped : '$grouped.${frac.toString().padLeft(2, '0')}';
  final sign = negative ? '−' : (showPlus && paisa > 0 ? '+' : '');
  final s = withSymbol ? '$sign$body $taka' : '$sign$body';
  return nd(s);
}

String _groupIndian(String digits) {
  if (digits.length <= 3) return digits;
  final last3 = digits.substring(digits.length - 3);
  var rest = digits.substring(0, digits.length - 3);
  final parts = <String>[];
  while (rest.length > 2) {
    parts.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) parts.insert(0, rest);
  return '${parts.join(',')},$last3';
}

/// Plain decimal form for CSV / export: -150.00
String plainMoney(int paisa) {
  final negative = paisa < 0;
  final abs = paisa.abs();
  return '${negative ? '-' : ''}${abs ~/ 100}.${(abs % 100).toString().padLeft(2, '0')}';
}

/// "150", "150.5", "1,500" -> paisa. null when invalid.
int? parseMoney(String input) {
  final cleaned = latinDigits(input).replaceAll(',', '').replaceAll(taka, '').trim();
  if (cleaned.isEmpty) return null;
  final v = double.tryParse(cleaned);
  if (v == null || v.isNaN || v.isInfinite) return null;
  return (v * 100).round();
}

/// Small calculator: "95+50" -> 14500 paisa. + − × ÷ and brackets work.
/// null when the result is 0 or less, or invalid.
int? evaluateAmount(String input) {
  var s = latinDigits(input)
      .replaceAll(',', '')
      .replaceAll(' ', '')
      .replaceAll('×', '*')
      .replaceAll('x', '*')
      .replaceAll('÷', '/')
      .replaceAll('−', '-');
  if (s.isEmpty) return null;
  try {
    final p = _Parser(s);
    final v = p.parseExpression();
    if (!p.done) return null;
    if (v.isNaN || v.isInfinite) return null;
    return (v * 100).round();
  } catch (_) {
    return null;
  }
}

bool hasOperator(String input) => RegExp(r'[+\-−*/×÷]').hasMatch(input.trim().replaceFirst(RegExp(r'^-'), ''));

/// "৪৫০" -> "450"
String latinDigits(String s) {
  const bn = '০১২৩৪৫৬৭৮৯';
  final b = StringBuffer();
  for (final ch in s.split('')) {
    final i = bn.indexOf(ch);
    b.write(i >= 0 ? i.toString() : ch);
  }
  return b.toString();
}

class _Parser {
  _Parser(this.s);
  final String s;
  int i = 0;
  bool get done => i >= s.length;

  double parseExpression() {
    var v = parseTerm();
    while (!done && (s[i] == '+' || s[i] == '-')) {
      final op = s[i++];
      final r = parseTerm();
      v = op == '+' ? v + r : v - r;
    }
    return v;
  }

  double parseTerm() {
    var v = parseFactor();
    while (!done && (s[i] == '*' || s[i] == '/')) {
      final op = s[i++];
      final r = parseFactor();
      v = op == '*' ? v * r : v / r;
    }
    return v;
  }

  double parseFactor() {
    if (done) throw const FormatException();
    if (s[i] == '-') {
      i++;
      return -parseFactor();
    }
    if (s[i] == '(') {
      i++;
      final v = parseExpression();
      if (done || s[i] != ')') throw const FormatException();
      i++;
      return v;
    }
    final start = i;
    while (!done && RegExp(r'[0-9.]').hasMatch(s[i])) {
      i++;
    }
    if (start == i) throw const FormatException();
    return double.parse(s.substring(start, i));
  }
}
