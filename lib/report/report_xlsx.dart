import 'dart:typed_data';

import '../data/models.dart';
import '../import_export/xlsx_writer.dart';
import '../l10n/lang.dart';
import '../utils/bn_date.dart';
import 'report_renderer.dart';

/// Excel version of the report.
///
/// Sheet 1 "Transactions" is a plain table (one header row, one row per
/// transaction) so the same file can be imported back into Halal Hisab or
/// opened in Excel / Google Sheets. Sheet 2 "Summary" has the totals. Sheet 3 "Loans" is
/// there only when the period has loans.
/// Column names stay in English on purpose: the importer recognises them.
Uint8List buildReportXlsx(ReportData d) {
  final list = [...d.txns];
  if (d.groupByCategory) {
    list.sort((a, b) {
      final c = d.catName(a.categoryId).toLowerCase().compareTo(d.catName(b.categoryId).toLowerCase());
      return c != 0 ? c : a.dateTime.compareTo(b.dateTime);
    });
  } else {
    list.sort((a, b) => a.dateTime.compareTo(b.dateTime));
  }

  final tx = XlsxSheet('Transactions', columnWidths: const [12, 8, 9, 22, 44, 14])
    ..add(const [
      XlsxCell.bold('Date'),
      XlsxCell.bold('Time'),
      XlsxCell.bold('Type'),
      XlsxCell.bold('Category'),
      XlsxCell.bold('Note'),
      XlsxCell.bold('Amount'),
    ]);
  for (final t in list) {
    tx.add([
      XlsxCell.date(t.dateTime),
      XlsxCell.text('${two(t.dateTime.hour)}:${two(t.dateTime.minute)}'),
      XlsxCell.text(t.type.name), // debit / credit
      XlsxCell.text(d.catName(t.categoryId)),
      XlsxCell.text(t.note),
      XlsxCell.money(t.signedAmount / 100),
    ]);
  }

  // Summary: totals, then each category
  final byCat = <String, (int, int, int)>{}; // name -> (income, expense, count)
  for (final t in list) {
    final n = d.catName(t.categoryId);
    final (i, e, c) = byCat[n] ?? (0, 0, 0);
    byCat[n] = t.type == TxType.credit ? (i + t.amount, e, c + 1) : (i, e + t.amount, c + 1);
  }
  final cats = byCat.entries.toList()..sort((a, b) => (b.value.$1 + b.value.$2).compareTo(a.value.$1 + a.value.$2));

  final sum = XlsxSheet(tr('সারাংশ', 'Summary'), columnWidths: const [34, 14, 14, 14, 12])
    ..add([XlsxCell.bold(tr('হালাল হিসাব রিপোর্ট', 'Halal Hisab report'))])
    ..add([XlsxCell.text(tr('সময়', 'Period')), XlsxCell.text(d.rangeText)]);
  if (d.filterText.isNotEmpty) sum.add([XlsxCell.text(tr('ফিল্টার', 'Filter')), XlsxCell.text(d.filterText)]);
  sum
    ..add([XlsxCell.text(tr('লেনদেন', 'Transactions')), XlsxCell.number(list.length)])
    ..add([XlsxCell.text(tr('মোট আয়', 'Total income')), XlsxCell.money(d.credit / 100)])
    ..add([XlsxCell.text(tr('মোট খরচ', 'Total expense')), XlsxCell.money(d.debit / 100)]);
  if (d.loans.isNotEmpty) sum.add([XlsxCell.text(tr('দেনা-পাওনা', 'Loans')), XlsxCell.money(d.loanBalance / 100)]);
  if (d.opening == null) {
    sum.add([XlsxCell.text(tr('ব্যালেন্স', 'Balance')), XlsxCell.money(d.balance / 100)]);
  } else {
    if (d.window.start != null) sum.add([XlsxCell.text(d.openingLabel), XlsxCell.money(d.opening! / 100)]);
    sum
      ..add([XlsxCell.text(tr('এই সময়ে', 'In this period')), XlsxCell.money(d.balance / 100)])
      ..add([XlsxCell.bold(d.closingLabel), XlsxCell.money(d.closing / 100)]);
  }
  if (d.loans.isNotEmpty) {
    sum
      ..add([
        XlsxCell.text(tr('দেওয়া বাকি (সময়ের শেষে)', 'Still to pay (end of period)')),
        XlsxCell.money(d.unpaidAtEnd(LoanSide.taken) / 100),
      ])
      ..add([
        XlsxCell.text(tr('পাওয়া বাকি (সময়ের শেষে)', 'Still to receive (end of period)')),
        XlsxCell.money(d.unpaidAtEnd(LoanSide.given) / 100),
      ]);
  }
  sum
    ..add(const [])
    ..add([
      XlsxCell.bold(tr('ক্যাটাগরি', 'Category')),
      XlsxCell.bold(tr('আয়', 'Income')),
      XlsxCell.bold(tr('খরচ', 'Expense')),
      XlsxCell.bold(tr('মোট', 'Net')),
      XlsxCell.bold(tr('লেনদেন', 'Count')),
    ]);
  for (final c in cats) {
    final (i, e, n) = c.value;
    sum.add([
      XlsxCell.text(c.key),
      XlsxCell.money(i / 100),
      XlsxCell.money(e / 100),
      XlsxCell.money((i - e) / 100),
      XlsxCell.number(n),
    ]);
  }
  if (d.loans.isEmpty) return XlsxWriter.build([tx, sum]);

  final loans = XlsxSheet('Loans', columnWidths: const [12, 9, 24, 40, 14, 12])
    ..add(const [
      XlsxCell.bold('Date'),
      XlsxCell.bold('Side'),
      XlsxCell.bold('Name'),
      XlsxCell.bold('Note'),
      XlsxCell.bold('Amount'),
      XlsxCell.bold('Paid on'),
    ]);
  for (final l in d.loans) {
    final paid = d.paidBy(l);
    loans.add([
      XlsxCell.date(l.date),
      XlsxCell.text(l.side.name), // taken / given
      XlsxCell.text(l.name),
      XlsxCell.text(l.note),
      XlsxCell.money(l.amount / 100),
      paid == null ? const XlsxCell.text('') : XlsxCell.date(paid),
    ]);
  }
  return XlsxWriter.build([tx, sum, loans]);
}
