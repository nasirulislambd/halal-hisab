import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:halal_hisab/data/models.dart';
import 'package:halal_hisab/import_export/ai_prompt.dart';
import 'package:halal_hisab/import_export/pdf_text.dart';
import 'package:halal_hisab/import_export/table_import.dart';
import 'package:halal_hisab/import_export/xlsx_reader.dart';
import 'package:halal_hisab/import_export/xlsx_writer.dart';
import 'package:halal_hisab/l10n/lang.dart';
import 'package:halal_hisab/report/report_renderer.dart';
import 'package:halal_hisab/report/report_xlsx.dart';

Uint8List _text(String s) => Uint8List.fromList(utf8.encode(s));

/// One text item per word, like many PDF makers write them.
List<PdfTextItem> _words(int page, double y, double x, String text, {double size = 10}) {
  final out = <PdfTextItem>[];
  for (final w in text.split(' ')) {
    final width = w.length * size * 0.5;
    out.add(PdfTextItem(page, x, y, x + width, size, w));
    x += width + size * 0.28;
  }
  return out;
}

void main() {
  setUp(() {
    Lang.language = AppLanguage.en;
  });

  test('a row number in front of the date is ignored (Bookkeeper PDF "12.  04/07/2026")', () {
    expect(parseDateLoose('12. 04/07/2026', DateOrder.auto)!.$1, DateTime(2026, 7, 4, 12));
    expect(parseDateLoose('1) 31/12/2024', DateOrder.auto)!.$1, DateTime(2024, 12, 31, 12));
    expect(parseDateLoose('12. Total', DateOrder.auto), isNull);
    final t = readTable(
      'a.csv',
      _text('Date,Type,Note,Amount\n1. 04/07/2026,Bajar,rice,- 150.0\n2. 13/07/2026,Extra income,dollar sell,180.0\n'),
    );
    final b = applyMapping(t, guessMapping(t)).bundle;
    expect(b.errors, isEmpty);
    expect(b.rows.length, 2);
    expect(b.rows[1].dateTime, DateTime(2026, 7, 13, 12));
    expect(b.totalDebit, 15000);
    expect(b.totalCredit, 18000);
  });

  test('PDF: a long category printed close to its note is split into two columns', () {
    final items = [
      ..._words(1, 700, 40, 'Date'),
      ..._words(1, 700, 120, 'Type'),
      ..._words(1, 700, 228, 'Note'),
      ..._words(1, 700, 480, 'Amount'),
      ..._words(1, 680, 40, '09/09/2026'),
      ..._words(1, 680, 120, 'Bajar'),
      ..._words(1, 680, 228, 'rice'),
      ..._words(1, 680, 480, '-140.0'),
      // the category ends at 220.6, the note starts at 228: only 0.74 em apart
      ..._words(1, 660, 40, '09/09/2026'),
      ..._words(1, 660, 120, 'Necessary Device long'),
      ..._words(1, 660, 228, 'domain renew'),
      ..._words(1, 660, 480, '-1400.0'),
      // a long category on its own runs over the border but is not split
      ..._words(1, 640, 40, '10/09/2026'),
      ..._words(1, 640, 120, 'Necessary Device long'),
      ..._words(1, 640, 480, '-20.0'),
    ];
    final (rows, header, _) = linesToTable(buildLines(items));
    expect(header, isTrue);
    expect(rows[2], ['09/09/2026', 'Necessary Device long', 'domain renew', '-1400.0']);
    expect(rows[3], ['10/09/2026', 'Necessary Device long', '', '-20.0']);
    // a normal row stays as it was
    expect(rows[1], ['09/09/2026', 'Bajar', 'rice', '-140.0']);
  });

  test('CSV in the AI prompt format imports exactly', () {
    final t = readTable(
      'halal_hisab_import.csv',
      _text(
        'date,time,type,category,note,amount\n'
        '04/07/2026,,debit,Bajar,"mach, jhinga",190.00\n'
        '04/07/2026,18:30,credit,Extra income,dollar sell,180.00\n'
        '05/07/2026,,debit,Cashout & Bank fee,,20\n'
        '06/07/2026,,debit,Family,"say ""hi""",1500.50\n',
      ),
    );
    final m = guessMapping(t);
    expect(m.col(ImportField.date), 0);
    expect(m.col(ImportField.time), 1);
    expect(m.col(ImportField.type), 2);
    expect(m.col(ImportField.category), 3);
    expect(m.col(ImportField.note), 4);
    expect(m.col(ImportField.amount), 5);
    final b = applyMapping(t, m).bundle;
    expect(b.errors, isEmpty);
    expect(b.rows.map((r) => r.type), [TxType.debit, TxType.credit, TxType.debit, TxType.debit]);
    expect(b.rows.map((r) => r.category), ['Bajar', 'Extra income', 'Cashout & Bank fee', 'Family']);
    expect(b.rows[0].note, 'mach, jhinga');
    expect(b.rows[3].note, 'say "hi"');
    expect(b.rows[1].dateTime, DateTime(2026, 7, 4, 18, 30));
    expect(b.totalDebit, 19000 + 2000 + 150050);
    expect(b.totalCredit, 18000);
  });

  test('the AI prompt names the exact header the importer reads', () {
    final p = aiImportPrompt(bangla: false);
    expect(p, contains('date,time,type,category,note,amount'));
    expect(p, isNot(contains('Bangla')));
    expect(aiImportPrompt(bangla: true), contains('Bangla'));
  });

  test('Excel report file opens and imports back into the app', () {
    final cats = {
      1: const TxCategory(id: 1, name: 'Bajar', color: 0xFF107552),
      2: const TxCategory(id: 2, name: 'Salary & bonus', color: 0xFFABDB59),
    };
    final now = DateTime(2026, 11, 25);
    final txns = [
      Txn(
        type: TxType.debit,
        amount: 15050,
        dateTime: DateTime(2026, 7, 4, 9, 15),
        categoryId: 1,
        note: 'mach, "fresh" <big>',
        createdAt: now,
      ),
      Txn(type: TxType.credit, amount: 3000000, dateTime: DateTime(2026, 7, 1, 10, 0), categoryId: 2, createdAt: now),
      Txn(
        type: TxType.debit,
        amount: 4000,
        dateTime: DateTime(2026, 7, 2, 23, 59),
        categoryId: 1,
        note: 'চাল',
        createdAt: now,
      ),
    ];
    final bytes = buildReportXlsx(
      ReportData(txns: txns, categories: cats, rangeText: 'July 2026', filterText: '', groupByCategory: false),
    );
    expect(XlsxReader.looksLikeZip(bytes), isTrue);
    final t = readTable('halal-hisab-report.xlsx', bytes);
    expect(t.source, TableSource.excel);
    expect(t.rows.first, ['Date', 'Time', 'Type', 'Category', 'Note', 'Amount']);
    final b = applyMapping(t, guessMapping(t)).bundle;
    expect(b.errors, isEmpty);
    expect(b.rows.length, 3);
    // sorted by date
    expect(b.rows.map((r) => r.dateTime), [
      DateTime(2026, 7, 1, 10, 0),
      DateTime(2026, 7, 2, 23, 59),
      DateTime(2026, 7, 4, 9, 15),
    ]);
    expect(b.rows.map((r) => r.category), ['Salary & bonus', 'Bajar', 'Bajar']);
    expect(b.rows[1].note, 'চাল');
    expect(b.rows[2].note, 'mach, "fresh" <big>');
    expect(b.rows[2].amount, 15050);
    expect(b.totalCredit, 3000000);
    expect(b.totalDebit, 19050);
    // the summary is on a second sheet, so the first sheet is a clean table
    expect(t.rows.length, 4);
  });

  test('xlsx writer: column names and odd sheet names', () {
    expect(XlsxWriter.colName(0), 'A');
    expect(XlsxWriter.colName(25), 'Z');
    expect(XlsxWriter.colName(26), 'AA');
    final s = XlsxSheet('a/b:c*?[x]')..add([const XlsxCell.text('x'), null, const XlsxCell.number(2.5)]);
    final rows = XlsxReader(XlsxWriter.build([s])).firstSheet();
    expect(rows, [
      ['x', '', '2.5'],
    ]);
  });
}
