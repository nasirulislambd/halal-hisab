/// The app's core data: transactions (Txn) and categories (TxCategory).
/// Each row of the old Bookkeeper PDF (date, Type, Note, Amount)
/// maps straight onto one Txn: Type = category, negative = expense.
library;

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
