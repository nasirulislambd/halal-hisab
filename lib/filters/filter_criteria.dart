import '../data/models.dart';
import '../l10n/lang.dart';
import '../utils/bn_date.dart';
import 'period.dart';

enum TypeFilter {
  both('দুটোই', 'Both'),
  credit('শুধু আয়', 'Income only'),
  debit('শুধু খরচ', 'Expense only');

  const TypeFilter(this._bn, this._en);
  final String _bn;
  final String _en;
  String get label => tr(_bn, _en);
}

/// ফিল্টার ডায়ালগের ৪টি অংশ, প্রতিটির আলাদা অন/অফ (পুরনো অ্যাপের চেকবক্সের মতো)।
/// এই ফিল্টার চার্ট, টোটাল ও লিস্ট তিন জায়গাতেই কাজ করে।
class FilterCriteria {
  const FilterCriteria({
    this.useDate = false,
    this.from,
    this.to,
    this.useType = false,
    this.type = TypeFilter.both,
    this.useCategories = false,
    this.categoryIds = const {},
    this.useNote = false,
    this.note = '',
  });

  final bool useDate;
  final DateTime? from; // অন্তর্ভুক্ত
  final DateTime? to; // অন্তর্ভুক্ত
  final bool useType;
  final TypeFilter type;
  final bool useCategories;
  final Set<int> categoryIds;
  final bool useNote;
  final String note;

  static const empty = FilterCriteria();

  bool get dateActive => useDate && (from != null || to != null);
  bool get typeActive => useType && type != TypeFilter.both;
  bool get categoriesActive => useCategories && categoryIds.isNotEmpty;
  bool get noteActive => useNote && note.trim().isNotEmpty;

  /// কোনো অংশই চালু না থাকলে ফিল্টার "খালি"।
  bool get isEmpty => !dateActive && !typeActive && !categoriesActive && !noteActive;

  DateWindow get dateWindow =>
      DateWindow(from == null ? null : dayStart(from!), to == null ? null : DateTime(to!.year, to!.month, to!.day + 1));

  /// তারিখ বাদে বাকি শর্তগুলো (তারিখ আলাদাভাবে পিরিয়ডের সাথে মেলানো হয়)।
  bool matchesNonDate(Txn t) {
    if (typeActive) {
      if (type == TypeFilter.credit && t.type != TxType.credit) return false;
      if (type == TypeFilter.debit && t.type != TxType.debit) return false;
    }
    if (categoriesActive && !categoryIds.contains(t.categoryId)) return false;
    if (noteActive && !t.note.toLowerCase().contains(note.trim().toLowerCase())) return false;
    return true;
  }

  /// ব্যানারে দেখানোর লেখা: "নোট: medicine · শুধু খরচ"
  String describe(Map<int, TxCategory> cats) {
    final parts = <String>[];
    if (dateActive) parts.add('${tr('তারিখ', 'Date')}: ${dateWindow.describe()}');
    if (typeActive) parts.add(type.label);
    if (categoriesActive) {
      final names = categoryIds.map((id) => cats[id]?.name).whereType<String>().toList();
      parts.add(
        names.length <= 2
            ? '${tr('ক্যাটাগরি', 'Category')}: ${names.join(', ')}'
            : tr('${nd(names.length)}টি ক্যাটাগরি', '${names.length} categories'),
      );
    }
    if (noteActive) parts.add('${tr('নোট', 'Note')}: ${note.trim()}');
    return parts.join(' · ');
  }

  FilterCriteria copyWith({
    bool? useDate,
    DateTime? from,
    DateTime? to,
    bool clearDates = false,
    bool? useType,
    TypeFilter? type,
    bool? useCategories,
    Set<int>? categoryIds,
    bool? useNote,
    String? note,
  }) => FilterCriteria(
    useDate: useDate ?? this.useDate,
    from: clearDates ? null : (from ?? this.from),
    to: clearDates ? null : (to ?? this.to),
    useType: useType ?? this.useType,
    type: type ?? this.type,
    useCategories: useCategories ?? this.useCategories,
    categoryIds: categoryIds ?? this.categoryIds,
    useNote: useNote ?? this.useNote,
    note: note ?? this.note,
  );
}
