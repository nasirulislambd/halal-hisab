import 'dart:convert';

import '../l10n/lang.dart';
import '../platform/files.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../utils/bn_date.dart';
import '../utils/money.dart';

/// Export to a file / import from a file.
///
/// Two kinds of file:
/// * JSON: the full backup (category colours, times, loans, everything). Use this when changing phones.
/// * CSV: opens in Excel/Google Sheets. Columns: date,time,type,category,note,amount
///   (expense negative, income positive, like the old Bookkeeper PDF). Data from the
///   old app can be turned into a CSV in this format and imported.

class ImportRow {
  ImportRow({
    required this.type,
    required this.amount,
    required this.dateTime,
    required String category,
    required this.note,
    this.createdAt,
  }) : category = normalizeCategoryPath(category);
  final TxType type;
  final int amount; // paisa, always positive
  final DateTime dateTime;
  final String category;
  final String note;
  final DateTime? createdAt;
}

class ImportBundle {
  ImportBundle({required this.rows, this.categoryColors = const {}, this.errors = const [], this.loans});
  final List<ImportRow> rows;

  /// Loans of a JSON backup. null = the file cannot have any (a CSV, or a backup from before
  /// loans), so "Replace all" leaves the loans on this device alone.
  final List<Loan>? loans;

  bool get isEmpty => rows.isEmpty && (loans ?? const []).isEmpty;

  /// A JSON backup carries category colours (lowercase name -> colour)
  final Map<String, int> categoryColors;

  /// Lines that could not be read
  final List<String> errors;

  int get totalCredit => rows.where((r) => r.type == TxType.credit).fold(0, (s, r) => s + r.amount);
  int get totalDebit => rows.where((r) => r.type == TxType.debit).fold(0, (s, r) => s + r.amount);
  int get loanBalance => (loans ?? const <Loan>[]).fold(0, (s, l) => s + l.balanceIn((_) => true));
  Set<String> get categoryNames => rows.map((r) => r.category).toSet();
  DateTime? get firstDate => rows.isEmpty ? null : rows.map((r) => r.dateTime).reduce((a, b) => a.isBefore(b) ? a : b);
  DateTime? get lastDate => rows.isEmpty ? null : rows.map((r) => r.dateTime).reduce((a, b) => a.isAfter(b) ? a : b);
}

class ImportResult {
  ImportResult({
    required this.added,
    required this.skipped,
    required this.newCategories,
    required this.source,
    this.addedLoans = 0,
    this.skippedLoans = 0,
  });
  final int added;
  final int skipped;
  final int newCategories;
  final int addedLoans;
  final int skippedLoans;
  final String source;
}

enum ImportMode { merge, replace }

class BackupService {
  BackupService(this.state);
  final AppState state;

  static String _stamp(DateTime d) => '${d.year}${two(d.month)}${two(d.day)}_${two(d.hour)}${two(d.minute)}';

  // ------------------------------------------------------------ export
  String exportJson() {
    final data = {
      'app': 'halal_hisab',
      'format': 1,
      'exportedAt': DateTime.now().toIso8601String(),
      'categories': [
        // A sub-category is written as "Main › Sub" (same as in the transactions below)
        for (final c in state.categories) {'name': state.categoryLabel(c), 'color': c.color, 'archived': c.archived},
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
      'loans': [
        for (final l in state.loans.reversed)
          {
            'uid': l.uid,
            'side': l.side.name,
            'name': l.name,
            'amount': l.amount,
            'date': l.date.toIso8601String(),
            'note': l.note,
            'paidAt': l.paidAt?.toIso8601String(),
            if (l.from.isNotEmpty) 'from': l.from,
            'source': l.source,
            'createdAt': l.createdAt.toIso8601String(),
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

  Future<void> markExported() => state.db.setMeta('last_export', DateTime.now().toIso8601String());

  Future<DateTime?> lastExport() async {
    final v = await state.db.getMeta('last_export');
    return v == null ? null : DateTime.tryParse(v);
  }

  // ------------------------------------------------------------ reading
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
    final loans = data['loans'] is List ? <Loan>[] : null;
    for (final l in (data['loans'] as List? ?? [])) {
      final uid = l['uid'];
      final date = DateTime.parse(l['date'] as String);
      loans!.add(
        Loan(
          uid: uid is String && RegExp(r'^[0-9a-f]{32}$').hasMatch(uid) ? uid : null,
          from: [
            for (final u in l['from'] is List ? l['from'] as List : const [])
              if (u is String && RegExp(r'^[0-9a-f]{32}$').hasMatch(u)) u,
          ],
          side: l['side'] == 'given' ? LoanSide.given : LoanSide.taken,
          name: (l['name'] as String?) ?? '',
          amount: (l['amount'] as num).toInt().abs(),
          date: date,
          note: (l['note'] as String?) ?? '',
          paidAt: DateTime.tryParse((l['paidAt'] as String?) ?? ''),
          createdAt: DateTime.tryParse((l['createdAt'] as String?) ?? '') ?? date,
        ),
      );
    }
    return ImportBundle(rows: rows, categoryColors: colors, loans: loans);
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
    // Without a category column, the "type" column is the category (like the old app)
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
    // No time given: midday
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

  // ------------------------------------------------------------ applying an import
  static String _key(TxType type, int amount, DateTime dt, String cat, String note) =>
      '${dt.millisecondsSinceEpoch ~/ 60000}|${type.index}|$amount|${cat.trim().toLowerCase()}|${note.trim().toLowerCase()}';

  /// How many rows a merge will skip as duplicates (for the preview).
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

  /// Loans of the file that are not on this device yet. The uid tells: a loan that was edited
  /// or paid since the backup is still the same loan, and the one on this device is kept.
  List<Loan> _newLoans(ImportBundle b) {
    final have = {for (final l in state.loans) l.uid};
    return [
      for (final l in b.loans ?? const <Loan>[])
        if (l.uid == null || have.add(l.uid)) l,
    ];
  }

  int countDuplicateLoans(ImportBundle b) => (b.loans?.length ?? 0) - _newLoans(b).length;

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
      // Before deleting everything, keep a safety backup inside the app's own storage
      await keepSafetyCopy('auto_backup_before_restore.json', exportJson());
      await db.deleteAll(loans: b.loans != null);
      await state.reload();
    }

    final existing = mode == ImportMode.merge ? _existingKeys() : <String, int>{};
    var newCats = 0;
    final catIds = <String, int>{};
    Future<int> catId(String name) async {
      final k = name.trim().toLowerCase();
      if (catIds.containsKey(k)) return catIds[k]!;
      // "Main › Sub": make the main category first, with its own colour
      final (main, sub) = AppState.splitPath(name);
      if (sub != null) await catId(main);
      var c = state.findCategoryByName(name);
      if (c == null) {
        c = await state.addCategory(name, color: b.categoryColors[k]);
        newCats++;
      }
      return catIds[k] = c.id!;
    }

    // Restore categories from a JSON backup even when no transaction uses them
    for (final k in b.categoryColors.keys) {
      if (state.findCategoryByName(k) == null && mode == ImportMode.replace) {
        // Find the original upper/lower case name in the rows, otherwise keep it as is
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
    final loans = _newLoans(b);
    if (loans.isNotEmpty) await db.insertLoans([for (final l in loans) l.copyWith(source: source)]);
    await state.reload();
    return ImportResult(
      added: toInsert.length,
      skipped: skipped,
      newCategories: newCats,
      addedLoans: loans.length,
      skippedLoans: (b.loans?.length ?? 0) - loans.length,
      source: source,
    );
  }

  /// "Undo this import"
  Future<int> undoImport(String source) async {
    final n = await state.db.deleteBySource(source) + await state.db.deleteLoansBySource(source);
    await state.reload();
    return n;
  }

  // ------------------------------------------------------------ CSV helpers
  static String _csvCell(String v) {
    // A note like "=HYPERLINK(...)" would run as a formula when the CSV is opened in
    // Excel / Sheets ("CSV injection"). A leading apostrophe keeps it plain text.
    if (v.isNotEmpty && '=+-@\t\r'.contains(v[0])) v = "'$v";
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
