import 'dart:convert';

/// FNV-1a over the UTF-8 bytes of [s], 64-bit with the top bit cleared after every step,
/// as hex. Enough to notice "nothing changed since last time".
///
/// Written with four 16-bit parts instead of one 64-bit number, because the web version
/// (JavaScript numbers) has no exact 64-bit integers. The result is the same on every
/// platform, so values saved by earlier versions still match.
String fnv1a63(String s) {
  // No bytes: the start value as a signed 64-bit number (as the old version showed it).
  if (s.isEmpty) return '-340d631b7bdddcdb';
  // little-endian 16-bit parts of 0xcbf29ce484222325
  var h0 = 0x2325, h1 = 0x8422, h2 = 0x9ce4, h3 = 0xcbf2;
  for (final b in utf8.encode(s)) {
    h0 ^= b;
    // h * 0x100000001b3 (parts: 0x01b3, 0, 0x0100, 0), keeping the low 64 bits
    var c0 = h0 * 0x01b3;
    var c1 = h1 * 0x01b3;
    var c2 = h2 * 0x01b3 + h0 * 0x0100;
    var c3 = h3 * 0x01b3 + h1 * 0x0100;
    c1 += c0 ~/ 0x10000;
    h0 = c0 % 0x10000;
    c2 += c1 ~/ 0x10000;
    h1 = c1 % 0x10000;
    c3 += c2 ~/ 0x10000;
    h2 = c2 % 0x10000;
    h3 = c3 % 0x8000; // also clears the top bit
  }
  String hex(int v, bool pad) => pad ? v.toRadixString(16).padLeft(4, '0') : v.toRadixString(16);
  final parts = [h3, h2, h1, h0];
  final first = parts.indexWhere((p) => p != 0);
  if (first < 0) return '0';
  return [for (var i = first; i < 4; i++) hex(parts[i], i != first)].join();
}
