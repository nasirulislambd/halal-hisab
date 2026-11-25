/// Reads the first sheet of an Excel (.xlsx) file into rows of text.
/// No external package: an .xlsx file is a zip archive of XML files.
library;

import 'dart:convert';
import 'dart:io' show ZLibDecoder;
import 'dart:typed_data';

class XlsxReader {
  XlsxReader(this.bytes);
  final Uint8List bytes;

  static bool looksLikeZip(Uint8List b) => b.length > 4 && b[0] == 0x50 && b[1] == 0x4B && b[2] == 3 && b[3] == 4;

  late final Map<String, (int, int, int, int)> _entries =
      _readDirectory(); // name -> (method, compSize, size, localOffset)

  Map<String, (int, int, int, int)> _readDirectory() {
    final bd = ByteData.sublistView(bytes);
    // End of central directory record: search backwards for its signature.
    var eocd = -1;
    for (var i = bytes.length - 22; i >= 0 && i >= bytes.length - 22 - 65535; i--) {
      if (bd.getUint32(i, Endian.little) == 0x06054b50) {
        eocd = i;
        break;
      }
    }
    if (eocd < 0) throw const FormatException('zip');
    final count = bd.getUint16(eocd + 10, Endian.little);
    var p = bd.getUint32(eocd + 16, Endian.little);
    final out = <String, (int, int, int, int)>{};
    for (var k = 0; k < count && p + 46 <= bytes.length; k++) {
      if (bd.getUint32(p, Endian.little) != 0x02014b50) break;
      final method = bd.getUint16(p + 10, Endian.little);
      final comp = bd.getUint32(p + 20, Endian.little);
      final size = bd.getUint32(p + 24, Endian.little);
      final nameLen = bd.getUint16(p + 28, Endian.little);
      final extraLen = bd.getUint16(p + 30, Endian.little);
      final commentLen = bd.getUint16(p + 32, Endian.little);
      final local = bd.getUint32(p + 42, Endian.little);
      final name = utf8.decode(bytes.sublist(p + 46, p + 46 + nameLen), allowMalformed: true);
      out[name] = (method, comp, size, local);
      p += 46 + nameLen + extraLen + commentLen;
    }
    return out;
  }

  String? _file(String name) {
    final e =
        _entries[name] ??
        _entries[_entries.keys.firstWhere((k) => k.toLowerCase() == name.toLowerCase(), orElse: () => '')];
    if (e == null) return null;
    final (method, comp, _, local) = e;
    final bd = ByteData.sublistView(bytes);
    final nameLen = bd.getUint16(local + 26, Endian.little);
    final extraLen = bd.getUint16(local + 28, Endian.little);
    final start = local + 30 + nameLen + extraLen;
    final data = Uint8List.sublistView(bytes, start, start + comp);
    final raw = switch (method) {
      0 => data,
      8 => Uint8List.fromList(ZLibDecoder(raw: true).convert(data)),
      _ => throw const FormatException('zip method'),
    };
    return utf8.decode(raw, allowMalformed: true);
  }

  /// Rows of the first sheet. Numbers stay as text ("45123" for an Excel date;
  /// the importer knows how to read those).
  List<List<String>> firstSheet() {
    final shared = <String>[];
    final ss = _file('xl/sharedStrings.xml');
    if (ss != null) {
      for (final m in RegExp(r'<si\b[^>]*>([\s\S]*?)</si>').allMatches(ss)) {
        shared.add(_texts(m.group(1)!));
      }
    }
    final sheetPath = _firstSheetPath();
    final xml = sheetPath == null ? null : _file(sheetPath);
    if (xml == null) throw const FormatException('sheet');
    final rows = <List<String>>[];
    for (final rm in RegExp(r'<row\b[^>]*?(?:/>|>([\s\S]*?)</row>)').allMatches(xml)) {
      final body = rm.group(1) ?? '';
      final cells = <int, String>{};
      var nextCol = 0;
      for (final cm in RegExp(r'<c\b([^>]*?)(?:/>|>([\s\S]*?)</c>)').allMatches(body)) {
        final attrs = cm.group(1)!;
        final inner = cm.group(2) ?? '';
        final ref = RegExp(r'\br="([A-Z]+)\d*"').firstMatch(attrs)?.group(1);
        final col = ref == null ? nextCol : _colIndex(ref);
        nextCol = col + 1;
        final t = RegExp(r'\bt="(\w+)"').firstMatch(attrs)?.group(1) ?? 'n';
        final v = RegExp(r'<v>([\s\S]*?)</v>').firstMatch(inner)?.group(1);
        String text;
        switch (t) {
          case 's':
            final i = int.tryParse(v ?? '');
            text = i != null && i < shared.length ? shared[i] : '';
          case 'inlineStr':
            text = _texts(inner);
          case 'b':
            text = v == '1' ? 'TRUE' : 'FALSE';
          default:
            text = _unescape(v ?? '');
        }
        cells[col] = text.trim();
      }
      if (cells.isEmpty) {
        rows.add([]);
        continue;
      }
      final width = cells.keys.reduce((a, b) => a > b ? a : b) + 1;
      rows.add([for (var i = 0; i < width; i++) cells[i] ?? '']);
    }
    // drop trailing empty rows
    while (rows.isNotEmpty && rows.last.every((c) => c.isEmpty)) {
      rows.removeLast();
    }
    return rows;
  }

  String? _firstSheetPath() {
    final wb = _file('xl/workbook.xml');
    final rels = _file('xl/_rels/workbook.xml.rels');
    if (wb != null && rels != null) {
      final rid =
          RegExp(r'<sheet\b[^>]*\br:id="([^"]+)"').firstMatch(wb)?.group(1) ??
          RegExp(r'<sheet\b[^>]*\bid="([^"]+)"').firstMatch(wb)?.group(1);
      if (rid != null) {
        for (final m in RegExp(r'<Relationship\b[^>]*>').allMatches(rels)) {
          final tag = m.group(0)!;
          if (tag.contains('Id="$rid"')) {
            var target = RegExp(r'Target="([^"]+)"').firstMatch(tag)?.group(1);
            if (target == null) break;
            if (target.startsWith('/')) return target.substring(1);
            return 'xl/$target';
          }
        }
      }
    }
    final sheets = _entries.keys.where((k) => k.startsWith('xl/worksheets/') && k.endsWith('.xml')).toList()..sort();
    return sheets.isEmpty ? null : sheets.first;
  }

  static int _colIndex(String letters) {
    var n = 0;
    for (final c in letters.codeUnits) {
      n = n * 26 + (c - 64);
    }
    return n - 1;
  }

  static String _texts(String xml) =>
      RegExp(r'<t\b[^>]*>([\s\S]*?)</t>').allMatches(xml).map((m) => _unescape(m.group(1)!)).join();

  static String _unescape(String s) => s
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) => String.fromCharCode(int.parse(m.group(1)!, radix: 16)))
      .replaceAllMapped(RegExp(r'&#(\d+);'), (m) => String.fromCharCode(int.parse(m.group(1)!)))
      .replaceAll('&amp;', '&');
}
