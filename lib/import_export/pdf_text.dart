/// A small, dependency-free PDF text extractor.
///
/// It reads the text that a PDF draws on each page together with its position,
/// then rebuilds lines and table columns from those positions. That is enough to
/// import statements and reports from other money apps (Bookkeeper and others),
/// bank statements, and so on.
///
/// Not supported: scanned PDFs (pictures of text) and password protected PDFs.
library;

import 'dart:convert';
import 'dart:io' show ZLibDecoder;
import 'dart:math' as math;
import 'dart:typed_data';

class PdfImportException implements Exception {
  PdfImportException(this.kind);

  /// 'encrypted', 'no_text', 'broken'
  final String kind;
  @override
  String toString() => 'PdfImportException($kind)';
}

/// One piece of text drawn on a page.
class PdfTextItem {
  PdfTextItem(this.page, this.x, this.y, this.xEnd, this.size, this.text);
  final int page;
  final double x, y, xEnd, size;
  final String text;
  @override
  String toString() => '[$page ${x.toStringAsFixed(1)},${y.toStringAsFixed(1)}-${xEnd.toStringAsFixed(1)} "$text"]';
}

/// A rebuilt line: cells separated by wide gaps.
class PdfLine {
  PdfLine(this.page, this.y, this.cells);
  final int page;
  final double y;
  final List<PdfCell> cells;
  String get text => cells.map((c) => c.text).join('  ');

  /// Typical font size on the line.
  double get size => cells.isEmpty ? 10 : cells.map((c) => c.size).reduce((a, b) => a > b ? a : b);
}

class PdfCell {
  PdfCell(this.x0, this.x1, this.text, this.size) : pieces = [PdfPiece(x0, x1, text)];
  double x0, x1;
  String text;
  final double size;
  double get center => (x0 + x1) / 2;

  /// Runs of text inside the cell that were joined across a word-sized gap.
  /// When two table columns sit close together (a long category next to its
  /// note), the cell is split again at one of these gaps.
  final List<PdfPiece> pieces;
}

class PdfPiece {
  PdfPiece(this.x0, this.x1, this.text);
  double x0, x1;
  String text;
  double get center => (x0 + x1) / 2;
}

String _cleanText(String t) => t
    .replaceAll('\uFB00', 'ff')
    .replaceAll('\uFB01', 'fi')
    .replaceAll('\uFB02', 'fl')
    .replaceAll('\uFB03', 'ffi')
    .replaceAll('\uFB04', 'ffl')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

// ---------------------------------------------------------------- objects

class _Name {
  const _Name(this.v);
  final String v;
  @override
  bool operator ==(Object o) => o is _Name && o.v == v;
  @override
  int get hashCode => v.hashCode;
  @override
  String toString() => '/$v';
}

class _Ref {
  const _Ref(this.n, this.g);
  final int n, g;
}

class _Str {
  const _Str(this.bytes);
  final Uint8List bytes;
}

class _Op {
  const _Op(this.v);
  final String v;
}

class _Stream {
  _Stream(this.dict, this.raw);
  final Map<String, Object?> dict;
  final Uint8List raw;
  Uint8List? _decoded;
}

const _eof = _Op('\u0000EOF');

bool _isWs(int c) => c == 0 || c == 9 || c == 10 || c == 12 || c == 13 || c == 32;
bool _isDelim(int c) =>
    c == 0x28 ||
    c == 0x29 ||
    c == 0x3C ||
    c == 0x3E ||
    c == 0x5B ||
    c == 0x5D ||
    c == 0x7B ||
    c == 0x7D ||
    c == 0x2F ||
    c == 0x25;

class _Lexer {
  _Lexer(this.b, [this.pos = 0]);
  final Uint8List b;
  int pos;

  bool get atEnd => pos >= b.length;

  void skipWs() {
    while (pos < b.length) {
      final c = b[pos];
      if (_isWs(c)) {
        pos++;
      } else if (c == 0x25) {
        // comment
        while (pos < b.length && b[pos] != 10 && b[pos] != 13) {
          pos++;
        }
      } else {
        break;
      }
    }
  }

  /// Reads one object. Array and dictionary ends come back as _Op(']') / _Op('>>').
  Object? read({bool allowRefs = true}) {
    skipWs();
    if (pos >= b.length) return _eof;
    final c = b[pos];
    if (c == 0x2F) return _readName();
    if (c == 0x28) return _readLiteral();
    if (c == 0x3C) {
      if (pos + 1 < b.length && b[pos + 1] == 0x3C) {
        pos += 2;
        return _readDict();
      }
      return _readHex();
    }
    if (c == 0x3E && pos + 1 < b.length && b[pos + 1] == 0x3E) {
      pos += 2;
      return const _Op('>>');
    }
    if (c == 0x5B) {
      pos++;
      final list = <Object?>[];
      while (true) {
        final o = read(allowRefs: allowRefs);
        if (o is _Op && (o.v == ']' || identical(o, _eof))) break;
        list.add(o);
      }
      return list;
    }
    if (c == 0x5D) {
      pos++;
      return const _Op(']');
    }
    if (c == 0x7B || c == 0x7D) {
      pos++;
      return _Op(String.fromCharCode(c));
    }
    // number or keyword
    final start = pos;
    while (pos < b.length && !_isWs(b[pos]) && !_isDelim(b[pos])) {
      pos++;
    }
    if (pos == start) {
      pos++;
      return _Op(String.fromCharCode(c));
    }
    final tok = latin1.decode(b.sublist(start, pos));
    final n = num.tryParse(tok);
    if (n != null) {
      if (allowRefs && n is int && n >= 0) {
        // maybe "n g R"
        final save = pos;
        skipWs();
        final s2 = pos;
        while (pos < b.length && b[pos] >= 0x30 && b[pos] <= 0x39) {
          pos++;
        }
        if (pos > s2) {
          final g = int.parse(latin1.decode(b.sublist(s2, pos)));
          skipWs();
          if (pos < b.length && b[pos] == 0x52 && (pos + 1 >= b.length || _isWs(b[pos + 1]) || _isDelim(b[pos + 1]))) {
            pos++;
            return _Ref(n, g);
          }
        }
        pos = save;
      }
      return n;
    }
    if (tok.startsWith('.') || tok.startsWith('-') || tok.startsWith('+')) {
      final d = double.tryParse(tok.replaceAll(RegExp(r'^\+'), '').replaceAll('--', '-'));
      if (d != null) return d;
    }
    switch (tok) {
      case 'true':
        return true;
      case 'false':
        return false;
      case 'null':
        return null;
    }
    return _Op(tok);
  }

  Map<String, Object?> _readDict() {
    final m = <String, Object?>{};
    while (true) {
      final k = read();
      if (k is _Op && (k.v == '>>' || identical(k, _eof))) break;
      if (k is! _Name) continue;
      final v = read();
      if (v is _Op && v.v == '>>') {
        m[k.v] = null;
        break;
      }
      m[k.v] = v;
    }
    return m;
  }

  _Name _readName() {
    pos++;
    final out = <int>[];
    while (pos < b.length && !_isWs(b[pos]) && !_isDelim(b[pos])) {
      if (b[pos] == 0x23 && pos + 2 < b.length) {
        final h = int.tryParse(latin1.decode(b.sublist(pos + 1, pos + 3)), radix: 16);
        if (h != null) {
          out.add(h);
          pos += 3;
          continue;
        }
      }
      out.add(b[pos++]);
    }
    return _Name(utf8.decode(out, allowMalformed: true));
  }

  _Str _readLiteral() {
    pos++;
    final out = BytesBuilder(copy: false);
    var depth = 1;
    while (pos < b.length) {
      var c = b[pos++];
      if (c == 0x5C) {
        if (pos >= b.length) break;
        c = b[pos++];
        switch (c) {
          case 0x6E:
            out.addByte(10);
          case 0x72:
            out.addByte(13);
          case 0x74:
            out.addByte(9);
          case 0x62:
            out.addByte(8);
          case 0x66:
            out.addByte(12);
          case 0x0D:
            if (pos < b.length && b[pos] == 0x0A) pos++;
          case 0x0A:
            break;
          default:
            if (c >= 0x30 && c <= 0x37) {
              var v = c - 0x30;
              for (var k = 0; k < 2 && pos < b.length && b[pos] >= 0x30 && b[pos] <= 0x37; k++) {
                v = v * 8 + (b[pos++] - 0x30);
              }
              out.addByte(v & 0xFF);
            } else {
              out.addByte(c);
            }
        }
        continue;
      }
      if (c == 0x28) depth++;
      if (c == 0x29) {
        depth--;
        if (depth == 0) break;
      }
      out.addByte(c);
    }
    return _Str(out.takeBytes());
  }

  _Str _readHex() {
    pos++;
    final digits = <int>[];
    while (pos < b.length && b[pos] != 0x3E) {
      final c = b[pos++];
      final v = _hexVal(c);
      if (v >= 0) digits.add(v);
    }
    pos++;
    if (digits.length.isOdd) digits.add(0);
    final out = Uint8List(digits.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      out[i] = digits[2 * i] * 16 + digits[2 * i + 1];
    }
    return _Str(out);
  }
}

int _hexVal(int c) {
  if (c >= 0x30 && c <= 0x39) return c - 0x30;
  if (c >= 0x41 && c <= 0x46) return c - 0x37;
  if (c >= 0x61 && c <= 0x66) return c - 0x57;
  return -1;
}

// ---------------------------------------------------------------- document

class PdfTextExtractor {
  PdfTextExtractor(this.bytes);
  final Uint8List bytes;

  final Map<int, Object?> _objects = {};
  int pageCount = 0;

  static bool looksLikePdf(Uint8List b) =>
      b.length > 5 && b[0] == 0x25 && b[1] == 0x50 && b[2] == 0x44 && b[3] == 0x46; // %PDF

  /// All text items of the document, page by page.
  List<PdfTextItem> extract() {
    _loadObjects();
    if (_objects.values.any((o) => o is Map && o.containsKey('Encrypt')) ||
        _objects.values.any(
          (o) => o is _Stream && o.dict['Type'] == const _Name('XRef') && o.dict.containsKey('Encrypt'),
        ) ||
        latin1.decode(bytes, allowInvalid: true).contains(RegExp(r'trailer[\s\S]{0,400}/Encrypt'))) {
      throw PdfImportException('encrypted');
    }
    final pages = _pages();
    pageCount = pages.length;
    final items = <PdfTextItem>[];
    for (var i = 0; i < pages.length; i++) {
      final (page, res) = pages[i];
      final content = _contentOf(page['Contents']);
      if (content.isEmpty) continue;
      final interp = _Interpreter(this, i + 1, items);
      interp.run(content, res, _Matrix.identity, 0);
    }
    return items;
  }

  void _loadObjects() {
    final s = latin1.decode(bytes, allowInvalid: true);
    final re = RegExp(r'(\d+)\s+(\d+)\s+obj\b');
    var skipUntil = 0;
    for (final m in re.allMatches(s)) {
      if (m.start < skipUntil) continue;
      if (m.start > 0 && !_isWs(bytes[m.start - 1]) && !_isDelim(bytes[m.start - 1])) continue;
      final n = int.parse(m.group(1)!);
      final lx = _Lexer(bytes, m.end);
      try {
        var obj = lx.read();
        final after = lx.pos;
        lx.skipWs();
        if (obj is Map<String, Object?> && _startsWith(lx.pos, 'stream')) {
          var p = lx.pos + 6;
          if (p < bytes.length && bytes[p] == 13) p++;
          if (p < bytes.length && bytes[p] == 10) p++;
          final len = obj['Length'];
          int end = -1;
          if (len is int && p + len <= bytes.length) {
            final q = _Lexer(bytes, p + len)..skipWs();
            if (_startsWith(q.pos, 'endstream')) end = p + len;
          }
          if (end < 0) {
            final idx = s.indexOf('endstream', p);
            end = idx < 0 ? bytes.length : idx;
            while (end > p && (bytes[end - 1] == 10 || bytes[end - 1] == 13)) {
              end--;
            }
          }
          obj = _Stream(obj, Uint8List.sublistView(bytes, p, end));
          skipUntil = end;
        } else {
          skipUntil = after;
        }
        _objects[n] = obj;
      } catch (_) {
        // a broken object; ignore it
      }
    }
    // objects packed inside object streams (PDF 1.5+)
    for (final o in _objects.values.toList()) {
      if (o is _Stream && o.dict['Type'] == const _Name('ObjStm')) {
        try {
          final data = _decode(o);
          final count = _num(o.dict['N'])?.toInt() ?? 0;
          final first = _num(o.dict['First'])?.toInt() ?? 0;
          final lx = _Lexer(data);
          final pairs = <(int, int)>[];
          for (var i = 0; i < count; i++) {
            final a = lx.read(allowRefs: false), b2 = lx.read(allowRefs: false);
            if (a is int && b2 is int) pairs.add((a, b2));
          }
          for (final (num, off) in pairs) {
            if (_objects.containsKey(num)) continue;
            final ol = _Lexer(data, first + off);
            _objects[num] = ol.read();
          }
        } catch (_) {}
      }
    }
  }

  bool _startsWith(int p, String w) {
    if (p + w.length > bytes.length) return false;
    for (var i = 0; i < w.length; i++) {
      if (bytes[p + i] != w.codeUnitAt(i)) return false;
    }
    return true;
  }

  Object? resolve(Object? o, [int depth = 0]) {
    if (o is _Ref && depth < 20) return resolve(_objects[o.n], depth + 1);
    return o;
  }

  Map<String, Object?>? dictOf(Object? o) {
    final r = resolve(o);
    if (r is Map<String, Object?>) return r;
    if (r is _Stream) return r.dict;
    return null;
  }

  num? _num(Object? o) {
    final r = resolve(o);
    return r is num ? r : null;
  }

  List<(Map<String, Object?>, Map<String, Object?>?)> _pages() {
    final out = <(Map<String, Object?>, Map<String, Object?>?)>[];
    Map<String, Object?>? catalog;
    for (final o in _objects.values) {
      if (o is Map<String, Object?> && o['Type'] == const _Name('Catalog')) catalog = o;
    }
    final seen = <Object>{};
    void walk(Object? node, Map<String, Object?>? inheritedRes, int depth) {
      final d = dictOf(node);
      if (d == null || depth > 30 || !seen.add(d)) return;
      final res = dictOf(d['Resources']) ?? inheritedRes;
      final kids = resolve(d['Kids']);
      if (d['Type'] == const _Name('Pages') || kids is List) {
        if (kids is List) {
          for (final k in kids) {
            walk(k, res, depth + 1);
          }
        }
      } else {
        out.add((d, res));
      }
    }

    if (catalog != null) walk(catalog['Pages'], null, 0);
    if (out.isEmpty) {
      final keys = _objects.keys.toList()..sort();
      for (final k in keys) {
        final o = _objects[k];
        if (o is Map<String, Object?> && o['Type'] == const _Name('Page')) out.add((o, dictOf(o['Resources'])));
      }
    }
    return out;
  }

  Uint8List _contentOf(Object? contents) {
    final r = resolve(contents);
    if (r is _Stream) return _decode(r);
    if (r is List) {
      final b = BytesBuilder(copy: false);
      for (final part in r) {
        final s = resolve(part);
        if (s is _Stream) {
          b.add(_decode(s));
          b.addByte(10);
        }
      }
      return b.takeBytes();
    }
    return Uint8List(0);
  }

  Uint8List decodeStream(Object? o) {
    final r = resolve(o);
    return r is _Stream ? _decode(r) : Uint8List(0);
  }

  Uint8List _decode(_Stream s) {
    if (s._decoded != null) return s._decoded!;
    var data = s.raw;
    final f = resolve(s.dict['Filter']);
    final filters = f is List ? f.map(resolve).toList() : (f == null ? const [] : [f]);
    for (final flt in filters) {
      final name = flt is _Name ? flt.v : '';
      switch (name) {
        case 'FlateDecode' || 'Fl':
          data = _inflate(data);
        case 'ASCIIHexDecode' || 'AHx':
          data = _asciiHex(data);
        case 'ASCII85Decode' || 'A85':
          data = _ascii85(data);
        default:
          return s._decoded = Uint8List(0); // images, LZW etc. are not needed for text
      }
    }
    return s._decoded = data;
  }

  static Uint8List _inflate(Uint8List data) {
    try {
      return Uint8List.fromList(ZLibDecoder().convert(data));
    } catch (_) {
      // Damaged or truncated stream: keep whatever could be decoded.
      final out = BytesBuilder(copy: false);
      try {
        final sink = ZLibDecoder().startChunkedConversion(_CollectSink(out));
        for (var i = 0; i < data.length; i += 512) {
          sink.add(data.sublist(i, math.min(data.length, i + 512)));
        }
        sink.close();
      } catch (_) {}
      return out.takeBytes();
    }
  }

  static Uint8List _asciiHex(Uint8List d) {
    final digits = <int>[];
    for (final c in d) {
      if (c == 0x3E) break;
      final v = _hexVal(c);
      if (v >= 0) digits.add(v);
    }
    if (digits.length.isOdd) digits.add(0);
    return Uint8List.fromList([for (var i = 0; i < digits.length; i += 2) digits[i] * 16 + digits[i + 1]]);
  }

  static Uint8List _ascii85(Uint8List d) {
    final out = BytesBuilder();
    final group = <int>[];
    for (var i = 0; i < d.length; i++) {
      final c = d[i];
      if (c == 0x7E) break; // ~>
      if (_isWs(c)) continue;
      if (c == 0x7A && group.isEmpty) {
        out.add([0, 0, 0, 0]);
        continue;
      }
      if (c < 0x21 || c > 0x75) continue;
      group.add(c - 0x21);
      if (group.length == 5) {
        var v = 0;
        for (final g in group) {
          v = v * 85 + g;
        }
        out.add([(v >> 24) & 255, (v >> 16) & 255, (v >> 8) & 255, v & 255]);
        group.clear();
      }
    }
    if (group.isNotEmpty) {
      final n = group.length;
      while (group.length < 5) {
        group.add(84);
      }
      var v = 0;
      for (final g in group) {
        v = v * 85 + g;
      }
      final bytes4 = [(v >> 24) & 255, (v >> 16) & 255, (v >> 8) & 255, v & 255];
      out.add(bytes4.sublist(0, n - 1));
    }
    return out.takeBytes();
  }

  // --------------------------------------------------------------- fonts
  final Map<Object, _Font> _fonts = {};

  _Font _fontFor(Object? fontRef) {
    final key = fontRef is _Ref ? fontRef.n : (fontRef ?? 'none');
    return _fonts.putIfAbsent(key, () => _Font.load(this, dictOf(fontRef)));
  }
}

class _CollectSink implements Sink<List<int>> {
  _CollectSink(this.out);
  final BytesBuilder out;
  @override
  void add(List<int> data) => out.add(data);
  @override
  void close() {}
}

// ---------------------------------------------------------------- fonts

class _Font {
  _Font();
  bool twoByte = false;
  Map<int, String> toUnicode = {};
  List<int> codeLengths = const [1];
  Map<int, String> simpleMap = {};
  Map<int, double> widths = {};
  double defaultWidth = 500;
  double widthScale = 0.001; // glyph space -> text space
  bool hasToUnicode = false;

  static _Font load(PdfTextExtractor pdf, Map<String, Object?>? d) {
    final f = _Font();
    if (d == null) return f;
    final subtype = (pdf.resolve(d['Subtype']) as _Name?)?.v ?? '';
    if (subtype == 'Type0') {
      f.twoByte = true;
      f.codeLengths = const [2];
      f.defaultWidth = 1000;
      final desc = pdf.resolve(d['DescendantFonts']);
      final cid = pdf.dictOf(desc is List && desc.isNotEmpty ? desc.first : null);
      if (cid != null) {
        f.defaultWidth = (pdf._num(cid['DW']) ?? 1000).toDouble();
        final w = pdf.resolve(cid['W']);
        if (w is List) {
          var i = 0;
          while (i < w.length) {
            final a = pdf._num(w[i]);
            if (a == null) break;
            final next = pdf.resolve(i + 1 < w.length ? w[i + 1] : null);
            if (next is List) {
              for (var k = 0; k < next.length; k++) {
                f.widths[a.toInt() + k] = (pdf._num(next[k]) ?? f.defaultWidth).toDouble();
              }
              i += 2;
            } else {
              final b = pdf._num(next), wv = pdf._num(i + 2 < w.length ? w[i + 2] : null);
              if (b == null || wv == null) break;
              for (var c = a.toInt(); c <= b.toInt() && c - a.toInt() < 65536; c++) {
                f.widths[c] = wv.toDouble();
              }
              i += 3;
            }
          }
        }
      }
    } else {
      final first = (pdf._num(d['FirstChar']) ?? 0).toInt();
      final w = pdf.resolve(d['Widths']);
      if (w is List) {
        for (var k = 0; k < w.length; k++) {
          f.widths[first + k] = (pdf._num(w[k]) ?? 0).toDouble();
        }
      }
      if (subtype == 'Type3') {
        final fm = pdf.resolve(d['FontMatrix']);
        if (fm is List && fm.isNotEmpty) f.widthScale = (pdf._num(fm[0]) ?? 0.001).toDouble();
      }
      // base encoding + differences
      for (var c = 32; c < 256; c++) {
        f.simpleMap[c] = _winAnsi(c);
      }
      final enc = pdf.resolve(d['Encoding']);
      if (enc is Map<String, Object?>) {
        final diffs = pdf.resolve(enc['Differences']);
        if (diffs is List) {
          var code = 0;
          for (final it in diffs) {
            final v = pdf.resolve(it);
            if (v is num) {
              code = v.toInt();
            } else if (v is _Name) {
              final u = _glyphToUnicode(v.v);
              if (u != null) f.simpleMap[code] = u;
              code++;
            }
          }
        }
      }
    }
    final tu = pdf.resolve(d['ToUnicode']);
    if (tu is _Stream) {
      try {
        f._parseCMap(pdf.decodeStream(tu));
      } catch (_) {}
    }
    return f;
  }

  void _parseCMap(Uint8List data) {
    final lx = _Lexer(data);
    final stack = <Object?>[];
    final lens = <int>{};
    while (true) {
      final o = lx.read(allowRefs: false);
      if (identical(o, _eof)) break;
      if (o is _Op) {
        switch (o.v) {
          case 'endcodespacerange':
            for (final s in stack.whereType<_Str>()) {
              lens.add(s.bytes.length);
            }
          case 'endbfchar':
            for (var i = 0; i + 1 < stack.length; i += 2) {
              final src = stack[i], dst = stack[i + 1];
              if (src is _Str && dst is _Str) {
                toUnicode[_code(src.bytes)] = _utf16(dst.bytes);
                lens.add(src.bytes.length);
              }
            }
          case 'endbfrange':
            for (var i = 0; i + 2 < stack.length; i += 3) {
              final lo = stack[i], hi = stack[i + 1], dst = stack[i + 2];
              if (lo is! _Str || hi is! _Str) continue;
              final a = _code(lo.bytes), b = _code(hi.bytes);
              lens.add(lo.bytes.length);
              if (b < a || b - a > 65535) continue;
              if (dst is _Str) {
                final base = Uint8List.fromList(dst.bytes);
                for (var c = a; c <= b; c++) {
                  toUnicode[c] = _utf16(base);
                  // increment the last byte
                  if (base.isNotEmpty) {
                    var k = base.length - 1;
                    while (k >= 0) {
                      base[k] = (base[k] + 1) & 0xFF;
                      if (base[k] != 0) break;
                      k--;
                    }
                  }
                }
              } else if (dst is List) {
                for (var c = a; c <= b && c - a < dst.length; c++) {
                  final s = dst[c - a];
                  if (s is _Str) toUnicode[c] = _utf16(s.bytes);
                }
              }
            }
        }
        stack.clear();
      } else {
        stack.add(o);
      }
    }
    hasToUnicode = toUnicode.isNotEmpty;
    if (lens.isNotEmpty) {
      codeLengths = lens.toList()..sort();
      twoByte = !codeLengths.contains(1);
    }
  }

  static int _code(Uint8List b) {
    var v = 0;
    for (final x in b) {
      v = (v << 8) | x;
    }
    return v;
  }

  static String _utf16(Uint8List b) {
    final units = <int>[];
    for (var i = 0; i + 1 < b.length; i += 2) {
      units.add((b[i] << 8) | b[i + 1]);
    }
    if (b.length == 1) units.add(b[0]);
    return String.fromCharCodes(units);
  }

  /// Splits a shown string into (code, unicode text, width in glyph units).
  Iterable<(int, String, double)> decode(Uint8List s) sync* {
    var i = 0;
    while (i < s.length) {
      int code;
      int len;
      if (codeLengths.length == 1) {
        len = codeLengths.first;
      } else {
        // variable length codes: take the shortest length with a known mapping
        len = codeLengths.last;
        for (final l in codeLengths) {
          if (i + l <= s.length) {
            var c = 0;
            for (var k = 0; k < l; k++) {
              c = (c << 8) | s[i + k];
            }
            if (toUnicode.containsKey(c)) {
              len = l;
              break;
            }
          }
        }
      }
      if (i + len > s.length) len = s.length - i;
      code = 0;
      for (var k = 0; k < len; k++) {
        code = (code << 8) | s[i + k];
      }
      i += len;
      String text;
      if (hasToUnicode && toUnicode.containsKey(code)) {
        text = toUnicode[code]!;
      } else if (!twoByte) {
        text = simpleMap[code] ?? (code >= 32 ? String.fromCharCode(code) : '');
      } else {
        text = '';
      }
      yield (code, text, widths[code] ?? defaultWidth);
    }
  }
}

String _winAnsi(int c) {
  const hi = {
    0x80: '€', 0x82: '‚', 0x83: 'ƒ', 0x84: '„', 0x85: '…', 0x86: '†', 0x87: '‡', 0x88: 'ˆ', 0x89: '‰', //
    0x8A: 'Š', 0x8B: '‹', 0x8C: 'Œ', 0x8E: 'Ž', 0x91: '‘', 0x92: '’', 0x93: '“', 0x94: '”', 0x95: '•',
    0x96: '–', 0x97: '—', 0x98: '˜', 0x99: '™', 0x9A: 'š', 0x9B: '›', 0x9C: 'œ', 0x9E: 'ž', 0x9F: 'Ÿ',
  };
  return hi[c] ?? String.fromCharCode(c);
}

String? _glyphToUnicode(String n) {
  const names = {
    'space': ' ', 'exclam': '!', 'quotedbl': '"', 'numbersign': '#', 'dollar': r'$', 'percent': '%', //
    'ampersand': '&', 'quotesingle': "'", 'quoteright': '’', 'quoteleft': '‘', 'parenleft': '(',
    'parenright': ')', 'asterisk': '*', 'plus': '+', 'comma': ',', 'hyphen': '-', 'minus': '−',
    'period': '.', 'slash': '/', 'zero': '0', 'one': '1', 'two': '2', 'three': '3', 'four': '4',
    'five': '5', 'six': '6', 'seven': '7', 'eight': '8', 'nine': '9', 'colon': ':', 'semicolon': ';',
    'less': '<', 'equal': '=', 'greater': '>', 'question': '?', 'at': '@', 'bracketleft': '[',
    'backslash': r'\', 'bracketright': ']', 'asciicircum': '^', 'underscore': '_', 'grave': '`',
    'braceleft': '{', 'bar': '|', 'braceright': '}', 'asciitilde': '~', 'endash': '–', 'emdash': '—',
    'bullet': '•', 'quotedblleft': '“', 'quotedblright': '”', 'ellipsis': '…', 'nbspace': ' ',
  };
  if (names.containsKey(n)) return names[n];
  if (n.length == 1) return n;
  final m = RegExp(r'^(?:uni|u)([0-9A-Fa-f]{4,6})').firstMatch(n);
  if (m != null) return String.fromCharCode(int.parse(m.group(1)!, radix: 16));
  final dot = n.indexOf('.');
  if (dot > 0) return _glyphToUnicode(n.substring(0, dot));
  return null;
}

// ---------------------------------------------------------------- content interpreter

class _Matrix {
  const _Matrix(this.a, this.b, this.c, this.d, this.e, this.f);
  final double a, b, c, d, e, f;
  static const identity = _Matrix(1, 0, 0, 1, 0, 0);

  /// this × m
  _Matrix mul(_Matrix m) => _Matrix(
    a * m.a + b * m.c,
    a * m.b + b * m.d,
    c * m.a + d * m.c,
    c * m.b + d * m.d,
    e * m.a + f * m.c + m.e,
    e * m.b + f * m.d + m.f,
  );

  static _Matrix fromList(List<Object?> l) {
    double v(int i) => i < l.length && l[i] is num ? (l[i] as num).toDouble() : (i == 0 || i == 3 ? 1 : 0);
    return _Matrix(v(0), v(1), v(2), v(3), v(4), v(5));
  }
}

class _GState {
  _Matrix ctm = _Matrix.identity;
  Object? fontRef;
  double size = 10, tc = 0, tw = 0, th = 1, tl = 0, rise = 0;
  _GState copy() => _GState()
    ..ctm = ctm
    ..fontRef = fontRef
    ..size = size
    ..tc = tc
    ..tw = tw
    ..th = th
    ..tl = tl
    ..rise = rise;
}

class _Interpreter {
  _Interpreter(this.pdf, this.page, this.out);
  final PdfTextExtractor pdf;
  final int page;
  final List<PdfTextItem> out;

  void run(Uint8List content, Map<String, Object?>? res, _Matrix ctm, int depth) {
    final fonts = pdf.dictOf(res?['Font']) ?? const {};
    final xobjects = pdf.dictOf(res?['XObject']) ?? const {};
    var gs = _GState()..ctm = ctm;
    final stack = <_GState>[];
    var tm = _Matrix.identity, tlm = _Matrix.identity;
    final ops = <Object?>[];
    final lx = _Lexer(content);

    double n(int i) {
      final v = i < ops.length ? ops[i] : null;
      return v is num ? v.toDouble() : 0;
    }

    void show(Uint8List s) {
      final font = pdf._fontFor(gs.fontRef);
      final trm = _Matrix(gs.size * gs.th, 0, 0, gs.size, 0, gs.rise).mul(tm).mul(gs.ctm);
      final startX = trm.e, startY = trm.f;
      final scale = math.sqrt(trm.c * trm.c + trm.d * trm.d);
      final buf = StringBuffer();
      var adv = 0.0;
      for (final (code, text, w) in font.decode(s)) {
        buf.write(text);
        final isSpace = !font.twoByte && code == 32;
        adv += (w * font.widthScale * gs.size + gs.tc + (isSpace ? gs.tw : 0)) * gs.th;
      }
      tm = _Matrix(1, 0, 0, 1, adv, 0).mul(tm);
      final end = _Matrix(gs.size * gs.th, 0, 0, gs.size, 0, gs.rise).mul(tm).mul(gs.ctm);
      final text = buf.toString();
      if (text.trim().isEmpty && text.isEmpty) return;
      out.add(PdfTextItem(page, startX, startY, end.e, scale <= 0 ? gs.size : scale, text));
    }

    void nextLine(double tx, double ty) {
      tlm = _Matrix(1, 0, 0, 1, tx, ty).mul(tlm);
      tm = tlm;
    }

    while (true) {
      final o = lx.read(allowRefs: false);
      if (identical(o, _eof)) break;
      if (o is! _Op) {
        ops.add(o);
        continue;
      }
      switch (o.v) {
        case 'q':
          stack.add(gs.copy());
        case 'Q':
          if (stack.isNotEmpty) gs = stack.removeLast();
        case 'cm':
          if (ops.length >= 6) gs.ctm = _Matrix.fromList(ops.sublist(ops.length - 6)).mul(gs.ctm);
        case 'BT':
          tm = _Matrix.identity;
          tlm = _Matrix.identity;
        case 'Tf':
          if (ops.length >= 2) {
            final name = ops[ops.length - 2];
            if (name is _Name) gs.fontRef = fonts[name.v];
            gs.size = n(ops.length - 1);
          }
        case 'Tc':
          gs.tc = n(0);
        case 'Tw':
          gs.tw = n(0);
        case 'Tz':
          gs.th = n(0) / 100;
        case 'TL':
          gs.tl = n(0);
        case 'Ts':
          gs.rise = n(0);
        case 'Td':
          nextLine(n(0), n(1));
        case 'TD':
          gs.tl = -n(1);
          nextLine(n(0), n(1));
        case 'Tm':
          if (ops.length >= 6) {
            tm = tlm = _Matrix.fromList(ops.sublist(ops.length - 6));
          }
        case 'T*':
          nextLine(0, -gs.tl);
        case 'Tj':
          if (ops.isNotEmpty && ops.last is _Str) show((ops.last as _Str).bytes);
        case "'":
          nextLine(0, -gs.tl);
          if (ops.isNotEmpty && ops.last is _Str) show((ops.last as _Str).bytes);
        case '"':
          if (ops.length >= 3) {
            gs.tw = n(0);
            gs.tc = n(1);
          }
          nextLine(0, -gs.tl);
          if (ops.isNotEmpty && ops.last is _Str) show((ops.last as _Str).bytes);
        case 'TJ':
          final arr = ops.isNotEmpty ? ops.last : null;
          if (arr is List) {
            for (final it in arr) {
              if (it is _Str) {
                show(it.bytes);
              } else if (it is num) {
                final tx = -it.toDouble() / 1000 * gs.size * gs.th;
                tm = _Matrix(1, 0, 0, 1, tx, 0).mul(tm);
              }
            }
          }
        case 'Do':
          if (depth < 6 && ops.isNotEmpty && ops.last is _Name) {
            final ref = xobjects[(ops.last as _Name).v];
            final xo = pdf.resolve(ref);
            if (xo is _Stream && xo.dict['Subtype'] == const _Name('Form')) {
              final m = pdf.resolve(xo.dict['Matrix']);
              final fm = m is List ? _Matrix.fromList(m.map(pdf.resolve).toList()) : _Matrix.identity;
              final xres = pdf.dictOf(xo.dict['Resources']) ?? res;
              run(pdf.decodeStream(xo), xres, fm.mul(gs.ctm), depth + 1);
            }
          }
        case 'ID':
          // inline image data: skip to EI
          var p = lx.pos + 1;
          while (p + 2 < content.length &&
              !(_isWs(content[p]) &&
                  content[p + 1] == 0x45 &&
                  content[p + 2] == 0x49 &&
                  (p + 3 >= content.length || _isWs(content[p + 3]) || _isDelim(content[p + 3])))) {
            p++;
          }
          lx.pos = p + 3;
      }
      ops.clear();
    }
  }
}

// ---------------------------------------------------------------- layout

/// Groups items into lines (top to bottom, page by page) and splits each line
/// into cells wherever there is a wide gap.
List<PdfLine> buildLines(List<PdfTextItem> items) {
  final byPage = <int, List<PdfTextItem>>{};
  for (final it in items) {
    if (it.text.isEmpty) continue;
    byPage.putIfAbsent(it.page, () => []).add(it);
  }
  final lines = <PdfLine>[];
  for (final page in byPage.keys.toList()..sort()) {
    final list = byPage[page]!..sort((a, b) => b.y.compareTo(a.y));
    final groups = <List<PdfTextItem>>[];
    for (final it in list) {
      final tol = math.max(1.5, it.size * 0.4);
      if (groups.isNotEmpty && (groups.last.first.y - it.y).abs() <= tol) {
        groups.last.add(it);
      } else {
        groups.add([it]);
      }
    }
    for (final g in groups) {
      g.sort((a, b) => a.x.compareTo(b.x));
      final cells = <PdfCell>[];
      for (final it in g) {
        final size = it.size <= 0 ? 10.0 : it.size;
        if (cells.isNotEmpty) {
          final c = cells.last;
          final gap = it.x - c.x1;
          if (gap < size * 0.12) {
            c.text += it.text;
            c.x1 = math.max(c.x1, it.xEnd);
            c.pieces.last
              ..text += it.text
              ..x1 = math.max(c.pieces.last.x1, it.xEnd);
            continue;
          }
          if (gap < size * 0.9) {
            c.text += (c.text.endsWith(' ') || it.text.startsWith(' ')) ? it.text : ' ${it.text}';
            c.x1 = math.max(c.x1, it.xEnd);
            c.pieces.add(PdfPiece(it.x, math.max(it.xEnd, it.x), it.text));
            continue;
          }
        }
        cells.add(PdfCell(it.x, math.max(it.xEnd, it.x), it.text, size));
      }
      for (final c in cells) {
        c.text = _cleanText(c.text);
        for (final p in c.pieces) {
          p.text = _cleanText(p.text);
        }
        c.pieces.removeWhere((p) => p.text.isEmpty);
      }
      cells.removeWhere((c) => c.text.isEmpty);
      if (cells.isNotEmpty) lines.add(PdfLine(page, g.first.y, cells));
    }
  }
  return lines;
}

const _headerWords = {
  'date', 'type', 'category', 'note', 'notes', 'description', 'details', 'particulars', 'remarks', 'narration', //
  'amount', 'debit', 'credit', 'withdrawal', 'withdrawals', 'deposit', 'deposits', 'balance', 'income',
  'expense', 'expenses', 'time', 'memo', 'payee', 'account', 'dr', 'cr', 'তারিখ', 'ধরন', 'ক্যাটাগরি',
  'নোট', 'বিবরণ', 'টাকা', 'আয়', 'খরচ', 'ব্যালেন্স', 'সময়', 'খাত', 'জমা', 'উত্তোলন',
};

bool _isHeaderWord(String t) {
  final w = t.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{M} ]', unicode: true), ' ').trim();
  if (w.isEmpty) return false;
  if (_headerWords.contains(w)) return true;
  return w.split(RegExp(r'\s+')).any(_headerWords.contains) && w.length <= 24;
}

/// Turns the lines into a table. The first row of the result is the header when
/// one was found, otherwise a made-up "Column 1, Column 2…" row.
/// The third value gives the page and height of every row, so that wrapped
/// notes can later be joined to the nearest transaction.
(List<List<String>>, bool, List<(int, double, double)>) linesToTable(List<PdfLine> lines) {
  PdfLine? header;
  for (final l in lines) {
    if (l.cells.length >= 2 && l.cells.where((c) => _isHeaderWord(c.text)).length >= 2) {
      header = l;
      break;
    }
  }
  if (header == null) {
    final width = lines.fold<int>(0, (m, l) => math.max(m, l.cells.length));
    return (
      [
        for (final l in lines) [for (var i = 0; i < width; i++) i < l.cells.length ? l.cells[i].text : ''],
      ],
      false,
      [for (final l in lines) (l.page, l.y, l.size)],
    );
  }
  final hdr = header.cells;
  final bounds = <double>[for (var i = 0; i + 1 < hdr.length; i++) (hdr[i].x1 + hdr[i + 1].x0) / 2];
  int colOf(PdfCell c) {
    final x = c.center;
    for (var i = 0; i < bounds.length; i++) {
      if (x < bounds[i]) return i;
    }
    return bounds.length;
  }

  final headerKey = hdr.map((c) => c.text.toLowerCase()).join('|');
  final table = <List<String>>[hdr.map((c) => c.text).toList()];
  final pos = <(int, double, double)>[(header.page, header.y, header.size)];
  final start = lines.indexOf(header);
  // On later pages, drop everything above a repeated header (page titles).
  final repeatAt = <int, int>{};
  for (var i = start + 1; i < lines.length; i++) {
    if (lines[i].cells.map((c) => c.text.toLowerCase()).join('|') == headerKey) {
      repeatAt[lines[i].page] = i;
    }
  }
  for (var i = start + 1; i < lines.length; i++) {
    final l = lines[i];
    final r = repeatAt[l.page];
    if (r != null && i <= r) continue;
    final row = List<String>.filled(hdr.length, '');
    for (final c in l.cells) {
      // A cell that runs over a column border may be two cells printed close
      // together (a long category next to its note). Split it at its widest
      // gap if the two sides then fall in different columns.
      if (c.pieces.length > 1 && bounds.any((b) => c.x0 < b && c.x1 > b)) {
        double gap(int j) => c.pieces[j].x0 - c.pieces[j - 1].x1;
        var at = 1;
        for (var j = 2; j < c.pieces.length; j++) {
          if (gap(j) > gap(at)) at = j;
        }
        // the gap between two columns is clearly wider than the gaps between words
        var second = 0.0;
        for (var j = 1; j < c.pieces.length; j++) {
          if (j != at && gap(j) > second) second = gap(j);
        }
        final clear = gap(at) >= c.size * 0.4 && gap(at) >= second * 2;
        final left = c.pieces.sublist(0, at), right = c.pieces.sublist(at);
        final kl = colOf(PdfCell(left.first.x0, left.last.x1, '', c.size));
        final kr = colOf(PdfCell(right.first.x0, right.last.x1, '', c.size));
        if (clear && kl != kr) {
          for (final (col, part) in [(kl, left), (kr, right)]) {
            final text = part.map((p) => p.text).join(' ');
            row[col] = row[col].isEmpty ? text : '${row[col]} $text';
          }
          continue;
        }
      }
      final k = colOf(c);
      row[k] = row[k].isEmpty ? c.text : '${row[k]} ${c.text}';
    }
    table.add(row);
    pos.add((l.page, l.y, l.size));
  }
  return (table, true, pos);
}
