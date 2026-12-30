import 'package:flutter/material.dart';

import '../data/database.dart';
import '../data/models.dart';
import '../filters/filter_criteria.dart';
import '../filters/period.dart';
import '../l10n/lang.dart';
import '../platform/theme_memory.dart';
import '../theme/app_colors.dart';

/// What [AppState.undoMerge] puts back: the category that was merged away with its sub-categories
/// (the main one first), and which category each of their transactions was in.
class CategoryMerge {
  const CategoryMerge(this.categories, this.txnCategory);
  final List<TxCategory> categories;
  final Map<int, int> txnCategory;
}

/// One chart slice / one row of the category list.
class CategorySlice {
  CategorySlice({
    required this.categoryId,
    required this.name,
    required this.type,
    required this.amount,
    required this.count,
  });
  final int? categoryId; // null = "Others"
  final String name;
  final TxType type;
  final int amount;
  final int count;
  double percent = 0;
  Color color = AppColors.others;
}

/// The chart opens on Expense: the question most people ask is "where did my money go?".
/// "All" shows income against expense; it never mixes their categories in one circle.
enum ChartMode {
  debit('খরচ', 'Expense'),
  credit('আয়', 'Income'),
  all('সব', 'All');

  const ChartMode(this._bn, this._en);
  final String _bn;
  final String _en;
  String get label => tr(_bn, _en);
}

/// All the app's data and sums in one place. All transactions are kept in memory and
/// filtered there (instant even with thousands of entries).
class AppState extends ChangeNotifier {
  AppState(this.db);
  final AppDatabase db;

  List<TxCategory> _categories = [];
  Map<int, TxCategory> _catById = {};
  Map<int, List<TxCategory>> _subs = {};
  List<Txn> _all = [];
  List<Loan> _loans = [];

  // The app opens on "All time"; the chips change it.
  PeriodSelection _period = const PeriodSelection(PeriodKind.all);
  FilterCriteria _filter = FilterCriteria.empty;

  /// The filter of before a category was opened from the Overview (see [focusCategory]).
  FilterCriteria? _beforeFocus;

  // Cached results
  List<Txn>? _visible;
  Map<int, int>? _usage;
  final Map<TxType?, Map<int, double>> _scores = {};

  bool loaded = false;

  /// Transactions picked with a long press on the Transactions tab (to move or delete together).
  final selection = ValueNotifier<Set<int>>(const {});

  void toggleSelected(int id) {
    final s = {...selection.value};
    if (!s.remove(id)) s.add(id);
    selection.value = s;
  }

  void selectAllVisible() => selection.value = {for (final t in visible) t.id!};

  void clearSelection() {
    if (selection.value.isNotEmpty) selection.value = const {};
  }

  /// The search bar of the phone layout is open.
  final searching = ValueNotifier<bool>(false);

  /// Which side the Loans tab shows; the + button there opens the form on the same side.
  final loanSide = ValueNotifier<LoanSide>(LoanSide.taken);

  // ---------------- settings ----------------
  ThemeMode _themeMode = ThemeMode.system;
  ThemeMode get themeMode => _themeMode;
  AppLanguage get language => Lang.language;
  bool get bnDigits => Lang.bnDigits;

  /// Once, when the app starts.
  Future<void> loadSettings() async {
    final l = await db.getMeta('lang');
    // English by default. If Bangla was chosen before, it stays Bangla.
    Lang.language = l == 'bn' ? AppLanguage.bn : AppLanguage.en;
    Lang.bnDigits = (await db.getMeta('bn_digits')) != '0';
    final theme = await db.getMeta('theme');
    _themeMode = switch (theme) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    rememberThemeForStart(theme ?? 'system');
  }

  Future<void> setLanguage(AppLanguage l) async {
    Lang.language = l;
    await db.setMeta('lang', l == AppLanguage.en ? 'en' : 'bn');
    _languageChanged();
  }

  Future<void> setBnDigits(bool v) async {
    Lang.bnDigits = v;
    await db.setMeta('bn_digits', v ? '1' : '0');
    _languageChanged();
  }

  Future<void> setThemeMode(ThemeMode m) async {
    _themeMode = m;
    final v = switch (m) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      _ => 'system',
    };
    rememberThemeForStart(v);
    await db.setMeta('theme', v);
    notifyListeners();
  }

  void _languageChanged() {
    notifyListeners();
    WidgetsBinding.instance.addPostFrameCallback((_) => Lang.rebuildEverything());
  }

  Future<void> load() async {
    // An entry saved while this reads would be missing from it: then read again.
    int rev;
    List<TxCategory> cats;
    List<Txn> txns;
    List<Loan> loans;
    do {
      rev = db.revision;
      cats = await db.categories();
      txns = await db.transactions();
      loans = await db.loans();
    } while (rev != db.revision);
    _categories = cats;
    _sortCategories();
    _all = txns;
    _loans = loans;
    loaded = true;
    // A filter on a category that is gone (deleted on another device, or replaced by a backup)
    // would show an empty app.
    if (_filter.categoryIds.any((id) => !_catById.containsKey(id))) {
      _filter = _filter.copyWith(categoryIds: _filter.categoryIds.where(_catById.containsKey).toSet());
    }
    _changed();
  }

  void _invalidate() {
    _visible = null;
    _usage = null;
    _scores.clear();
  }

  void _changed() {
    _invalidate();
    // Only what is still on screen stays selected
    if (selection.value.isNotEmpty) {
      final ids = {for (final t in visible) t.id};
      final kept = selection.value.where(ids.contains).toSet();
      if (kept.length != selection.value.length) selection.value = kept;
    }
    notifyListeners();
  }

  void _sortAll() {
    _all.sort((a, b) {
      final c = b.dateTime.compareTo(a.dateTime);
      return c != 0 ? c : (b.id ?? 0).compareTo(a.id ?? 0);
    });
  }

  // ---------------- reading ----------------
  List<TxCategory> get categories => _categories;
  Map<int, TxCategory> get categoryById => _catById;
  List<Txn> get allTransactions => _all;
  PeriodSelection get period => _period;
  FilterCriteria get filter => _filter;
  bool get filterActive => !_filter.isEmpty;

  DateWindow get window => _period.window();

  /// Full name: "Groceries", or "Transport › Rickshaw" for a sub-category.
  String categoryName(int id) {
    final c = _catById[id];
    return c == null ? tr('অজানা', 'Unknown') : categoryLabel(c);
  }

  String categoryLabel(TxCategory c) {
    final parent = c.parentId == null ? null : _catById[c.parentId];
    return parent == null ? c.name : '${parent.name}$categoryPathSeparator${c.name}';
  }

  /// Every category's full name, for reports.
  Map<int, String> get categoryLabels => {for (final c in _categories) c.id!: categoryLabel(c)};

  /// Main categories (A to Z).
  List<TxCategory> get mainCategories => _categories.where((c) => c.parentId == null).toList();

  /// Sub-categories of a main category (A to Z).
  List<TxCategory> subsOf(int id) => _subs[id] ?? const [];

  /// The main category of [id] (itself when it is a main category).
  int rootId(int id) => _catById[id]?.parentId ?? id;

  /// A main category also stands for all its sub-categories (in the filter and reports).
  Set<int> withSubs(Iterable<int> ids) => {
    for (final id in ids) ...[id, for (final s in subsOf(id)) s.id!],
  };

  bool Function(Txn) _matcher(FilterCriteria f) =>
      f.matcher(categoryIds: withSubs(f.categoryIds), categoryName: categoryName);

  List<Txn> get visible {
    return _visible ??= () {
      final w = window;
      final match = _matcher(_filter);
      return _all.where((t) => w.contains(t.dateTime) && match(t)).toList(growable: false);
    }();
  }

  /// How many entries a filter would show (for the filter sheet's button), in the period as it is
  /// or, with [anyDate], in all time.
  int countWith(FilterCriteria f, {bool anyDate = false}) {
    final w = window;
    final match = _matcher(f);
    return _all.where((t) => (anyDate || w.contains(t.dateTime)) && match(t)).length;
  }

  int get totalCredit => visible.where((t) => t.type == TxType.credit).fold(0, (s, t) => s + t.amount);
  int get totalDebit => visible.where((t) => t.type == TxType.debit).fold(0, (s, t) => s + t.amount);

  /// Loans in the balance, for the period shown: a loan counts on the day it was taken or
  /// given, and the other way round on the day it was paid back. It is never income or expense.
  /// A filter shows only matching transactions, so no loans then.
  int get loanBalance => loansInView ? _loans.fold(0, (s, l) => s + l.balanceIn(window.contains)) : 0;
  bool get loansInView => !filterActive;

  /// Income − expense (and loans) of what is shown
  int get balance => totalCredit - totalDebit + loanBalance;

  /// All the money there was at the start of [end] (null = with everything there is), whatever
  /// period or filter is chosen.
  int balanceBefore(DateTime? end) {
    bool before(DateTime d) => end == null || d.isBefore(end);
    return _all.fold(0, (s, t) => before(t.dateTime) ? s + t.signedAmount : s) +
        _loans.fold(0, (s, l) => s + l.balanceIn(before));
  }

  /// The balance before the period shown. null = all time, or a filter shows only some of the
  /// transactions, so there is no balance of a day to tell.
  int? get opening => openingOf(window, everything: !filterActive);

  int? openingOf(DateWindow w, {required bool everything}) => !everything || (w.start == null && w.end == null)
      ? null
      : w.start == null
      ? 0
      : balanceBefore(w.start);

  /// Split by main category (a sub-category's money counts for its main category).
  /// Percentages are of the total of everything shown (like the old app).
  /// Slices under [minPercent] become "Others" in the chart.
  List<CategorySlice> breakdown(ChartMode mode) {
    final map = <String, CategorySlice>{};
    final counts = <String, int>{};
    final sums = <String, int>{};
    for (final t in visible) {
      if (mode == ChartMode.debit && t.type != TxType.debit) continue;
      if (mode == ChartMode.credit && t.type != TxType.credit) continue;
      final root = rootId(t.categoryId);
      final key = '${root}_${t.type.index}';
      sums[key] = (sums[key] ?? 0) + t.amount;
      counts[key] = (counts[key] ?? 0) + 1;
      map[key] ??= CategorySlice(categoryId: root, name: categoryName(root), type: t.type, amount: 0, count: 0);
    }
    final list =
        map.entries
            .map(
              (e) => CategorySlice(
                categoryId: e.value.categoryId,
                name: e.value.name,
                type: e.value.type,
                amount: sums[e.key]!,
                count: counts[e.key]!,
              ),
            )
            .toList()
          ..sort((a, b) => b.amount.compareTo(a.amount));
    // Each category's share of its own kind: an expense of all expenses, an income of all income.
    final totals = <TxType, int>{};
    for (final c in list) {
      totals[c.type] = (totals[c.type] ?? 0) + c.amount;
    }
    var ci = 0, di = 0;
    for (final s in list) {
      final total = totals[s.type] ?? 0;
      s.percent = total == 0 ? 0 : s.amount * 100 / total;
      if (s.type == TxType.credit) {
        s.color = AppColors.creditShades[ci++ % AppColors.creditShades.length];
      } else {
        s.color = AppColors.debitShades[di++ % AppColors.debitShades.length];
      }
    }
    return list;
  }

  /// How often each category is used (to show the most used first).
  Map<int, int> get usage {
    return _usage ??= () {
      final m = <int, int>{};
      for (final t in _all) {
        m[t.categoryId] = (m[t.categoryId] ?? 0) + 1;
      }
      return m;
    }();
  }

  /// Transactions in a category together with its sub-categories.
  int usageWithSubs(int id) => subsOf(id).fold(usage[id] ?? 0, (s, c) => s + (usage[c.id] ?? 0));

  /// How "hot" each category is: every use counts, and uses in the last 60 days count
  /// four times more, so what you use now comes first (not what was common years ago,
  /// for example in imported old data).
  Map<int, double> _usageScore(TxType? type) {
    return _scores[type] ??= () {
      final m = <int, double>{};
      final recent = DateTime.now().subtract(const Duration(days: 60));
      for (final t in _all) {
        if (type != null && t.type != type) continue;
        m[t.categoryId] = (m[t.categoryId] ?? 0) + (t.dateTime.isAfter(recent) ? 5 : 1);
      }
      return m;
    }();
  }

  /// Every category (main and sub), most used first; for [type] only that type's uses count.
  List<TxCategory> categoriesByUsage({TxType? type}) {
    final u = _usageScore(type);
    final list = _categories.where((c) => !c.archived).toList()
      ..sort((a, b) {
        final c = (u[b.id] ?? 0).compareTo(u[a.id] ?? 0);
        return c != 0 ? c : categoryLabel(a).toLowerCase().compareTo(categoryLabel(b).toLowerCase());
      });
    return list;
  }

  /// Main categories, most used first (a main category's score includes its sub-categories).
  List<TxCategory> mainCategoriesByUsage([TxType? type]) {
    final u = _usageScore(type);
    double score(TxCategory c) => subsOf(c.id!).fold(u[c.id] ?? 0, (s, x) => s + (u[x.id] ?? 0));
    final list = mainCategories
      ..sort((a, b) {
        final c = score(b).compareTo(score(a));
        return c != 0 ? c : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    return list;
  }

  /// Sub-categories of [id], most used first.
  List<TxCategory> subsByUsage(int id, [TxType? type]) {
    final u = _usageScore(type);
    return [...subsOf(id)]..sort((a, b) {
      final c = (u[b.id] ?? 0).compareTo(u[a.id] ?? 0);
      return c != 0 ? c : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
  }

  // ---------------- period and filter ----------------
  void setPeriod(PeriodSelection p) {
    _period = p;
    _changed();
  }

  void setFilter(FilterCriteria f) {
    _filter = f;
    _beforeFocus = null; // the person's own filter now
    _changed();
  }

  /// The × of the filter. After opening a category from the Overview: back to how it was.
  void clearFilter() => focused ? endFocus() : setFilter(FilterCriteria.empty);

  /// A category was tapped on the Overview: only its entries of that kind. [endFocus] (Back, or
  /// the Overview tab) brings back what was shown before.
  void focusCategory(int categoryId, TxType type) {
    _beforeFocus ??= _filter;
    _filter = _beforeFocus!.copyWith(
      categoryIds: {categoryId},
      type: type == TxType.credit ? TypeFilter.credit : TypeFilter.debit,
    );
    _changed();
  }

  bool get focused => _beforeFocus != null;

  /// The search box in the header. It works together with the filter.
  void setSearch(String text) {
    _filter = _filter.copyWith(search: text);
    _changed();
  }

  void closeSearch() {
    if (!searching.value) return;
    searching.value = false;
    if (_filter.searchActive) setSearch('');
  }

  void endFocus() {
    if (!focused) return;
    _filter = _beforeFocus!;
    _beforeFocus = null;
    _changed();
  }

  // ---------------- writing transactions ----------------
  Future<Txn> addTxn(Txn t) async {
    final saved = await db.insertTxn(t);
    _all.add(saved);
    _sortAll();
    _changed();
    return saved;
  }

  Future<void> updateTxn(Txn t) async {
    await db.updateTxn(t);
    final i = _all.indexWhere((x) => x.id == t.id);
    if (i >= 0) _all[i] = t;
    _sortAll();
    _changed();
  }

  Future<Txn?> deleteTxn(int id) async {
    final i = _all.indexWhere((x) => x.id == id);
    if (i < 0) return null;
    final t = _all.removeAt(i);
    await db.deleteTxn(id);
    _changed();
    return t;
  }

  /// "Undo": puts a deleted transaction back with the same id.
  Future<void> restoreTxn(Txn t) => restoreTxns([t]);

  /// Deletes many at once (from multi-select). Returns them for "Undo".
  Future<List<Txn>> deleteTxns(Iterable<int> ids) async {
    final set = ids.toSet();
    final removed = _all.where((t) => set.contains(t.id)).toList();
    if (removed.isEmpty) return removed;
    await db.deleteTxns(removed.map((t) => t.id!).toList());
    _all.removeWhere((t) => set.contains(t.id));
    _changed();
    return removed;
  }

  /// "Undo" for one or many deletes: puts them back with the same ids.
  Future<void> restoreTxns(List<Txn> list) async {
    final have = {
      for (final t in _all) ...[t.id, t.uid],
    };
    final missing = list.where((t) => !have.contains(t.id) && !have.contains(t.uid)).toList();
    _all.addAll(await db.insertTxns(missing));
    _sortAll();
    _changed();
  }

  /// Moves the given transactions into [categoryId]. Returns each one's old category for "Undo".
  Future<Map<int, int>> moveTxns(Iterable<int> ids, int categoryId) async {
    final set = ids.toSet();
    final before = <int, int>{
      for (final t in _all)
        if (set.contains(t.id) && t.categoryId != categoryId) t.id!: t.categoryId,
    };
    await setTxnCategories({for (final id in before.keys) id: categoryId});
    return before;
  }

  /// Sets the category of each transaction (txn id -> category id). Also used to undo a move.
  Future<void> setTxnCategories(Map<int, int> txnToCategory) async {
    final m = {
      for (final e in txnToCategory.entries)
        if (_catById.containsKey(e.value)) e.key: e.value,
    };
    if (m.isEmpty) return;
    await db.moveTxns(m);
    _all = [for (final t in _all) m.containsKey(t.id) ? t.copyWith(categoryId: m[t.id]) : t];
    _changed();
  }

  // ---------------- loans ----------------
  /// Every loan, the newest first.
  List<Loan> get loans => _loans;

  /// What is still to be paid back ([LoanSide.taken]) or to come back ([LoanSide.given]).
  int unpaidTotal(LoanSide side) => _loans.where((l) => l.side == side && !l.paid).fold(0, (s, l) => s + l.amount);

  /// Names used in loans before, for the form: those that start with [typed] first, then those
  /// that have it anywhere; the last used first. Without the one that is typed already.
  List<String> loanNames(String typed) {
    final q = typed.trim().toLowerCase();
    final seen = <String>{};
    final names = [
      for (final l in [..._loans]..sort((a, b) => b.createdAt.compareTo(a.createdAt)))
        if (l.name.trim().isNotEmpty && seen.add(l.name.trim().toLowerCase())) l.name.trim(),
    ];
    bool starts(String n) => n.toLowerCase().startsWith(q);
    final hits = names.where((n) => n.toLowerCase().contains(q) && n.toLowerCase() != q);
    return [...hits.where(starts), ...hits.where((n) => !starts(n))];
  }

  void _sortLoans() {
    _loans.sort((a, b) {
      final c = b.date.compareTo(a.date);
      return c != 0 ? c : (b.id ?? 0).compareTo(a.id ?? 0);
    });
  }

  Future<Loan> addLoan(Loan l) async {
    final saved = (await db.insertLoans([l])).single;
    _loans.add(saved);
    _sortLoans();
    _changed();
    return saved;
  }

  Future<void> updateLoan(Loan l) async {
    await db.updateLoan(l);
    final i = _loans.indexWhere((x) => x.id == l.id);
    if (i >= 0) _loans[i] = l;
    _sortLoans();
    _changed();
  }

  /// The round tick: paid back on [paidAt], or not paid (null).
  Future<void> setLoanPaid(Loan l, DateTime? paidAt) =>
      updateLoan(paidAt == null ? l.copyWith(unpaid: true) : l.copyWith(paidAt: paidAt));

  Future<Loan?> deleteLoan(int id) async {
    final i = _loans.indexWhere((x) => x.id == id);
    if (i < 0) return null;
    final l = _loans.removeAt(i);
    await db.deleteLoan(id);
    _changed();
    return l;
  }

  /// "Undo": puts a deleted loan back with the same id.
  Future<void> restoreLoan(Loan l) async {
    if (_loans.any((x) => x.id == l.id || (l.uid != null && x.uid == l.uid))) return;
    await addLoan(l);
  }

  /// The transactions of a category and its sub-categories.
  List<Txn> entriesOf(int categoryId) {
    final ids = withSubs([categoryId]);
    return _all.where((t) => ids.contains(t.categoryId)).toList();
  }

  /// Turns transactions into loans in one step. Returns what "Undo" needs, or null (and nothing
  /// changed) if one of the transactions was changed or deleted meanwhile, by sync for example.
  Future<LoanMove?> moveToLoans(List<Txn> txns, List<Loan> made) async {
    bool same(Txn a, Txn b) =>
        a.uid == b.uid &&
        a.type == b.type &&
        a.amount == b.amount &&
        a.dateTime == b.dateTime &&
        a.categoryId == b.categoryId &&
        a.note == b.note;
    final now = {for (final t in _all) t.id: t};
    if (txns.any((t) => now[t.id] == null || !same(t, now[t.id]!))) return null;
    final before = {for (final l in _loans) l.id};
    if (!await db.moveTxnsToLoans([for (final t in txns) t.id!], made)) return null;
    final ids = {for (final t in txns) t.id};
    _all.removeWhere((t) => ids.contains(t.id));
    _loans = await db.loans();
    _sortLoans();
    _changed();
    return LoanMove(txns, [
      for (final l in _loans)
        if (!before.contains(l.id)) l.id!,
    ]);
  }

  Future<void> undoMoveToLoans(LoanMove m) async {
    await db.undoMoveToLoans(m.loanIds, m.txns);
    await load();
  }

  // ---------------- categories ----------------
  /// Splits "Transport › Rickshaw" into ("Transport", "Rickshaw"); a plain name gives (name, null).
  static (String, String?) splitPath(String label) {
    final i = label.indexOf(categoryPathSeparator.trim());
    if (i < 0) return (label.trim(), null);
    final main = label.substring(0, i).trim();
    final sub = label.substring(i + 1).replaceAll(categoryPathSeparator.trim(), ' ').trim();
    if (main.isEmpty) return (sub, null);
    if (sub.isEmpty) return (main, null);
    return (main, sub);
  }

  /// A name never contains the "›" sign (it separates main and sub-category).
  static String cleanName(String name) =>
      name.replaceAll(categoryPathSeparator.trim(), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

  /// Finds by full name: "Groceries" (a main category) or "Transport › Rickshaw".
  TxCategory? findCategoryByName(String label) {
    final (main, sub) = splitPath(label);
    final m = findChild(null, main);
    if (sub == null || m == null) return sub == null ? m : null;
    return findChild(m.id, sub);
  }

  /// Finds a main category ([parentId] null) or a sub-category of [parentId] by its own name.
  TxCategory? findChild(int? parentId, String name) {
    final n = cleanName(name).toLowerCase();
    for (final c in _categories) {
      if (c.parentId == parentId && c.name.trim().toLowerCase() == n) return c;
    }
    return null;
  }

  /// Returns the existing one if the name is already there (no duplicates).
  /// "Transport › Rickshaw" creates the main category too when needed.
  /// With [parentId] the new one is a sub-category of that main category.
  Future<TxCategory> addCategory(String name, {int? color, int? parentId}) async {
    if (parentId == null) {
      final (main, sub) = splitPath(name);
      if (sub != null) {
        final m = await addCategory(main);
        return addCategory(sub, color: color, parentId: m.id);
      }
    } else if (_catById[parentId]?.parentId != null) {
      parentId = _catById[parentId]!.parentId; // only one level
    }
    final clean = cleanName(name);
    final existing = findChild(parentId, clean);
    if (existing != null) {
      if (existing.archived) await updateCategory(existing.copyWith(archived: false));
      return _catById[existing.id]!;
    }
    final parent = parentId == null ? null : _catById[parentId];
    final c = TxCategory(
      name: clean,
      parentId: parentId,
      // A sub-category takes its main category's colour unless told otherwise
      color:
          color ??
          parent?.color ??
          AppColors.categoryPalette[mainCategories.length % AppColors.categoryPalette.length].toARGB32(),
    );
    final saved = await db.insertCategory(c);
    _categories.add(saved);
    _sortCategories();
    _changed();
    return saved;
  }

  Future<void> updateCategory(TxCategory c) async {
    await db.updateCategory(c);
    final i = _categories.indexWhere((x) => x.id == c.id);
    if (i >= 0) _categories[i] = c;
    _sortCategories();
    _changed();
  }

  /// Moves every transaction of [fromId] into [intoId] and deletes [fromId].
  /// If [fromId] has sub-categories they move under [intoId]'s main category
  /// (one with the same name there is merged into it).
  /// Returns what "Undo" needs, or null if nothing was merged.
  Future<CategoryMerge?> mergeCategory(int fromId, int intoId) async {
    if (fromId == intoId || !_catById.containsKey(fromId) || !_catById.containsKey(intoId)) return null;
    if (rootId(intoId) == fromId) return null; // cannot merge into its own sub-category
    final ids = withSubs([fromId]);
    final before = CategoryMerge(
      [for (final id in ids) _catById[id]!],
      {
        for (final t in _all)
          if (ids.contains(t.categoryId)) t.id!: t.categoryId,
      },
    );
    final newParent = rootId(intoId);
    await _moveSubsUnder(fromId, newParent);
    await db.mergeCategory(fromId, intoId);
    _replaceInFilter(fromId, intoId);
    await load();
    return before;
  }

  Future<void> undoMerge(CategoryMerge m) async {
    await db.undoMerge(m.categories, m.txnCategory);
    await load();
  }

  /// Makes main category [id] a sub-category of main category [parentId]; all its
  /// transactions go with it. Its own sub-categories become sub-categories of [parentId].
  /// If [parentId] already has a sub-category with the same name, the two are merged.
  Future<void> makeSubCategory(int id, int parentId) async {
    final c = _catById[id];
    final p = _catById[parentId];
    if (c == null || p == null || id == parentId || p.parentId != null) return;
    await _moveSubsUnder(id, parentId);
    final same = findChild(parentId, c.name);
    if (same != null && same.id != id) {
      await db.mergeCategory(id, same.id!);
      _replaceInFilter(id, same.id!);
    } else {
      await db.setParent(id, parentId);
    }
    await load();
  }

  /// Makes a sub-category a main category again. False if a main category with that name exists.
  Future<bool> makeMainCategory(int id) async {
    final c = _catById[id];
    if (c == null || c.parentId == null) return true;
    final same = findChild(null, c.name);
    if (same != null) return false;
    await db.setParent(id, null);
    await load();
    return true;
  }

  Future<void> _moveSubsUnder(int fromParent, int toParent) async {
    for (final s in [...subsOf(fromParent)]) {
      final same = findChild(toParent, s.name);
      if (same != null && same.id != s.id) {
        await db.mergeCategory(s.id!, same.id!);
        _replaceInFilter(s.id!, same.id!);
      } else {
        await db.setParent(s.id!, toParent);
      }
    }
  }

  void _replaceInFilter(int fromId, int intoId) {
    if (_filter.categoryIds.contains(fromId)) {
      _filter = _filter.copyWith(
        categoryIds: {..._filter.categoryIds}
          ..remove(fromId)
          ..add(intoId),
      );
    }
  }

  /// A category that is not used (and has no sub-categories) can be deleted.
  Future<bool> deleteCategory(int id) async {
    if ((usage[id] ?? 0) > 0 || subsOf(id).isNotEmpty) return false;
    await db.deleteCategory(id);
    _categories.removeWhere((c) => c.id == id);
    _sortCategories();
    _changed();
    return true;
  }

  void _sortCategories() {
    _categories.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    _catById = {for (final c in _categories) c.id!: c};
    _subs = {};
    for (final c in _categories) {
      if (c.parentId != null) (_subs[c.parentId!] ??= []).add(c);
    }
  }

  // ---------------- trash ----------------
  /// "Restore" on the Trash page. Returns how many came back.
  Future<int> restoreFromTrash(List<TrashItem> items) async {
    final n = await db.restoreFromTrash(items);
    await load();
    return n;
  }

  /// Takes the import [source] back: what it added goes, what it had replaced comes back.
  Future<int> undoReplace(String source) async {
    final n = await db.undoReplace(source);
    await load();
    return n;
  }

  /// Re-read everything after an import/restore.
  Future<void> reload() => load();
}

/// What "Undo" after "Move to Loans" needs.
class LoanMove {
  const LoanMove(this.txns, this.loanIds);
  final List<Txn> txns;
  final List<int> loanIds;
}

/// Gives access to AppState from anywhere in the widget tree.
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child}) : super(notifier: state);

  /// The widget rebuilds when something changes.
  static AppState of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  /// For reading once (in button handlers).
  static AppState read(BuildContext context) => context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
