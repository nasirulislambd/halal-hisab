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

/// The 4 parts of the filter dialog, each with its own on/off (like the old app's checkboxes).
/// The filter applies to the chart, the totals and the list.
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
  final DateTime? from; // included
  final DateTime? to; // included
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

  /// Some part other than the date is on.
  bool get nonDateActive => typeActive || categoriesActive || noteActive;

  /// The filter is "empty" when no part is on.
  bool get isEmpty => !dateActive && !nonDateActive;

  DateWindow get dateWindow =>
      DateWindow(from == null ? null : dayStart(from!), to == null ? null : DateTime(to!.year, to!.month, to!.day + 1));

  /// Everything except the date (the date is matched together with the period).
  /// [categoryIds] replaces the chosen ones (the app passes them with their sub-categories).
  bool matchesNonDate(Txn t, {Set<int>? categoryIds}) {
    if (typeActive) {
      if (type == TypeFilter.credit && t.type != TxType.credit) return false;
      if (type == TypeFilter.debit && t.type != TxType.debit) return false;
    }
    if (categoriesActive && !(categoryIds ?? this.categoryIds).contains(t.categoryId)) return false;
    if (noteActive && !t.note.toLowerCase().contains(note.trim().toLowerCase())) return false;
    return true;
  }

  /// Text for the banner: "Note: medicine · Expense only"
  String describe(Map<int, String> cats) {
    final parts = <String>[];
    if (dateActive) parts.add('${tr('তারিখ', 'Date')}: ${dateWindow.describe()}');
    if (typeActive) parts.add(type.label);
    if (categoriesActive) {
      final names = categoryIds.map((id) => cats[id]).whereType<String>().toList();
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
