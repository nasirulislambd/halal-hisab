import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../l10n/lang.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../utils/bn_date.dart';
import '../utils/money.dart';

/// ফাইলে এক্সপোর্ট / ফাইল থেকে ইম্পোর্ট।
///
/// দুই রকম ফাইল:
/// * JSON — সম্পূর্ণ ব্যাকআপ (ক্যাটাগরির রঙ, সময়, সব)। ফোন বদলালে এটাই ব্যবহার করুন।
/// * CSV — Excel/Google Sheets-এ খোলা যায়। কলাম: date,time,type,category,note,amount
///   (খরচ মাইনাস, আয় প্লাস — পুরনো Bookkeeper PDF-এর মতো)। পুরনো অ্যাপের
///   ডাটা এই ফরম্যাটে CSV বানিয়ে ইম্পোর্ট করা যাবে।

class ImportRow {
  ImportRow({
    required this.type,
    required this.amount,
    required this.dateTime,
    required this.category,
    required this.note,
    this.createdAt,
  });
  final TxType type;
  final int amount; // পয়সা, ধনাত্মক
  final DateTime dateTime;
  final String category;
  final String note;
  final DateTime? createdAt;
}

class ImportBundle {
  ImportBundle({required this.rows, this.categoryColors = const {}, this.errors = const []});
  final List<ImportRow> rows;

  /// JSON ব্যাকআপে ক্যাটাগরির রঙ থাকে (নাম lowercase -> রঙ)
  final Map<String, int> categoryColors;

  /// যে লাইনগুলো পড়া যায়নি
  final List<String> errors;

  int get totalCredit => rows.where((r) => r.type == TxType.credit).fold(0, (s, r) => s + r.amount);
  int get totalDebit => rows.where((r) => r.type == TxType.debit).fold(0, (s, r) => s + r.amount);
  Set<String> get categoryNames => rows.map((r) => r.category).toSet();
  DateTime? get firstDate => rows.isEmpty ? null : rows.map((r) => r.dateTime).reduce((a, b) => a.isBefore(b) ? a : b);
  DateTime? get lastDate => rows.isEmpty ? null : rows.map((r) => r.dateTime).reduce((a, b) => a.isAfter(b) ? a : b);
}

class ImportResult {
  ImportResult({required this.added, required this.skipped, required this.newCategories, required this.source});
  final int added;
  final int skipped;
  final int newCategories;
  final String source;
}

enum ImportMode { merge, replace }

class BackupService {
  BackupService(this.state);
  final AppState state;

  static String _stamp(DateTime d) => '${d.year}${two(d.month)}${two(d.day)}_${two(d.hour)}${two(d.minute)}';

  // ------------------------------------------------------------ এক্সপোর্ট
  String exportJson() {
    final data = {
      'app': 'halal_hisab',
      'format': 1,
      'exportedAt': DateTime.now().toIso8601String(),
      'categories': [
        for (final c in state.categories) {'name': c.name, 'color': c.color, 'archived': c.archived},
      ],
      'transactions': [
        for (final t in state.allTransactions.reversed)
          {
            'type': t.type.name,
            'amount': t.amount,
            'dateTime': t.dateTime.toIso8601String(),
            'category': state.categoryName(t.categoryId),
            'note': t.note,
            'source': t.source,
            'createdAt': t.createdAt.toIso8601String(),
          },
      ],
    };
    return const JsonEncoder.withIndent(' ').convert(data);
  }

  String exportCsv() {
    final b = StringBuffer('date,time,type,category,note,amount\n');
    for (final t in state.allTransactions.reversed) {
      b.writeln(
        [
          '${two(t.dateTime.day)}/${two(t.dateTime.month)}/${t.dateTime.year}', // সবসময় ইংরেজি সংখ্যা
          '${two(t.dateTime.hour)}:${two(t.dateTime.minute)}',
          t.type.name,
          _csvCell(state.categoryName(t.categoryId)),
          _csvCell(t.note),
          plainMoney(t.signedAmount),
        ].join(','),
      );
    }
    return b.toString();
  }

  String jsonFileName() => 'halal_hisab_backup_${_stamp(DateTime.now())}.json';
  String csvFileName() => 'halal_hisab_${_stamp(DateTime.now())}.csv';

  /// শেয়ার করার জন্য অস্থায়ী ফাইল লেখে।
  Future<File> writeTemp(String name, String content) async {
    final dir = await getTemporaryDirectory();
    final f = File(p.join(dir.path, name));
    await f.writeAsString(content, flush: true);
    return f;
  }

  Future<void> markExported() => state.db.setMeta('last_export', DateTime.now().toIso8601String());

  Future<DateTime?> lastExport() async {
    final v = await state.db.getMeta('last_export');
    return v == null ? null : DateTime.tryParse(v);
  }

  // ------------------------------------------------------------ পড়া
  ImportBundle parse(String fileName, String content) {
    final c = content.startsWith('﻿') ? content.substring(1) : content;
    final trimmed = c.trimLeft();
    if (fileName.toLowerCase().endsWith('.json') || trimmed.startsWith('{')) {
      return _parseJson(trimmed);
    }
    return _parseCsv(c);
  }

  ImportBundle _parseJson(String content) {
    final data = jsonDecode(content);
    if (data is! Map || data['app'] != 'halal_hisab') {
      throw FormatException(tr('এটা হালাল হিসাবের ব্যাকআপ ফাইল নয়', 'This is not a Halal Hisab backup file'));
    }
    final colors = <String, int>{};
    for (final c in (data['categories'] as List? ?? [])) {
      colors[(c['name'] as String).trim().toLowerCase()] = (c['color'] as int?) ?? AppColors.brandGreen.toARGB32();
    }
    final rows = <ImportRow>[];
    for (final t in (data['transactions'] as List? ?? [])) {
      rows.add(
        ImportRow(
          type: t['type'] == 'credit' ? TxType.credit : TxType.debit,
          amount: (t['amount'] as num).toInt(),
          dateTime: DateTime.parse(t['dateTime'] as String),
          category: (t['category'] as String?)?.trim().isNotEmpty == true
              ? (t['category'] as String).trim()
              : tr('অন্যান্য', 'Others'),
          note: (t['note'] as String?) ?? '',
          createdAt: DateTime.tryParse((t['createdAt'] as String?) ?? ''),
        ),
      );
    }
    return ImportBundle(rows: rows, categoryColors: colors);
  }

  ImportBundle _parseCsv(String content) {
    final lines = _splitCsv(content);
    if (lines.isEmpty) throw FormatException(tr('ফাইল খালি', 'The file is empty'));
    final header = lines.first.map((h) => h.trim().toLowerCase()).toList();
    int col(List<String> names) => header.indexWhere((h) => names.contains(h));
    final iDate = col(['date', 'তারিখ']);
    final iTime = col(['time', 'সময়']);
    final iType = col(['type', 'ধরন']);
    final iCat = col(['category', 'ক্যাটাগরি']);
    final iNote = col(['note', 'নোট']);
    final iAmount = col(['amount', 'টাকা', 'amount (৳)']);
    if (iDate < 0 || iAmount < 0) {
      throw FormatException(
        tr('CSV-তে অন্তত date ও amount কলাম লাগবে', 'The CSV needs at least date and amount columns'),
      );
    }
    // category কলাম না থাকলে "type" কলামকেই ক্যাটাগরি ধরা হয় (পুরনো অ্যাপের মতো)
    final catCol = iCat >= 0 ? iCat : iType;
    final typeCol = iCat >= 0 ? iType : -1;

    final rows = <ImportRow>[];
    final errors = <String>[];
    for (var n = 1; n < lines.length; n++) {
      final r = lines[n];
      if (r.every((x) => x.trim().isEmpty)) continue;
      String at(int i) => i >= 0 && i < r.length ? r[i].trim() : '';
      try {
        final date = _parseDate(at(iDate), at(iTime));
        final raw = at(iAmount);
        final signed = parseMoney(raw.replaceAll('−', '-'));
        if (signed == null || signed == 0) throw const FormatException('টাকা');
        TxType type;
        final t = at(typeCol).toLowerCase();
        if (typeCol >= 0 && ['credit', 'আয়', 'income', 'cr'].contains(t)) {
          type = TxType.credit;
        } else if (typeCol >= 0 && ['debit', 'খরচ', 'expense', 'dr'].contains(t)) {
          type = TxType.debit;
        } else {
          type = signed < 0 ? TxType.debit : TxType.credit;
        }
        final cat = at(catCol);
        rows.add(
          ImportRow(
            type: type,
            amount: signed.abs(),
            dateTime: date,
            category: cat.isEmpty ? tr('অন্যান্য', 'Others') : cat,
            note: at(iNote),
          ),
        );
      } catch (_) {
        errors.add('${tr('লাইন', 'Line')} ${nd(n + 1)}: ${r.join(',')}');
      }
    }
    return ImportBundle(rows: rows, errors: errors);
  }

  static DateTime _parseDate(String d, String t) {
    DateTime day;
    final iso = DateTime.tryParse(d);
    if (iso != null && d.contains('-')) {
      if (d.contains('T') || d.contains(' ')) return iso;
      day = iso;
    } else {
      final m = RegExp(r'^(\d{1,2})[/.\-](\d{1,2})[/.\-](\d{2,4})$').firstMatch(d);
      if (m == null) throw const FormatException('তারিখ');
      var y = int.parse(m.group(3)!);
      if (y < 100) y += 2000;
      day = DateTime(y, int.parse(m.group(2)!), int.parse(m.group(1)!));
    }
    // সময় না থাকলে দুপুর ১২টা
    var h = 12, min = 0;
    final tm = RegExp(r'^(\d{1,2}):(\d{2})(?::\d{2})?\s*([AaPp][Mm])?$').firstMatch(t);
    if (tm != null) {
      h = int.parse(tm.group(1)!);
      min = int.parse(tm.group(2)!);
      final ap = tm.group(3)?.toLowerCase();
      if (ap == 'pm' && h < 12) h += 12;
      if (ap == 'am' && h == 12) h = 0;
    }
    return DateTime(day.year, day.month, day.day, h, min);
  }

  // ------------------------------------------------------------ ইম্পোর্ট প্রয়োগ
  static String _key(TxType type, int amount, DateTime dt, String cat, String note) =>
      '${dt.millisecondsSinceEpoch ~/ 60000}|${type.index}|$amount|${cat.trim().toLowerCase()}|${note.trim().toLowerCase()}';

  /// মার্জ মোডে কয়টা ডুপ্লিকেট বাদ যাবে (প্রিভিউর জন্য)।
  int countDuplicates(ImportBundle b) {
    final existing = _existingKeys();
    var dup = 0;
    for (final r in b.rows) {
      final k = _key(r.type, r.amount, r.dateTime, r.category, r.note);
      final n = existing[k] ?? 0;
      if (n > 0) {
        dup++;
        existing[k] = n - 1;
      }
    }
    return dup;
  }

  int countNewCategories(ImportBundle b) => b.categoryNames.where((n) => state.findCategoryByName(n) == null).length;

  Map<String, int> _existingKeys() {
    final m = <String, int>{};
    for (final t in state.allTransactions) {
      final k = _key(t.type, t.amount, t.dateTime, state.categoryName(t.categoryId), t.note);
      m[k] = (m[k] ?? 0) + 1;
    }
    return m;
  }

  Future<ImportResult> apply(ImportBundle b, ImportMode mode) async {
    final source = 'import:${DateTime.now().millisecondsSinceEpoch}';
    final db = state.db;

    if (mode == ImportMode.replace) {
      // সব মুছার আগে নিরাপত্তার জন্য ফোনের ভেতরে একটা ব্যাকআপ রেখে দেই
      final dir = await getApplicationDocumentsDirectory();
      await File(p.join(dir.path, 'auto_backup_before_restore.json')).writeAsString(exportJson());
      await db.deleteAll();
      await state.reload();
    }

    final existing = mode == ImportMode.merge ? _existingKeys() : <String, int>{};
    var newCats = 0;
    final catIds = <String, int>{};
    Future<int> catId(String name) async {
      final k = name.trim().toLowerCase();
      if (catIds.containsKey(k)) return catIds[k]!;
      var c = state.findCategoryByName(name);
      if (c == null) {
        c = await state.addCategory(name, color: b.categoryColors[k]);
        newCats++;
      }
      return catIds[k] = c.id!;
    }

    // JSON ব্যাকআপে লেনদেন ছাড়া ক্যাটাগরিও ফেরত আনা
    for (final k in b.categoryColors.keys) {
      if (state.findCategoryByName(k) == null && mode == ImportMode.replace) {
        // আসল বড়/ছোট হাতের নাম rows থেকে খুঁজি, না পেলে যেমন আছে
        final original = b.rows.map((r) => r.category).firstWhere((n) => n.toLowerCase() == k, orElse: () => k);
        await catId(original);
      }
    }

    final toInsert = <Txn>[];
    var skipped = 0;
    final now = DateTime.now();
    for (final r in b.rows) {
      final k = _key(r.type, r.amount, r.dateTime, r.category, r.note);
      final n = existing[k] ?? 0;
      if (n > 0) {
        existing[k] = n - 1;
        skipped++;
        continue;
      }
      toInsert.add(
        Txn(
          type: r.type,
          amount: r.amount,
          dateTime: r.dateTime,
          categoryId: await catId(r.category),
          note: r.note,
          source: source,
          createdAt: r.createdAt ?? now,
        ),
      );
    }
    await db.insertTxns(toInsert);
    await state.reload();
    return ImportResult(added: toInsert.length, skipped: skipped, newCategories: newCats, source: source);
  }

  /// "এই ইম্পোর্ট ফেরত নিন"
  Future<int> undoImport(String source) async {
    final n = await state.db.deleteBySource(source);
    await state.reload();
    return n;
  }

  // ------------------------------------------------------------ CSV সাহায্যকারী
  static String _csvCell(String v) {
    if (v.contains(',') || v.contains('"') || v.contains('\n')) {
      return '"${v.replaceAll('"', '""')}"';
    }
    return v;
  }

  static List<List<String>> _splitCsv(String s) {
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
      } else if (ch == '"') {
        inQ = true;
      } else if (ch == ',') {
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
}
