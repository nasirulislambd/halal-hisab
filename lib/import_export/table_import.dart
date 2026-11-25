/// Bulk import from any table-like file: CSV / TSV / TXT, Excel (.xlsx) and PDF.
///
/// Every file is first turned into a plain table of text ([RawTable]). The user
/// then tells us (or we guess) which column holds the date, amount, category and
/// note ([ColumnMapping]), and [applyMapping] turns the rows into transactions.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../data/models.dart';
import '../l10n/lang.dart';
import 'backup_service.dart';
import 'pdf_text.dart';
import 'xlsx_reader.dart';

enum TableSource { csv, excel, pdf }

class RawTable {
  RawTable({required this.rows, required this.source, this.hasHeader = true, this.positions});

  /// All rows, the header (if any) first.
  final List<List<String>> rows;
  final TableSource source;

  /// Our guess whether the first row is a header.
  final bool hasHeader;

  /// PDF only: (page, height on the page, font size) of each row, used to join wrapped text.
  final List<(int, double, double)>? positions;

  int get width => rows.fold(0, (m, r) => r.length > m ? r.length : m);

  String cell(int row, int col) => row < rows.length && col >= 0 && col < rows[row].length ? rows[row][col].trim() : '';
}

class TableReadException implements Exception {
  TableReadException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Reads a file into a table. Throws [TableReadException] with a readable message.
RawTable readTable(String fileName, Uint8List bytes) {
  final lower = fileName.toLowerCase();
  if (PdfTextExtractor.looksLikePdf(bytes) || lower.endsWith('.pdf')) {
    final List<PdfTextItem> items;
    try {
      items = PdfTextExtractor(bytes).extract();
    } on PdfImportException catch (e) {
      throw TableReadException(
        e.kind == 'encrypted'
            ? tr(
                'এই PDF-এ পাসওয়ার্ড দেওয়া। পাসওয়ার্ড ছাড়া PDF বা CSV দিয়ে চেষ্টা করুন।',
                'This PDF is password protected. Try a PDF without a password, or a CSV file.',
              )
            : tr('PDF ফাইলটা পড়া যায়নি।', 'Could not read this PDF.'),
      );
    } catch (_) {
      throw TableReadException(tr('PDF ফাইলটা পড়া যায়নি।', 'Could not read this PDF.'));
    }
    if (items.where((i) => i.text.trim().isNotEmpty).length < 3) {
      throw TableReadException(
        tr(
          'এই PDF-এ লেখা খুঁজে পাওয়া যায়নি (সম্ভবত স্ক্যান করা ছবি)। যে অ্যাপ থেকে PDF বানিয়েছেন, সেখান থেকে CSV বা Excel বের করে দেখুন।',
          'No text found in this PDF (it is probably a scanned picture). Try exporting CSV or Excel from the app that made it.',
        ),
      );
    }
    final (rows, header, pos) = linesToTable(buildLines(items));
    return RawTable(rows: rows, source: TableSource.pdf, hasHeader: header, positions: pos);
  }
  if (XlsxReader.looksLikeZip(bytes) || lower.endsWith('.xlsx')) {
    try {
      final rows = XlsxReader(bytes).firstSheet();
      return RawTable(rows: rows, source: TableSource.excel, hasHeader: _looksLikeHeader(rows));
    } catch (_) {
      throw TableReadException(
        tr(
          'Excel ফাইলটা পড়া যায়নি। CSV হিসেবে সেভ করে চেষ্টা করুন।',
          'Could not read this Excel file. Try saving it as CSV.',
        ),
      );
    }
  }
  if (lower.endsWith('.xls') || (bytes.length > 8 && bytes[0] == 0xD0 && bytes[1] == 0xCF)) {
    throw TableReadException(
      tr(
        'পুরনো .xls ফাইল চলে না। Excel-এ খুলে .xlsx বা CSV হিসেবে সেভ করুন।',
        'Old .xls files are not supported. Open it in Excel and save as .xlsx or CSV.',
      ),
    );
  }
  var text = _decodeText(bytes);
  if (text.startsWith('﻿')) text = text.substring(1);
  final rows = splitDelimited(text, detectDelimiter(text));
  while (rows.isNotEmpty && rows.last.every((c) => c.trim().isEmpty)) {
    rows.removeLast();
  }
  if (rows.isEmpty) throw TableReadException(tr('ফাইল খালি', 'The file is empty'));
  return RawTable(rows: rows, source: TableSource.csv, hasHeader: _looksLikeHeader(rows));
}

String _decodeText(Uint8List b) {
  // UTF-16 with BOM (some Excel exports)
  if (b.length >= 2 && b[0] == 0xFF && b[1] == 0xFE) {
    final units = <int>[for (var i = 2; i + 1 < b.length; i += 2) b[i] | (b[i + 1] << 8)];
    return String.fromCharCodes(units);
  }
  if (b.length >= 2 && b[0] == 0xFE && b[1] == 0xFF) {
    final units = <int>[for (var i = 2; i + 1 < b.length; i += 2) (b[i] << 8) | b[i + 1]];
    return String.fromCharCodes(units);
  }
  try {
    return utf8.decode(b);
  } catch (_) {
    return latin1.decode(b);
  }
}

String detectDelimiter(String text) {
  final lines = const LineSplitter().convert(text).where((l) => l.trim().isNotEmpty).take(30).toList();
  var best = ',';
  var bestScore = -1.0;
  for (final d in [',', ';', '\t', '|']) {
    final counts = lines.map((l) => _countOutsideQuotes(l, d)).toList();
    if (counts.isEmpty) continue;
    final nonZero = counts.where((c) => c > 0).length;
    if (nonZero == 0) continue;
    // most lines should have the same, non-zero count
    final freq = <int, int>{};
    for (final c in counts) {
      freq[c] = (freq[c] ?? 0) + 1;
    }
    final mode = freq.entries.reduce((a, b) => a.value >= b.value ? a : b);
    final score = mode.key == 0 ? 0.0 : mode.value / counts.length + mode.key / 1000;
    if (score > bestScore) {
      bestScore = score;
      best = d;
    }
  }
  return best;
}

int _countOutsideQuotes(String l, String d) {
  var n = 0;
  var q = false;
  for (var i = 0; i < l.length; i++) {
    final ch = l[i];
    if (ch == '"') q = !q;
    if (!q && ch == d) n++;
  }
  return n;
}

List<List<String>> splitDelimited(String s, String delim) {
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var inQ = false;
  for (var i = 0; i < s.length; i++) {
    final ch = s[i];
    if (inQ) {
      if (ch == '"') {
        if (i + 1 < s.length && s[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          inQ = false;
        }
      } else {
        cell.write(ch);
      }
    } else if (ch == '"' && cell.toString().trim().isEmpty) {
      cell.clear();
      inQ = true;
    } else if (ch == delim) {
      row.add(cell.toString());
      cell.clear();
    } else if (ch == '\n' || ch == '\r') {
      if (ch == '\r' && i + 1 < s.length && s[i + 1] == '\n') i++;
      row.add(cell.toString());
      cell.clear();
      rows.add(row);
      row = <String>[];
    } else {
      cell.write(ch);
    }
  }
  if (cell.isNotEmpty || row.isNotEmpty) {
    row.add(cell.toString());
    rows.add(row);
  }
  return rows;
}

bool _looksLikeHeader(List<List<String>> rows) {
  if (rows.isEmpty) return false;
  final first = rows.first;
  final hasWord = first.any((c) => _fieldForHeader(c) != null);
  final hasValue = first.any((c) => parseDateLoose(c, DateOrder.dmy) != null || parseAmountLoose(c) != null);
  return hasWord || !hasValue;
}

// ------------------------------------------------------------------ mapping

enum ImportField { date, time, amount, income, expense, type, category, title, note }

enum DateOrder { auto, dmy, mdy, ymd }

/// What a plain (unsigned) amount means.
enum SignMode {
  /// minus = expense, plus = income (like the old Bookkeeper PDF)
  signed,
  allExpense,
  allIncome,
}

class ColumnMapping {
  ColumnMapping();

  final Map<ImportField, int> columns = {};
  bool hasHeader = true;
  DateOrder dateOrder = DateOrder.auto;
  SignMode signMode = SignMode.signed;

  /// Category name for rows without one.
  String defaultCategory = 'Others';

  /// Category name in the file (lowercase) -> category name to use.
  final Map<String, String> categoryMap = {};

  int col(ImportField f) => columns[f] ?? -1;

  ColumnMapping copy() {
    final m = ColumnMapping()
      ..hasHeader = hasHeader
      ..dateOrder = dateOrder
      ..signMode = signMode
      ..defaultCategory = defaultCategory;
    m.columns.addAll(columns);
    m.categoryMap.addAll(categoryMap);
    return m;
  }
}

const _headerNames = <ImportField, List<String>>{
  ImportField.date: ['date', 'তারিখ', 'txn date', 'transaction date', 'value date', 'posting date', 'day', 'dated'],
  ImportField.time: ['time', 'সময়'],
  ImportField.amount: ['amount', 'টাকা', 'amt', 'value', 'sum', 'পরিমাণ', 'amount (৳)', 'amount bdt', 'total'],
  ImportField.income: [
    'credit',
    'income',
    'deposit',
    'deposits',
    'cr',
    'in',
    'received',
    'আয়',
    'জমা',
    'credit amount',
    'money in',
    'inflow',
  ],
  ImportField.expense: [
    'debit',
    'expense',
    'expenses',
    'withdrawal',
    'withdrawals',
    'dr',
    'out',
    'paid',
    'খরচ',
    'ব্যয়',
    'উত্তোলন',
    'debit amount',
    'money out',
    'outflow',
    'spent',
  ],
  ImportField.type: [
    'type',
    'ধরন',
    'kind',
    'txn type',
    'transaction type',
    'dr/cr',
    'cr/dr',
    'debit/credit',
    'credit/debit',
    'in/out',
  ],
  ImportField.category: [
    'category',
    'ক্যাটাগরি',
    'খাত',
    'head',
    'tag',
    'group',
    'sub category',
    'subcategory',
    'account head',
  ],
  ImportField.title: [
    'title',
    'শিরোনাম',
    'বিষয়',
    'subject',
    'item',
    'items',
    'purpose',
    'name',
    'নাম',
    'reference',
    'ref',
    'product',
  ],
  ImportField.note: [
    'note',
    'notes',
    'description',
    'details',
    'particulars',
    'remarks',
    'remark',
    'narration',
    'memo',
    'নোট',
    'বিবরণ',
    'payee',
    'comment',
    'comments',
  ],
};

ImportField? _fieldForHeader(String h) {
  final n = h.toLowerCase().replaceAll(RegExp(r'[_\.:*]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  if (n.isEmpty) return null;
  for (final e in _headerNames.entries) {
    if (e.value.contains(n)) return e.key;
  }
  // "Transaction Date (dd/mm/yyyy)" and similar
  for (final e in _headerNames.entries) {
    for (final w in e.value) {
      if (w.length >= 4 && n.split(' ').contains(w)) return e.key;
    }
  }
  return null;
}

/// Our best guess for a mapping. The user can change it on the import screen.
ColumnMapping guessMapping(RawTable t) {
  final m = ColumnMapping()..hasHeader = t.hasHeader;
  final width = t.width;
  if (t.hasHeader && t.rows.isNotEmpty) {
    for (var c = 0; c < width; c++) {
      final f = _fieldForHeader(t.cell(0, c));
      if (f != null && !m.columns.containsKey(f)) m.columns[f] = c;
    }
    // Header says "Balance": never use it as the amount.
  }
  // Look at the values for anything still missing.
  final start = m.hasHeader ? 1 : 0;
  final sample = [for (var r = start; r < t.rows.length && r < start + 200; r++) r];
  double share(int c, bool Function(String) test) {
    var ok = 0, filled = 0;
    for (final r in sample) {
      final v = t.cell(r, c);
      if (v.isEmpty) continue;
      filled++;
      if (test(v)) ok++;
    }
    return filled == 0 ? 0 : ok / filled;
  }

  bool used(int c) => m.columns.values.contains(c);
  bool isBalanceHeader(int c) =>
      m.hasHeader && RegExp(r'balance|ব্যালেন্স|ব্যালান্স', caseSensitive: false).hasMatch(t.cell(0, c));

  if (!m.columns.containsKey(ImportField.date)) {
    for (var c = 0; c < width; c++) {
      if (!used(c) &&
          share(c, (v) => parseDateLoose(v, DateOrder.dmy) != null || parseDateLoose(v, DateOrder.mdy) != null) > 0.6) {
        m.columns[ImportField.date] = c;
        break;
      }
    }
  }
  final hasSplit = m.columns.containsKey(ImportField.income) || m.columns.containsKey(ImportField.expense);
  if (!m.columns.containsKey(ImportField.amount) && !hasSplit) {
    for (var c = 0; c < width; c++) {
      if (!used(c) &&
          !isBalanceHeader(c) &&
          share(c, (v) => parseAmountLoose(v) != null && parseDateLoose(v, DateOrder.dmy) == null) > 0.7) {
        m.columns[ImportField.amount] = c;
        break;
      }
    }
  }
  if (m.columns.containsKey(ImportField.amount) && hasSplit) {
    // both kinds found: prefer the separate income / expense columns only when both exist
    if (m.columns.containsKey(ImportField.income) && m.columns.containsKey(ImportField.expense)) {
      m.columns.remove(ImportField.amount);
    } else {
      m.columns.remove(ImportField.income);
      m.columns.remove(ImportField.expense);
    }
  }
  // Text columns: fewer distinct values = category, more = note.
  final textCols = <int>[
    for (var c = 0; c < width; c++)
      if (!used(c) &&
          !isBalanceHeader(c) &&
          share(c, (v) => parseAmountLoose(v) == null && parseDateLoose(v, DateOrder.dmy) == null) > 0.6)
        c,
  ];
  int distinct(int c) => {for (final r in sample) t.cell(r, c).toLowerCase()}.length;
  double avgLen(int c) => sample.isEmpty ? 0 : sample.fold<int>(0, (s, r) => s + t.cell(r, c).length) / sample.length;
  int catOrder(int a, int b) {
    final d = distinct(a).compareTo(distinct(b));
    return d != 0 ? d : avgLen(a).compareTo(avgLen(b));
  }

  if (!m.columns.containsKey(ImportField.category) && !m.columns.containsKey(ImportField.type) && textCols.isNotEmpty) {
    textCols.sort(catOrder);
    if (textCols.length >= 2 || !m.columns.containsKey(ImportField.note)) {
      m.columns[ImportField.category] = textCols.removeAt(0);
    }
  }
  if (!m.columns.containsKey(ImportField.note) && textCols.isNotEmpty) {
    textCols.sort((a, b) => catOrder(b, a));
    m.columns[ImportField.note] = textCols.first;
  }
  return m;
}

// ------------------------------------------------------------------ values

String _asciiDigits(String s) {
  const bn = '০১২৩৪৫৬৭৮৯';
  final b = StringBuffer();
  for (final ch in s.split('')) {
    final i = bn.indexOf(ch);
    b.write(i >= 0 ? i.toString() : ch);
  }
  return b.toString();
}

/// Loose money parser: "1,500", "-1,500.00", "Tk 1,500", "1500 Tk", "(250)", "250-",
/// "12,50" (decimal comma), "1,234 Dr". Returns paisa (signed) and an optional
/// income/expense hint from "Cr"/"Dr". Null when it is not an amount.
(int, TxType?)? parseAmountLoose(String input) {
  var s = _asciiDigits(input).trim();
  if (s.isEmpty) return null;
  TxType? hint;
  final drcr = RegExp(r'\b(dr|cr)\.?$', caseSensitive: false).firstMatch(s);
  if (drcr != null) {
    hint = drcr.group(1)!.toLowerCase() == 'dr' ? TxType.debit : TxType.credit;
    s = s.substring(0, drcr.start).trim();
  }
  // "-140.00 (3,050.00)": a running balance in brackets after the amount
  final tail = RegExp(r'^(.*\d.*?)\s*\([^)]*\)$').firstMatch(s);
  if (tail != null) s = tail.group(1)!.trim();
  s = s
      .replaceAll(RegExp(r'(bdt|tk\.?|taka|টাকা|৳|\$|€|£|₹|rs\.?|usd)', caseSensitive: false), '')
      .replaceAll(' ', '')
      .replaceAll(' ', '')
      .replaceAll('−', '-')
      .replaceAll('–', '-');
  var neg = false;
  if (s.startsWith('(') && s.endsWith(')')) {
    neg = true;
    s = s.substring(1, s.length - 1);
  }
  if (s.startsWith('+')) s = s.substring(1);
  if (s.startsWith('-')) {
    neg = !neg;
    s = s.substring(1);
  } else if (s.endsWith('-')) {
    neg = !neg;
    s = s.substring(0, s.length - 1);
  }
  if (s.isEmpty || !RegExp(r'^[0-9.,]+$').hasMatch(s) || !RegExp(r'\d').hasMatch(s)) return null;
  final lastDot = s.lastIndexOf('.'), lastComma = s.lastIndexOf(',');
  String num;
  if (lastDot >= 0 && lastComma >= 0) {
    num = lastDot > lastComma ? s.replaceAll(',', '') : s.replaceAll('.', '').replaceAll(',', '.');
  } else if (lastComma >= 0) {
    // "12,50" = 12.50; "1,500" and "1,00,000" = thousands
    final after = s.length - lastComma - 1;
    num = (after == 2 && s.indexOf(',') == lastComma) ? s.replaceAll(',', '.') : s.replaceAll(',', '');
  } else {
    if ('.'.allMatches(s).length > 1) return null; // looks like a date 01.02.2024
    num = s;
  }
  final v = double.tryParse(num);
  if (v == null || v.isNaN || v.isInfinite || v > 1e12) return null;
  final paisa = (v * 100).round();
  return (neg ? -paisa : paisa, hint);
}

const _months = {
  'jan': 1, 'january': 1, 'feb': 2, 'february': 2, 'mar': 3, 'march': 3, 'apr': 4, 'april': 4, 'may': 5, //
  'jun': 6, 'june': 6, 'jul': 7, 'july': 7, 'aug': 8, 'august': 8, 'sep': 9, 'sept': 9, 'september': 9,
  'oct': 10, 'october': 10, 'nov': 11, 'november': 11, 'dec': 12, 'december': 12,
  'জানুয়ারি': 1, 'জানুয়ারী': 1, 'ফেব্রুয়ারি': 2, 'ফেব্রুয়ারী': 2, 'মার্চ': 3, 'এপ্রিল': 4, 'মে': 5, 'জুন': 6,
  'জুলাই': 7, 'আগস্ট': 8, 'আগষ্ট': 8, 'সেপ্টেম্বর': 9, 'অক্টোবর': 10, 'নভেম্বর': 11, 'ডিসেম্বর': 12,
};

/// Loose date (and optional time) parser.
/// Understands 31/12/2024, 12/31/2024, 2024-12-31, 31.12.24, 31 Dec 2024, Dec 31, 2024,
/// 31-Dec-24, Excel day numbers (45657), and a time after the date.
/// Returns (date, hasTime) or null.
(DateTime, bool)? parseDateLoose(String input, DateOrder order) {
  final r = _parseDate(input, order);
  if (r != null) return r;
  // "12. 04/07/2026": a row number in front of the date (PDF with an unnamed No. column)
  final m = _rowNumber.firstMatch(_asciiDigits(input).trim());
  return m == null ? null : _parseDate(m.group(1)!, order);
}

final _rowNumber = RegExp(r'^#?\d{1,6}[.)]\s+(\d.*)$');

(DateTime, bool)? _parseDate(String input, DateOrder order) {
  var s = _asciiDigits(input).trim();
  if (s.isEmpty) return null;
  // Excel serial number
  final serial = RegExp(r'^(\d{5})(\.\d+)?$').firstMatch(s);
  if (serial != null) {
    final v = double.parse(s);
    if (v < 25000 || v > 80000) return null;
    final ms = ((v - 25569) * 86400000).round(); // 25569 = 1970-01-01
    final d = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
    final hasTime = serial.group(2) != null && v != v.floorToDouble();
    return (DateTime(d.year, d.month, d.day, d.hour, d.minute), hasTime);
  }
  // drop a leading weekday ("Mon, ", "Monday ")
  s = s.replaceFirst(RegExp(r'^(mon|tue|wed|thu|fri|sat|sun)[a-z]*\.?,?\s+', caseSensitive: false), '');
  int? y, mo, d;
  String rest = '';
  RegExpMatch? m;
  if ((m = RegExp(r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})(?:[T\s,]+(.*))?$').firstMatch(s)) != null) {
    y = int.parse(m!.group(1)!);
    mo = int.parse(m.group(2)!);
    d = int.parse(m.group(3)!);
    rest = m.group(4) ?? '';
  } else if ((m = RegExp(r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{2,4})(?:[T\s,]+(.*))?$').firstMatch(s)) != null) {
    final a = int.parse(m!.group(1)!), b = int.parse(m.group(2)!);
    y = int.parse(m.group(3)!);
    rest = m.group(4) ?? '';
    final o = order == DateOrder.auto ? (a > 12 ? DateOrder.dmy : (b > 12 ? DateOrder.mdy : DateOrder.dmy)) : order;
    if (o == DateOrder.mdy) {
      mo = a;
      d = b;
    } else if (o == DateOrder.ymd) {
      return null;
    } else {
      d = a;
      mo = b;
    }
  } else if ((m = RegExp(
        r'^(\d{1,2})(?:st|nd|rd|th)?[\s\-/.,]+([A-Za-zঀ-৿]{3,12})\.?[\s\-/.,]+(\d{2,4})(?:[T\s,]+(.*))?$',
      ).firstMatch(s)) !=
      null) {
    d = int.parse(m!.group(1)!);
    mo = _months[m.group(2)!.toLowerCase()];
    y = int.parse(m.group(3)!);
    rest = m.group(4) ?? '';
  } else if ((m = RegExp(
        r'^([A-Za-zঀ-৿]{3,12})\.?[\s\-/.]+(\d{1,2})(?:st|nd|rd|th)?,?[\s\-/.]+(\d{2,4})(?:[T\s,]+(.*))?$',
      ).firstMatch(s)) !=
      null) {
    mo = _months[m!.group(1)!.toLowerCase()];
    d = int.parse(m.group(2)!);
    y = int.parse(m.group(3)!);
    rest = m.group(4) ?? '';
  } else {
    return null;
  }
  if (mo == null || mo < 1 || mo > 12 || d < 1 || d > 31) return null;
  if (y < 100) y += 2000;
  if (y < 1970 || y > 2100) return null;
  final date = DateTime(y, mo, d);
  if (date.month != mo) return null; // 31/02
  final t = parseTimeLoose(rest);
  if (t == null) return (DateTime(y, mo, d, 12), false);
  return (DateTime(y, mo, d, t.$1, t.$2), true);
}

/// "14:30", "2:30 PM", "02:30:00 pm" -> (hour, minute)
(int, int)? parseTimeLoose(String input) {
  final s = _asciiDigits(input).trim();
  final m = RegExp(r'^(\d{1,2})[:.](\d{2})(?:[:.]\d{2})?\s*([AaPp])?\.?\s*[Mm]?\.?$').firstMatch(s);
  if (m == null) return null;
  var h = int.parse(m.group(1)!);
  final min = int.parse(m.group(2)!);
  final ap = m.group(3)?.toLowerCase();
  if (ap == 'p' && h < 12) h += 12;
  if (ap == 'a' && h == 12) h = 0;
  if (h > 23 || min > 59) return null;
  return (h, min);
}

const _incomeWords = {'credit', 'cr', 'income', 'in', 'deposit', 'received', 'receive', 'আয়', 'জমা', '+', 'credited'};
const _expenseWords = {
  'debit',
  'dr',
  'expense',
  'out',
  'withdrawal',
  'withdraw',
  'paid',
  'payment',
  'খরচ',
  'ব্যয়',
  '-',
  'debited',
  'spent',
};

TxType? typeWord(String v) {
  final w = v.trim().toLowerCase();
  if (_incomeWords.contains(w)) return TxType.credit;
  if (_expenseWords.contains(w)) return TxType.debit;
  return null;
}

/// Decides the day/month order for a whole column (31/12 vs 12/31).
DateOrder detectDateOrder(RawTable t, int col, bool hasHeader) {
  var dmy = false, mdy = false;
  for (var r = hasHeader ? 1 : 0; r < t.rows.length; r++) {
    var v = _asciiDigits(t.cell(r, col));
    v = _rowNumber.firstMatch(v)?.group(1) ?? v;
    final m = RegExp(r'^(\d{1,2})[-/.](\d{1,2})[-/.]\d{2,4}').firstMatch(v);
    if (m == null) continue;
    if (int.parse(m.group(1)!) > 12) dmy = true;
    if (int.parse(m.group(2)!) > 12) mdy = true;
  }
  if (mdy && !dmy) return DateOrder.mdy;
  return DateOrder.dmy;
}

// ------------------------------------------------------------------ rows

class MappedRows {
  MappedRows(this.bundle, this.ignored);
  final ImportBundle bundle;

  /// Rows without a date and an amount (titles, totals, page numbers).
  final int ignored;
}

MappedRows applyMapping(RawTable t, ColumnMapping m) {
  final iDate = m.col(ImportField.date);
  final iTime = m.col(ImportField.time);
  final iAmount = m.col(ImportField.amount);
  final iIn = m.col(ImportField.income);
  final iOut = m.col(ImportField.expense);
  final iType = m.col(ImportField.type);
  final iCat = m.col(ImportField.category);
  final iTitle = m.col(ImportField.title);
  final iNote = m.col(ImportField.note);
  final order = iDate < 0
      ? DateOrder.dmy
      : (m.dateOrder == DateOrder.auto ? detectDateOrder(t, iDate, m.hasHeader) : m.dateOrder);

  // When there is no category column, a "Type" column that holds names like
  // "Bajar" (not income/expense words) is the category (old Bookkeeper app).
  var typeIsCategory = false;
  if (iType >= 0 && iCat < 0) {
    var words = 0, other = 0;
    for (var r = m.hasHeader ? 1 : 0; r < t.rows.length; r++) {
      final v = t.cell(r, iType);
      if (v.isEmpty) continue;
      if (typeWord(v) != null) {
        words++;
      } else {
        other++;
      }
    }
    typeIsCategory = other > words;
  }

  final drafts = <_Draft>[];
  final errors = <String>[];
  final pending = <_Draft>[]; // wrapped lines of text (PDF) waiting for their transaction
  var ignored = 0;
  final textCols = {iCat, iTitle, iNote, if (typeIsCategory) iType}..remove(-1);
  final catCol = iCat >= 0 ? iCat : (typeIsCategory ? iType : -1);

  for (var r = m.hasHeader ? 1 : 0; r < t.rows.length; r++) {
    final line = t.rows[r];
    if (line.every((c) => c.trim().isEmpty)) continue;
    final dateText = iDate >= 0 ? t.cell(r, iDate) : '';
    final amountTexts = [
      for (final c in [iAmount, iIn, iOut])
        if (c >= 0) t.cell(r, c),
    ];
    final hasAmount = amountTexts.any((a) => parseAmountLoose(a) != null);
    final date = iDate >= 0 ? parseDateLoose(dateText, order) : null;

    if (date == null && !hasAmount) {
      // A line with text only in the category / note columns is the wrapped
      // second line of a transaction in a PDF. Anything else is a title or total.
      final onlyText = [
        for (var c = 0; c < line.length; c++)
          if (!textCols.contains(c)) line[c].trim(),
      ].every((v) => v.isEmpty);
      if (onlyText && t.positions != null && textCols.any((c) => t.cell(r, c).isNotEmpty)) {
        pending.add(
          _Draft(r)
            ..cat = catCol >= 0 ? t.cell(r, catCol) : ''
            ..title = iTitle >= 0 ? t.cell(r, iTitle) : ''
            ..note = iNote >= 0 ? t.cell(r, iNote) : '',
        );
      } else {
        ignored++;
      }
      continue;
    }
    try {
      if (date == null) throw FormatException(tr('তারিখ', 'date'));
      var dt = date.$1;
      if (iTime >= 0) {
        final tm = parseTimeLoose(t.cell(r, iTime));
        if (tm != null) dt = DateTime(dt.year, dt.month, dt.day, tm.$1, tm.$2);
      }
      int amount;
      TxType type;
      if (iIn >= 0 || iOut >= 0) {
        final a = iIn >= 0 ? parseAmountLoose(t.cell(r, iIn))?.$1 ?? 0 : 0;
        final b = iOut >= 0 ? parseAmountLoose(t.cell(r, iOut))?.$1 ?? 0 : 0;
        final net = a.abs() - b.abs();
        if (a == 0 && b == 0) throw FormatException(tr('টাকা', 'amount'));
        type = net >= 0 && a != 0 ? TxType.credit : TxType.debit;
        amount = a != 0 && b != 0 ? net.abs() : (a != 0 ? a.abs() : b.abs());
      } else {
        final p = parseAmountLoose(iAmount >= 0 ? t.cell(r, iAmount) : '');
        if (p == null) throw FormatException(tr('টাকা', 'amount'));
        amount = p.$1.abs();
        final word = iType >= 0 && !typeIsCategory ? typeWord(t.cell(r, iType)) : null;
        type =
            word ??
            p.$2 ??
            switch (m.signMode) {
              SignMode.allExpense => TxType.debit,
              SignMode.allIncome => TxType.credit,
              SignMode.signed => p.$1 < 0 ? TxType.debit : TxType.credit,
            };
      }
      if (amount == 0) throw FormatException(tr('টাকা ০', 'zero amount'));
      drafts.add(
        _Draft(r)
          ..type = type
          ..amount = amount
          ..dateTime = dt
          ..cat = catCol >= 0 ? t.cell(r, catCol) : ''
          ..title = iTitle >= 0 ? t.cell(r, iTitle) : ''
          ..note = iNote >= 0 ? t.cell(r, iNote) : '',
      );
    } catch (_) {
      errors.add('${tr('লাইন', 'Line')} ${nd(r + 1)}: ${line.where((c) => c.trim().isNotEmpty).join(' | ')}');
    }
  }

  if (pending.isNotEmpty && drafts.isNotEmpty) ignored += _attachWrapped(t.positions!, drafts, pending);

  final rows = <ImportRow>[
    for (final d in drafts)
      ImportRow(
        type: d.type,
        amount: d.amount,
        dateTime: d.dateTime,
        category: () {
          final c = d.cat.isEmpty ? m.defaultCategory : d.cat;
          return m.categoryMap[c.toLowerCase()] ?? c;
        }(),
        // The app has one text field per entry: a title column goes in front of the note.
        note: [d.title, d.note].where((x) => x.isNotEmpty).join(' - '),
      ),
  ];
  return MappedRows(ImportBundle(rows: rows, errors: errors), ignored);
}

class _Draft {
  _Draft(this.row);
  final int row;
  TxType type = TxType.debit;
  int amount = 0;
  DateTime dateTime = DateTime(2000);
  String cat = '';
  String title = '';
  String note = '';
}

/// Joins wrapped lines (PDF) to their transaction. Lines are grouped into blocks
/// wherever the gap to the next line is wider than a normal line break; inside a
/// block, a wrapped line belongs to the transaction line above it (or below, if
/// the block starts with wrapped lines, as in vertically centred table cells).
/// Returns how many lines could not be placed.
int _attachWrapped(List<(int, double, double)> pos, List<_Draft> drafts, List<_Draft> pending) {
  final all = [...drafts.map((d) => (d, true)), ...pending.map((d) => (d, false))]
    ..sort((a, b) => a.$1.row.compareTo(b.$1.row));
  // split into blocks
  final blocks = <List<(_Draft, bool)>>[];
  for (final item in all) {
    if (blocks.isNotEmpty) {
      final prev = blocks.last.last.$1;
      final (p1, y1, s1) = pos[prev.row];
      final (p2, y2, s2) = pos[item.$1.row];
      final size = s1 > s2 ? s1 : s2;
      if (p1 == p2 && (y1 - y2).abs() <= size * 1.6) {
        blocks.last.add(item);
        continue;
      }
    }
    blocks.add([item]);
  }
  var lost = 0;
  for (final b in blocks) {
    final targets = [
      for (var i = 0; i < b.length; i++)
        if (b[i].$2) i,
    ];
    if (targets.isEmpty) {
      lost += b.length;
      continue;
    }
    for (var i = 0; i < b.length; i++) {
      if (b[i].$2) continue;
      final above = targets.lastWhere((k) => k < i, orElse: () => -1);
      final k = above >= 0 ? above : targets.first;
      final d = b[k].$1, w = b[i].$1;
      if (k < i) {
        d.cat = [d.cat, w.cat].where((x) => x.isNotEmpty).join(' ');
        d.title = [d.title, w.title].where((x) => x.isNotEmpty).join(' ');
        d.note = [d.note, w.note].where((x) => x.isNotEmpty).join(' ');
      } else {
        d.cat = [w.cat, d.cat].where((x) => x.isNotEmpty).join(' ');
        d.title = [w.title, d.title].where((x) => x.isNotEmpty).join(' ');
        d.note = [w.note, d.note].where((x) => x.isNotEmpty).join(' ');
      }
    }
  }
  return lost;
}
