/// Writes a small Excel (.xlsx) file. No external package: an .xlsx file is a
/// zip archive of a few XML files, which we build by hand.
library;

import 'dart:convert';
import 'dart:io' show ZLibEncoder;
import 'dart:typed_data';

/// One cell. Use [XlsxCell.text], [XlsxCell.number], [XlsxCell.money] or [XlsxCell.date].
class XlsxCell {
  const XlsxCell._(this.kind, this.text, this.value);
  const XlsxCell.text(String t) : this._(0, t, 0);
  const XlsxCell.number(num v) : this._(1, '', v);

  /// A number shown with thousands separators and 2 decimals.
  const XlsxCell.money(num v) : this._(2, '', v);

  /// Bold text (headers).
  const XlsxCell.bold(String t) : this._(3, t, 0);
  XlsxCell.date(DateTime d) : this._(4, '', excelSerial(d));
  XlsxCell.dateTime(DateTime d) : this._(5, '', excelSerial(d));

  final int kind;
  final String text;
  final num value;

  /// Days since 1899-12-30 (how Excel stores dates), with the time as a fraction.
  static double excelSerial(DateTime d) {
    final u = DateTime.utc(d.year, d.month, d.day, d.hour, d.minute);
    return u.difference(DateTime.utc(1899, 12, 30)).inMinutes / 1440;
  }
}

class XlsxSheet {
  XlsxSheet(this.name, {this.columnWidths = const []});
  final String name;
  final List<double> columnWidths;
  final List<List<XlsxCell?>> rows = [];

  void add(List<XlsxCell?> row) => rows.add(row);
}

class XlsxWriter {
  /// Builds the file. The first sheet is the one Excel (and our importer) opens first.
  static Uint8List build(List<XlsxSheet> sheets) {
    final files = <String, String>{
      '[Content_Types].xml': _contentTypes(sheets.length),
      '_rels/.rels':
          '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
          '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
          '</Relationships>',
      'xl/workbook.xml': _workbook(sheets),
      'xl/_rels/workbook.xml.rels': _workbookRels(sheets.length),
      'xl/styles.xml': _styles,
      for (var i = 0; i < sheets.length; i++) 'xl/worksheets/sheet${i + 1}.xml': _sheet(sheets[i]),
    };
    return _zip({for (final e in files.entries) e.key: utf8.encode(e.value)});
  }

  static String _contentTypes(int n) =>
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
      '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
      '${[for (var i = 1; i <= n; i++) '<Override PartName="/xl/worksheets/sheet$i.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'].join()}'
      '</Types>';

  static String _workbook(List<XlsxSheet> sheets) {
    final used = <String>{};
    String safeName(String n) {
      var s = n.replaceAll(RegExp(r'[\\/?*\[\]:]'), ' ').trim();
      if (s.isEmpty) s = 'Sheet';
      if (s.length > 31) s = s.substring(0, 31);
      var k = s, i = 2;
      while (!used.add(k.toLowerCase())) {
        k = '${s.length > 28 ? s.substring(0, 28) : s} ${i++}';
      }
      return k;
    }

    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>'
        '${[for (var i = 0; i < sheets.length; i++) '<sheet name="${_esc(safeName(sheets[i].name))}" sheetId="${i + 1}" r:id="rId${i + 1}"/>'].join()}'
        '</sheets></workbook>';
  }

  static String _workbookRels(int n) =>
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '${[for (var i = 1; i <= n; i++) '<Relationship Id="rId$i" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet$i.xml"/>'].join()}'
      '<Relationship Id="rId${n + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
      '</Relationships>';

  // Style index: 0 normal, 1 money, 2 bold, 3 date, 4 date + time
  static const _styles =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
      '<numFmts count="3"><numFmt numFmtId="164" formatCode="#,##0.00"/>'
      '<numFmt numFmtId="165" formatCode="dd/mm/yyyy"/><numFmt numFmtId="166" formatCode="dd/mm/yyyy hh:mm"/></numFmts>'
      '<fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts>'
      '<fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills>'
      '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
      '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
      '<cellXfs count="5">'
      '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
      '<xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
      '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/>'
      '<xf numFmtId="165" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
      '<xf numFmtId="166" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
      '</cellXfs></styleSheet>';

  static String _sheet(XlsxSheet s) {
    final b = StringBuffer(
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">',
    );
    // keep the header row visible while scrolling
    b.write(
      '<sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>',
    );
    if (s.columnWidths.isNotEmpty) {
      b.write('<cols>');
      for (var i = 0; i < s.columnWidths.length; i++) {
        b.write('<col min="${i + 1}" max="${i + 1}" width="${s.columnWidths[i]}" customWidth="1"/>');
      }
      b.write('</cols>');
    }
    b.write('<sheetData>');
    for (var r = 0; r < s.rows.length; r++) {
      b.write('<row r="${r + 1}">');
      final row = s.rows[r];
      for (var c = 0; c < row.length; c++) {
        final cell = row[c];
        if (cell == null) continue;
        final ref = '${colName(c)}${r + 1}';
        switch (cell.kind) {
          case 0:
          case 3:
            if (cell.text.isEmpty) continue;
            final style = cell.kind == 3 ? ' s="2"' : '';
            b.write('<c r="$ref" t="inlineStr"$style><is><t xml:space="preserve">${_esc(cell.text)}</t></is></c>');
          default:
            final style = switch (cell.kind) {
              2 => ' s="1"',
              4 => ' s="3"',
              5 => ' s="4"',
              _ => '',
            };
            b.write('<c r="$ref"$style><v>${_num(cell.value)}</v></c>');
        }
      }
      b.write('</row>');
    }
    b.write('</sheetData></worksheet>');
    return b.toString();
  }

  static String _num(num v) {
    if (v is int || v == v.roundToDouble() && v.abs() < 1e15) return v.toInt().toString();
    // up to 6 decimals is plenty (a minute is 0.000694 of a day)
    var s = v.toStringAsFixed(6);
    s = s.replaceFirst(RegExp(r'0+$'), '');
    return s.endsWith('.') ? s.substring(0, s.length - 1) : s;
  }

  static String colName(int c) {
    var n = c + 1;
    var s = '';
    while (n > 0) {
      final m = (n - 1) % 26;
      s = String.fromCharCode(65 + m) + s;
      n = (n - 1) ~/ 26;
    }
    return s;
  }

  static String _esc(String s) {
    final b = StringBuffer();
    for (final r in s.runes) {
      if (r == 0x26) {
        b.write('&amp;');
      } else if (r == 0x3C) {
        b.write('&lt;');
      } else if (r == 0x3E) {
        b.write('&gt;');
      } else if (r == 0x22) {
        b.write('&quot;');
      } else if (r < 0x20 && r != 0x09 && r != 0x0A && r != 0x0D) {
        // control characters are not allowed in XML
        continue;
      } else {
        b.writeCharCode(r);
      }
    }
    return b.toString();
  }

  // ------------------------------------------------------------------ zip

  static Uint8List _zip(Map<String, List<int>> files) {
    final out = BytesBuilder();
    final central = BytesBuilder();
    var count = 0;
    for (final e in files.entries) {
      final name = utf8.encode(e.key);
      final data = e.value;
      final crc = _crc32(data);
      final comp = ZLibEncoder(raw: true, level: 6).convert(data);
      final offset = out.length;
      final local = ByteData(30)
        ..setUint32(0, 0x04034b50, Endian.little)
        ..setUint16(4, 20, Endian.little)
        ..setUint16(6, 0x0800, Endian.little) // UTF-8 names
        ..setUint16(8, 8, Endian.little) // deflate
        ..setUint16(10, 0, Endian.little)
        ..setUint16(12, 0x21, Endian.little) // 1980-01-01
        ..setUint32(14, crc, Endian.little)
        ..setUint32(18, comp.length, Endian.little)
        ..setUint32(22, data.length, Endian.little)
        ..setUint16(26, name.length, Endian.little)
        ..setUint16(28, 0, Endian.little);
      out
        ..add(local.buffer.asUint8List())
        ..add(name)
        ..add(comp);
      final cd = ByteData(46)
        ..setUint32(0, 0x02014b50, Endian.little)
        ..setUint16(4, 20, Endian.little)
        ..setUint16(6, 20, Endian.little)
        ..setUint16(8, 0x0800, Endian.little)
        ..setUint16(10, 8, Endian.little)
        ..setUint16(12, 0, Endian.little)
        ..setUint16(14, 0x21, Endian.little)
        ..setUint32(16, crc, Endian.little)
        ..setUint32(20, comp.length, Endian.little)
        ..setUint32(24, data.length, Endian.little)
        ..setUint16(28, name.length, Endian.little)
        ..setUint32(42, offset, Endian.little);
      central
        ..add(cd.buffer.asUint8List())
        ..add(name);
      count++;
    }
    final cdStart = out.length;
    final cdBytes = central.takeBytes();
    out.add(cdBytes);
    final end = ByteData(22)
      ..setUint32(0, 0x06054b50, Endian.little)
      ..setUint16(8, count, Endian.little)
      ..setUint16(10, count, Endian.little)
      ..setUint32(12, cdBytes.length, Endian.little)
      ..setUint32(16, cdStart, Endian.little);
    out.add(end.buffer.asUint8List());
    return out.takeBytes();
  }

  static final List<int> _crcTable = List<int>.generate(256, (n) {
    var c = n;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
    }
    return c;
  });

  static int _crc32(List<int> data) {
    var c = 0xFFFFFFFF;
    for (final b in data) {
      c = _crcTable[(c ^ b) & 0xFF] ^ (c >> 8);
    }
    return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
  }
}
