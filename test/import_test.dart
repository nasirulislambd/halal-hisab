import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:halal_hisab/data/models.dart';
import 'package:halal_hisab/import_export/table_import.dart';
import 'package:halal_hisab/l10n/lang.dart';

Uint8List _fixture(String name) => File('test/fixtures/$name').readAsBytesSync();
Uint8List _text(String s) => Uint8List.fromList(utf8.encode(s));

void main() {
  setUp(() {
    Lang.language = AppLanguage.en;
  });

  group('values', () {
    test('amounts', () {
      expect(parseAmountLoose('1,500')!.$1, 150000);
      expect(parseAmountLoose('-1,500.50')!.$1, -150050);
      expect(parseAmountLoose('৳ 28,60,785')!.$1, 286078500);
      expect(parseAmountLoose('1500 Tk')!.$1, 150000);
      expect(parseAmountLoose('(250)')!.$1, -25000);
      expect(parseAmountLoose('250-')!.$1, -25000);
      expect(parseAmountLoose('12,50')!.$1, 1250);
      expect(parseAmountLoose('1.234,50')!.$1, 123450);
      expect(parseAmountLoose('−৪৫০')!.$1, -45000);
      final dr = parseAmountLoose('1,234.00 Dr')!;
      expect(dr.$1, 123400);
      expect(dr.$2, TxType.debit);
      expect(parseAmountLoose('Bajar'), isNull);
      expect(parseAmountLoose('01.02.2024'), isNull);
      expect(parseAmountLoose(''), isNull);
    });

    test('dates', () {
      expect(parseDateLoose('31/12/2024', DateOrder.auto)!.$1, DateTime(2024, 12, 31, 12));
      expect(parseDateLoose('12/31/2024', DateOrder.auto)!.$1, DateTime(2024, 12, 31, 12));
      expect(parseDateLoose('03/04/2024', DateOrder.mdy)!.$1, DateTime(2024, 3, 4, 12));
      expect(parseDateLoose('2024-01-05', DateOrder.auto)!.$1, DateTime(2024, 1, 5, 12));
      expect(parseDateLoose('2024-01-05 14:30:00', DateOrder.auto), (DateTime(2024, 1, 5, 14, 30), true));
      expect(parseDateLoose('5 Jan 2024', DateOrder.auto)!.$1, DateTime(2024, 1, 5, 12));
      expect(parseDateLoose('Jan 5, 2024 2:15 PM', DateOrder.auto)!.$1, DateTime(2024, 1, 5, 14, 15));
      expect(parseDateLoose('05-Jan-24', DateOrder.auto)!.$1, DateTime(2024, 1, 5, 12));
      expect(parseDateLoose('Fri, 05 Jan 2024', DateOrder.auto)!.$1, DateTime(2024, 1, 5, 12));
      expect(parseDateLoose('০৫/০১/২০২৪', DateOrder.auto)!.$1, DateTime(2024, 1, 5, 12));
      expect(parseDateLoose('৫ জানুয়ারি ২০২৪', DateOrder.auto)!.$1, DateTime(2024, 1, 5, 12));
      expect(parseDateLoose('45296', DateOrder.auto)!.$1, DateTime(2024, 1, 5));
      expect(parseDateLoose('31/02/2024', DateOrder.auto), isNull);
      expect(parseDateLoose('Total', DateOrder.auto), isNull);
      expect(parseDateLoose('1500', DateOrder.auto), isNull);
    });
  });

  test('CSV with semicolons, guessed columns and signed amounts', () {
    final t = readTable(
      'export.csv',
      _text(
        'Date;Type;Note;Amount\n01/01/2024;Bajar;"rice; oil";-1.500,00\n'
        '02/01/2024;Fiverr;;12.000,00\n03/01/2024;Bajar;fish;-850\nTotal;;;9650\n',
      ),
    );
    expect(t.hasHeader, isTrue);
    final m = guessMapping(t);
    expect(m.col(ImportField.date), 0);
    expect(m.col(ImportField.type), 1);
    expect(m.col(ImportField.note), 2);
    expect(m.col(ImportField.amount), 3);
    final r = applyMapping(t, m);
    final b = r.bundle;
    expect(b.rows.length, 3);
    expect(b.rows[0].category, 'Bajar');
    expect(b.rows[0].note, 'rice; oil');
    expect(b.rows[0].type, TxType.debit);
    expect(b.rows[0].amount, 150000);
    expect(b.rows[1].type, TxType.credit);
    expect(b.totalCredit - b.totalDebit, 965000);
    expect(b.errors.length, 1); // the Total line has an amount but no date
  });

  test('CSV without a header, US dates, all expenses', () {
    final t = readTable('x.txt', _text('12/25/2024,Gift for mother,Family,2500\n12/26/2024,Bus,Travel,60\n'));
    expect(t.hasHeader, isFalse);
    final m = guessMapping(t);
    expect(m.col(ImportField.date), 0);
    expect(m.col(ImportField.amount), 3);
    expect(m.col(ImportField.category), 2);
    expect(m.col(ImportField.note), 1);
    m.signMode = SignMode.allExpense;
    final b = applyMapping(t, m).bundle;
    expect(b.rows.length, 2);
    expect(b.rows.first.dateTime, DateTime(2024, 12, 25, 12));
    expect(b.rows.every((r) => r.type == TxType.debit), isTrue);
  });

  test('Excel statement with withdrawal / deposit columns', () {
    final t = readTable('statement.xlsx', _fixture('sample.xlsx'));
    expect(t.source, TableSource.excel);
    expect(t.rows.first, ['Transaction Date', 'Particulars', 'Head', 'Withdrawal', 'Deposit', 'Balance']);
    final m = guessMapping(t);
    expect(m.col(ImportField.date), 0);
    expect(m.col(ImportField.note), 1);
    expect(m.col(ImportField.category), 2);
    expect(m.col(ImportField.expense), 3);
    expect(m.col(ImportField.income), 4);
    expect(m.col(ImportField.amount), -1);
    final b = applyMapping(t, m).bundle;
    expect(b.rows.length, 12);
    expect(b.rows.first.dateTime, DateTime(2024, 5, 1, 9, 15));
    expect(b.rows.first.type, TxType.credit);
    expect(b.rows.first.amount, 3000050);
    expect(b.rows.first.note, 'Salary & bonus <0>');
    expect(b.rows[1].type, TxType.debit);
    expect(b.rows[1].amount, 25000);
  });

  test('PDF in the old Bookkeeper layout (Date | Type | Note | Amount), 2 pages', () {
    final t = readTable('bookkeeper.pdf', _fixture('sample_bookkeeper.pdf'));
    expect(t.source, TableSource.pdf);
    expect(t.rows.first, ['Date', 'Type', 'Note', 'Amount']);
    final m = guessMapping(t);
    final r = applyMapping(t, m);
    final b = r.bundle;
    expect(b.rows.length, 60);
    expect(b.rows.first.dateTime, DateTime(2024, 1, 1, 12));
    expect(b.rows.first.category, 'Bajar');
    // a note that wrapped onto two lines is joined back together
    expect(b.rows.first.note, 'Monthly payment for the shared flat and electricity bill');
    expect(b.rows[2].type, TxType.credit);
    expect(b.rows[2].amount, 1202000);
    var credit = 0, debit = 0;
    for (var i = 0; i < 60; i++) {
      if (i % 6 == 2) {
        credit += (12000 + i * 10) * 100;
      } else {
        debit += (500 + i * 25) * 100;
      }
    }
    expect(b.totalCredit, credit);
    expect(b.totalDebit, debit);
    expect(b.rows.last.dateTime, DateTime(2024, 2, 29, 12));
  });

  test('PDF with a No. column, wrapped categories and notes below the row, 2 pages', () {
    final t = readTable('Bookkeeper.pdf', _fixture('sample_bookkeeper_wrapped.pdf'));
    expect(t.rows.first, ['No.', 'Date', 'Type', 'Note', 'Amount']);
    final m = guessMapping(t);
    expect(m.col(ImportField.date), 1);
    expect(m.col(ImportField.amount), 4);
    final r = applyMapping(t, m);
    final b = r.bundle;
    expect(b.rows.length, 40);
    expect(b.rows[0].note, 'Paid at the corner shop for rice, lentils, oil and some vegetables');
    expect(b.rows[1].category, 'Cashout & Bank fee charges');
    expect(b.rows[1].note, 'note 1');
    expect(b.rows[5].category, 'Cashout & Bank fee charges');
    expect(b.rows[5].note, 'Paid at the corner shop for rice, lentils, oil and some vegetables');
    expect(b.rows[2].type, TxType.credit);
    expect(b.rows.last.dateTime, DateTime(2026, 8, 12, 12));
    var credit = 0, debit = 0;
    for (var i = 0; i < 40; i++) {
      if (i % 4 == 2) {
        credit += (2500 + i) * 100;
      } else {
        debit += (100 + i * 7) * 100;
      }
    }
    expect(b.totalCredit, credit);
    expect(b.totalDebit, debit);
  });

  test('amount followed by a balance in brackets', () {
    expect(parseAmountLoose('-140.00 (৳ 3,050.00)')!.$1, -14000);
    expect(parseAmountLoose('(250)')!.$1, -25000);
  });

  test('PDF bank layout with separate debit / credit columns', () {
    final t = readTable('bank.pdf', _fixture('sample_bank.pdf'));
    final m = guessMapping(t);
    expect(m.col(ImportField.expense), 3);
    expect(m.col(ImportField.income), 4);
    final b = applyMapping(t, m).bundle;
    expect(b.rows.length, 30);
    expect(b.rows[1].type, TxType.credit);
    expect(b.rows[1].amount, 2500150);
    expect(b.rows[0].note, 'Item (#0) cost');
    expect(b.rows[0].amount, 10000);
  });

  test('category mapping renames categories from the file', () {
    final t = readTable('a.csv', _text('date,category,amount\n01/01/2024,Bazar,-100\n02/01/2024,,-50\n'));
    final m = guessMapping(t)
      ..categoryMap['bazar'] = 'Bajar'
      ..defaultCategory = 'Others';
    final b = applyMapping(t, m).bundle;
    expect(b.rows.map((r) => r.category), ['Bajar', 'Others']);
  });

  test('a title column goes in front of the note, categories come from the file', () {
    final t = readTable(
      'b.csv',
      _text('Date,Title,Category,Note,Amount\n01/01/2024,Rice,Bazar,5 kg,-450\n02/01/2024,Salary,Job,,30000\n'),
    );
    final m = guessMapping(t);
    expect(m.col(ImportField.title), 1);
    expect(m.col(ImportField.category), 2);
    expect(m.col(ImportField.note), 3);
    final b = applyMapping(t, m).bundle;
    expect(b.rows.map((r) => r.note), ['Rice - 5 kg', 'Salary']);
    expect(b.categoryNames, {'Bazar', 'Job'});
  });

  test('unreadable files give a clear error', () {
    expect(() => readTable('x.pdf', _text('%PDF-1.4\n%%EOF')), throwsA(isA<TableReadException>()));
    expect(
      () => readTable('x.xls', Uint8List.fromList([0xD0, 0xCF, 0x11, 0xE0, 0, 0, 0, 0, 0])),
      throwsA(isA<TableReadException>()),
    );
  });
}
