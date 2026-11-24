/// অ্যাপের মূল ডাটা: লেনদেন (Txn) ও ক্যাটাগরি (TxCategory)।
/// পুরনো Bookkeeper PDF-এর প্রতিটি সারি (তারিখ, Type, Note, Amount)
/// সরাসরি একটা Txn-এ বসে যায়: Type = ক্যাটাগরি, মাইনাস = খরচ।
library;

enum TxType {
  debit, // খরচ
  credit; // আয়

  String get label => this == TxType.debit ? 'খরচ' : 'আয়';
  int get dbValue => this == TxType.debit ? 0 : 1;
  static TxType fromDb(int v) => v == 1 ? TxType.credit : TxType.debit;
}

class TxCategory {
  const TxCategory({
    this.id,
    required this.name,
    required this.color,
    this.archived = false,
  });

  final int? id;
  final String name;

  /// ARGB রঙ (আইকনের জন্য)
  final int color;
  final bool archived;

  TxCategory copyWith({String? name, int? color, bool? archived}) => TxCategory(
        id: id,
        name: name ?? this.name,
        color: color ?? this.color,
        archived: archived ?? this.archived,
      );

  Map<String, Object?> toDb() => {
        if (id != null) 'id': id,
        'name': name,
        'color': color,
        'archived': archived ? 1 : 0,
      };

  static TxCategory fromDb(Map<String, Object?> m) => TxCategory(
        id: m['id'] as int,
        name: m['name'] as String,
        color: (m['color'] as int?) ?? 0xFF107552,
        archived: (m['archived'] as int? ?? 0) == 1,
      );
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
  });

  final int? id;
  final TxType type;

  /// সবসময় ধনাত্মক, পয়সায়। খরচ না আয় সেটা [type] বলে।
  final int amount;
  final DateTime dateTime;
  final int categoryId;
  final String note;

  /// 'manual' = নিজে লেখা, 'import:<সময়>' = কোন ইম্পোর্ট থেকে এসেছে
  final String source;
  final DateTime createdAt;

  /// আয় হলে +, খরচ হলে −
  int get signedAmount => type == TxType.credit ? amount : -amount;

  Txn copyWith({
    int? id,
    TxType? type,
    int? amount,
    DateTime? dateTime,
    int? categoryId,
    String? note,
    String? source,
  }) =>
      Txn(
        id: id ?? this.id,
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
      };

  static Txn fromDb(Map<String, Object?> m) => Txn(
        id: m['id'] as int,
        type: TxType.fromDb(m['type'] as int),
        amount: m['amount'] as int,
        dateTime: DateTime.fromMillisecondsSinceEpoch(m['date_time'] as int),
        categoryId: m['category_id'] as int,
        note: (m['note'] as String?) ?? '',
        source: (m['source'] as String?) ?? 'manual',
        createdAt: DateTime.fromMillisecondsSinceEpoch(m['created_at'] as int),
      );
}
