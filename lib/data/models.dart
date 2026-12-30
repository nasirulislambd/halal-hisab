/// The app's core data: transactions (Txn), categories (TxCategory) and loans (Loan).
/// Each row of the old Bookkeeper PDF (date, Type, Note, Amount)
/// maps straight onto one Txn: Type = category, negative = expense.
library;

import 'dart:convert';

import '../l10n/lang.dart';

enum TxType {
  debit, // expense
  credit; // income

  String get label => this == TxType.debit ? tr('খরচ', 'Expense') : tr('আয়', 'Income');
  int get dbValue => this == TxType.debit ? 0 : 1;
  static TxType fromDb(int v) => v == 1 ? TxType.credit : TxType.debit;
}

class TxCategory {
  const TxCategory({this.id, required this.name, required this.color, this.archived = false, this.parentId, this.uid});

  final int? id;

  /// The same category on every device (phone and computer), for Google Drive sync.
  /// Given by the database when the category is first saved.
  final String? uid;

  /// Own name only. A sub-category is shown as "Parent › Name" (see [categoryPathSeparator]).
  final String name;

  /// ARGB colour (for the icon)
  final int color;
  final bool archived;

  /// null = main category. Otherwise the main category this sub-category belongs to.
  /// Only one level: a sub-category never has sub-categories of its own.
  final int? parentId;

  bool get isSub => parentId != null;

  TxCategory copyWith({
    String? name,
    int? color,
    bool? archived,
    int? parentId,
    bool makeMain = false,
    int? id,
    String? uid,
  }) => TxCategory(
    id: id ?? this.id,
    uid: uid ?? this.uid,
    name: name ?? this.name,
    color: color ?? this.color,
    archived: archived ?? this.archived,
    parentId: makeMain ? null : (parentId ?? this.parentId),
  );

  Map<String, Object?> toDb() => {
    if (id != null) 'id': id,
    'name': name,
    'color': color,
    'archived': archived ? 1 : 0,
    'parent_id': parentId,
    if (uid != null) 'uid': uid,
  };

  static TxCategory fromDb(Map<String, Object?> m) => TxCategory(
    id: m['id'] as int,
    uid: m['uid'] as String?,
    name: m['name'] as String,
    color: (m['color'] as int?) ?? 0xFF107552,
    archived: (m['archived'] as int? ?? 0) == 1,
    parentId: m['parent_id'] as int?,
  );
}

/// Between a main category and its sub-category in names, exports and imports: "Transport › Rickshaw".
const categoryPathSeparator = ' › ';

/// In imported files a sub-category may also be written "Transport > Rickshaw" (easier to
/// type, and what the AI prompt asks for). Both become "Transport › Rickshaw".
String normalizeCategoryPath(String name) {
  final s = name.replaceAll(RegExp(r'\s+>\s+'), categoryPathSeparator);
  return s.contains('›') ? s.replaceAll(RegExp(r'\s*›\s*'), categoryPathSeparator).trim() : s.trim();
}

class Txn {
  const Txn({
    this.id,
    required this.type,
    required this.amount,
    required this.dateTime,
    required this.categoryId,
    this.note = '',
    this.source = 'manual',
    required this.createdAt,
    this.uid,
  });

  final int? id;

  /// The same entry on every device (phone and computer), for Google Drive sync.
  /// Given by the database when the entry is first saved; kept by "Undo" after a delete.
  final String? uid;
  final TxType type;

  /// Always positive, in paisa. [type] says whether it is expense or income.
  final int amount;
  final DateTime dateTime;
  final int categoryId;
  final String note;

  /// 'manual' = typed in, 'import:<time>' = came from that import
  final String source;
  final DateTime createdAt;

  /// + for income, − for expense
  int get signedAmount => type == TxType.credit ? amount : -amount;

  Txn copyWith({
    int? id,
    TxType? type,
    int? amount,
    DateTime? dateTime,
    int? categoryId,
    String? note,
    String? source,
    String? uid,
  }) => Txn(
    id: id ?? this.id,
    uid: uid ?? this.uid,
    type: type ?? this.type,
    amount: amount ?? this.amount,
    dateTime: dateTime ?? this.dateTime,
    categoryId: categoryId ?? this.categoryId,
    note: note ?? this.note,
    source: source ?? this.source,
    createdAt: createdAt,
  );

  Map<String, Object?> toDb() => {
    if (id != null) 'id': id,
    'type': type.dbValue,
    'amount': amount,
    'date_time': dateTime.millisecondsSinceEpoch,
    'category_id': categoryId,
    'note': note,
    'source': source,
    'created_at': createdAt.millisecondsSinceEpoch,
    if (uid != null) 'uid': uid,
  };

  static Txn fromDb(Map<String, Object?> m) => Txn(
    id: m['id'] as int,
    uid: m['uid'] as String?,
    type: TxType.fromDb(m['type'] as int),
    amount: m['amount'] as int,
    dateTime: DateTime.fromMillisecondsSinceEpoch(m['date_time'] as int),
    categoryId: m['category_id'] as int,
    note: (m['note'] as String?) ?? '',
    source: (m['source'] as String?) ?? 'manual',
    createdAt: DateTime.fromMillisecondsSinceEpoch(m['created_at'] as int),
  );
}

/// Which way the money of a loan went: "Taken" = I borrowed it, "Given" = I lent it.
enum LoanSide {
  taken,
  given;

  String get label => this == LoanSide.taken ? tr('নিয়েছি', 'Taken') : tr('দিয়েছি', 'Given');
  int get dbValue => this == LoanSide.taken ? 0 : 1;
  static LoanSide fromDb(int v) => v == 1 ? LoanSide.given : LoanSide.taken;
}

/// Money borrowed or lent. It is not income or expense, but it changes the balance twice:
/// on [date], and back again on [paidAt]. A loan that is paid back stays in the list.
class Loan {
  const Loan({
    this.id,
    required this.side,
    required this.name,
    required this.amount,
    required this.date,
    this.note = '',
    this.paidAt,
    this.source = 'manual',
    required this.createdAt,
    this.uid,
    this.from = const [],
  });

  final int? id;

  /// The same loan on every device, for Google Drive sync and backups.
  final String? uid;

  /// The uids of the transactions it was made from ("Move to Loans"). Sync uses them so that the
  /// same money is never both a transaction and a loan.
  final List<String> from;
  final LoanSide side;

  /// Who the money came from or went to
  final String name;

  /// Always positive, in paisa
  final int amount;

  /// The day it was taken or given
  final DateTime date;
  final String note;

  /// The day it was paid back. null = not paid yet
  final DateTime? paidAt;

  /// 'manual' = typed in, 'import:<time>' = came from that backup file
  final String source;
  final DateTime createdAt;

  bool get paid => paidAt != null;

  /// What the loan did to the balance on [date]: money taken adds, money given takes away.
  /// Paying it back does the opposite.
  int get signedAmount => side == LoanSide.taken ? amount : -amount;

  /// Its part of the balance over a period: [inPeriod] says whether a day belongs to it.
  int balanceIn(bool Function(DateTime) inPeriod) =>
      (inPeriod(date) ? signedAmount : 0) - (paidAt != null && inPeriod(paidAt!) ? signedAmount : 0);

  Loan copyWith({
    int? id,
    LoanSide? side,
    String? name,
    int? amount,
    DateTime? date,
    String? note,
    DateTime? paidAt,
    bool unpaid = false,
    String? source,
    String? uid,
  }) => Loan(
    id: id ?? this.id,
    uid: uid ?? this.uid,
    from: from,
    side: side ?? this.side,
    name: name ?? this.name,
    amount: amount ?? this.amount,
    date: date ?? this.date,
    note: note ?? this.note,
    paidAt: unpaid ? null : (paidAt ?? this.paidAt),
    source: source ?? this.source,
    createdAt: createdAt,
  );

  Map<String, Object?> toDb() => {
    if (id != null) 'id': id,
    'side': side.dbValue,
    'name': name,
    'amount': amount,
    'date_time': date.millisecondsSinceEpoch,
    'note': note,
    'paid_at': paidAt?.millisecondsSinceEpoch,
    'source': source,
    'created_at': createdAt.millisecondsSinceEpoch,
    if (uid != null) 'uid': uid,
    'moved_from': from.join(' '),
  };

  static Loan fromDb(Map<String, Object?> m) => Loan(
    id: m['id'] as int,
    uid: m['uid'] as String?,
    from: splitUids(m['moved_from']),
    side: LoanSide.fromDb(m['side'] as int),
    name: m['name'] as String,
    amount: m['amount'] as int,
    date: DateTime.fromMillisecondsSinceEpoch(m['date_time'] as int),
    note: (m['note'] as String?) ?? '',
    paidAt: m['paid_at'] == null ? null : DateTime.fromMillisecondsSinceEpoch(m['paid_at'] as int),
    source: (m['source'] as String?) ?? 'manual',
    createdAt: DateTime.fromMillisecondsSinceEpoch(m['created_at'] as int),
  );
}

/// "uid1 uid2" -> [uid1, uid2]
List<String> splitUids(Object? v) => v is String && v.isNotEmpty ? v.split(' ') : const [];

/// A deleted transaction or loan that can still be restored (Settings > Trash).
class TrashItem {
  TrashItem({required this.uid, required this.kind, required this.group, required this.deletedAt, required this.data});

  final String uid;

  /// 'txn', 'loan', or 'cat' (a category; only in a [group])
  final String kind;

  /// '' = deleted one by one; otherwise the import whose "Replace all" took it away
  final String group;
  final DateTime deletedAt;

  /// The database row as it was
  final Map<String, Object?> data;

  bool get isLoan => kind == 'loan';
  int get amount => data['amount'] as int;
  DateTime get date => DateTime.fromMillisecondsSinceEpoch(data['date_time'] as int);
  String get note => (data['note'] as String?) ?? '';
  LoanSide get side => LoanSide.fromDb(data['side'] as int);

  /// What it did to the balance when it was made: + money in, − money out
  int get signedAmount {
    final moneyIn = isLoan ? side == LoanSide.taken : data['type'] == TxType.credit.dbValue;
    return moneyIn ? amount : -amount;
  }

  /// The loan's name, or "Transport › Rickshaw"
  String get title => isLoan
      ? data['name'] as String
      : [data['parent_name'], data['cat_name']].whereType<String>().join(categoryPathSeparator);

  static TrashItem fromDb(Map<String, Object?> m) => TrashItem(
    uid: m['uid'] as String,
    kind: m['kind'] as String,
    group: m['grp'] as String,
    deletedAt: DateTime.fromMillisecondsSinceEpoch(m['deleted_at'] as int),
    data: (jsonDecode(m['data'] as String) as Map).cast<String, Object?>(),
  );
}
