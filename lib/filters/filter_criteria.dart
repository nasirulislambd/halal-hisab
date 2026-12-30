import '../data/models.dart';
import '../l10n/lang.dart';
import '../utils/money.dart';

enum TypeFilter {
  both('দুটোই', 'Both'),
  credit('শুধু আয়', 'Income only'),
  debit('শুধু খরচ', 'Expense only');

  const TypeFilter(this._bn, this._en);
  final String _bn;
  final String _en;
  String get label => tr(_bn, _en);
}

/// What the filter shows: a type, some categories, a search text. A part that is left as it is
/// filters nothing. (The dates are the period chips' job.)
/// The filter applies to the chart, the totals and the list.
class FilterCriteria {
  const FilterCriteria({this.type = TypeFilter.both, this.categoryIds = const {}, this.search = ''});

  final TypeFilter type;
  final Set<int> categoryIds;

  /// Looked for in the note, the category's name and the amount
  final String search;

  static const empty = FilterCriteria();

  bool get typeActive => type != TypeFilter.both;
  bool get categoriesActive => categoryIds.isNotEmpty;
  bool get searchActive => search.trim().isNotEmpty;
  bool get isEmpty => !typeActive && !categoriesActive && !searchActive;

  /// A test for each transaction. [categoryIds] replaces the chosen ones (the app passes them with
  /// their sub-categories); [categoryName] gives the full name of a category.
  bool Function(Txn) matcher({Set<int>? categoryIds, required String Function(int id) categoryName}) {
    final ids = categoriesActive ? categoryIds ?? this.categoryIds : null;
    final q = search.trim().toLowerCase();
    final amount = _amount(q);
    final byName = <int, bool>{};
    bool found(Txn t) =>
        t.note.toLowerCase().contains(q) ||
        (byName[t.categoryId] ??= categoryName(t.categoryId).toLowerCase().contains(q)) ||
        (amount != null && amount(t.amount));
    return (t) =>
        (type == TypeFilter.both || (type == TypeFilter.credit) == (t.type == TxType.credit)) &&
        (ids == null || ids.contains(t.categoryId)) &&
        (q.isEmpty || found(t));
  }

  /// "450", "1,250", "৪৫০" or "450.50": "450" also finds 450.50.
  static bool Function(int)? _amount(String q) {
    final n = latinDigits(q).replaceAll(RegExp('[, $taka]'), '');
    if (!RegExp(r'^\d{1,12}(\.\d{0,2})?$').hasMatch(n)) return null;
    final paisa = (double.parse(n) * 100).round();
    return n.contains('.') ? (a) => a == paisa : (a) => a ~/ 100 == paisa ~/ 100;
  }

  /// Text for the banner: "Expense only · Category: Bajar · “rice”"
  String describe(Map<int, String> cats) {
    final parts = <String>[];
    if (typeActive) parts.add(type.label);
    if (categoriesActive) {
      final names = categoryIds.map((id) => cats[id]).whereType<String>().toList();
      parts.add(
        names.length <= 2
            ? '${tr('ক্যাটাগরি', 'Category')}: ${names.join(', ')}'
            : tr('${nd(names.length)}টি ক্যাটাগরি', '${names.length} categories'),
      );
    }
    if (searchActive) parts.add('“${search.trim()}”');
    return parts.join(' · ');
  }

  FilterCriteria copyWith({TypeFilter? type, Set<int>? categoryIds, String? search}) => FilterCriteria(
    type: type ?? this.type,
    categoryIds: categoryIds ?? this.categoryIds,
    search: search ?? this.search,
  );
}
