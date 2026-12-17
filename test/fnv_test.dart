import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:halal_hisab/utils/fnv.dart';

/// The 64-bit version used before the web version (native ints only).
String _old(String s) {
  var h = 0xcbf29ce484222325;
  for (final b in utf8.encode(s)) {
    h ^= b;
    h = (h * 0x100000001b3) & 0x7FFFFFFFFFFFFFFF;
  }
  return h.toRadixString(16);
}

void main() {
  test('web-safe FNV gives the same result as the old 64-bit one', () {
    final samples = ['', 'a', 'hello world', 'হালাল হিসাব ৳১২৩', '{"x":1}' * 500, '\u0000ÿ'];
    for (var i = 0; i < 300; i++) {
      samples.add(String.fromCharCodes([for (var k = 0; k < i % 37; k++) (i * 7919 + k * 104729) % 0x2FFF + 1]));
    }
    for (final s in samples) {
      expect(fnv1a63(s), _old(s), reason: s);
    }
  });
}
