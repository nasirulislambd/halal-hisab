import 'package:flutter/material.dart';

import '../data/database.dart';
import '../data/models.dart';
import '../filters/filter_criteria.dart';
import '../filters/period.dart';
import '../l10n/lang.dart';
import '../theme/app_colors.dart';

/// চার্টের একটা টুকরো / ক্যাটাগরি তালিকার একটা সারি।
class CategorySlice {
  CategorySlice({
    required this.categoryId,
    required this.name,
    required this.type,
    required this.amount,
    required this.count,
  });
  final int? categoryId; // null = "অন্যান্য"
  final String name;
  final TxType type;
  final int amount;
  final int count;
  double percent = 0;
  Color color = AppColors.others;
}

enum ChartMode {
  all('সব', 'All'),
  debit('খরচ', 'Expense'),
  credit('আয়', 'Income');

  const ChartMode(this._bn, this._en);
  final String _bn;
  final String _en;
  String get label => tr(_bn, _en);
}

/// পুরো অ্যাপের ডাটা ও হিসাব এক জায়গায়। সব লেনদেন মেমোরিতে রেখে
/// ফিল্টার করা হয় (কয়েক হাজার এন্ট্রিতেও তাৎক্ষণিক)।
class AppState extends ChangeNotifier {
  AppState(this.db);
  final AppDatabase db;

  List<TxCategory> _categories = [];
  Map<int, TxCategory> _catById = {};
  List<Txn> _all = [];

  PeriodSelection _period = const PeriodSelection(PeriodKind.thisMonth);
  FilterCriteria _filter = FilterCriteria.empty;
  bool _filterOn = false;

  // ক্যাশ করা হিসাব
  List<Txn>? _visible;
  Map<int, int>? _usage;
  List<String>? _notes;

  bool loaded = false;

  // ---------------- সেটিংস ----------------
  ThemeMode _themeMode = ThemeMode.system;
  ThemeMode get themeMode => _themeMode;
  AppLanguage get language => Lang.language;
  bool get bnDigits => Lang.bnDigits;

  /// অ্যাপ চালুর সময় একবার।
  Future<void> loadSettings() async {
    final l = await db.getMeta('lang');
    Lang.language = l == 'en' ? AppLanguage.en : AppLanguage.bn;
    Lang.bnDigits = (await db.getMeta('bn_digits')) != '0';
    _themeMode = switch (await db.getMeta('theme')) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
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
    await db.setMeta('theme', switch (m) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      _ => 'system',
    });
    notifyListeners();
  }

  void _languageChanged() {
    notifyListeners();
    WidgetsBinding.instance.addPostFrameCallback((_) => Lang.rebuildEverything());
  }

  Future<void> load() async {
    _categories = await db.categories();
    _catById = {for (final c in _categories) c.id!: c};
    _all = await db.transactions();
    _invalidate();
    loaded = true;
    notifyListeners();
  }

  void _invalidate() {
    _visible = null;
    _usage = null;
    _notes = null;
  }

  void _changed() {
    _invalidate();
    notifyListeners();
  }

  void _sortAll() {
    _all.sort((a, b) {
      final c = b.dateTime.compareTo(a.dateTime);
      return c != 0 ? c : (b.id ?? 0).compareTo(a.id ?? 0);
    });
  }

  // ---------------- পড়া ----------------
  List<TxCategory> get categories => _categories;
  Map<int, TxCategory> get categoryById => _catById;
  List<Txn> get allTransactions => _all;
  PeriodSelection get period => _period;
  FilterCriteria get filter => _filter;
  bool get filterOn => _filterOn;

  /// ফিল্টার চালু এবং কিছু শর্ত আছে
  bool get filterActive => _filterOn && !_filter.isEmpty;

  /// ফিল্টারের তারিখ চালু থাকলে সেটাই পিরিয়ডের জায়গা নেয়।
  bool get filterOverridesPeriod => filterActive && _filter.dateActive;

  DateWindow get window => filterOverridesPeriod ? _filter.dateWindow : _period.window();

  String categoryName(int id) => _catById[id]?.name ?? tr('অজানা', 'Unknown');

  List<Txn> get visible {
    return _visible ??= () {
      final w = window;
      final useFilter = filterActive;
      return _all
          .where((t) => w.contains(t.dateTime) && (!useFilter || _filter.matchesNonDate(t)))
          .toList(growable: false);
    }();
  }

  int get totalCredit => visible.where((t) => t.type == TxType.credit).fold(0, (s, t) => s + t.amount);
  int get totalDebit => visible.where((t) => t.type == TxType.debit).fold(0, (s, t) => s + t.amount);
  int get balance => totalCredit - totalDebit;

  /// ক্যাটাগরি অনুযায়ী ভাগ। % হিসাব হয় দেখানো সব টাকার যোগফলের উপর
  /// (পুরনো অ্যাপের মতো)। [minPercent]-এর ছোট টুকরোগুলো চার্টে "অন্যান্য"।
  List<CategorySlice> breakdown(ChartMode mode) {
    final map = <String, CategorySlice>{};
    final counts = <String, int>{};
    final sums = <String, int>{};
    for (final t in visible) {
      if (mode == ChartMode.debit && t.type != TxType.debit) continue;
      if (mode == ChartMode.credit && t.type != TxType.credit) continue;
      final key = '${t.categoryId}_${t.type.index}';
      sums[key] = (sums[key] ?? 0) + t.amount;
      counts[key] = (counts[key] ?? 0) + 1;
      map[key] ??= CategorySlice(
        categoryId: t.categoryId,
        name: categoryName(t.categoryId),
        type: t.type,
        amount: 0,
        count: 0,
      );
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
    final total = list.fold<int>(0, (s, c) => s + c.amount);
    var ci = 0, di = 0;
    for (final s in list) {
      s.percent = total == 0 ? 0 : s.amount * 100 / total;
      if (s.type == TxType.credit) {
        s.color = AppColors.creditShades[ci++ % AppColors.creditShades.length];
      } else {
        s.color = AppColors.debitShades[di++ % AppColors.debitShades.length];
      }
    }
    return list;
  }

  /// কোন ক্যাটাগরি কতবার ব্যবহার হয়েছে (বেশি ব্যবহৃতগুলো আগে দেখাতে)।
  Map<int, int> get usage {
    return _usage ??= () {
      final m = <int, int>{};
      for (final t in _all) {
        m[t.categoryId] = (m[t.categoryId] ?? 0) + 1;
      }
      return m;
    }();
  }

  List<TxCategory> categoriesByUsage({TxType? type}) {
    final Map<int, int> u;
    if (type == null) {
      u = usage;
    } else {
      u = {};
      for (final t in _all) {
        if (t.type == type) u[t.categoryId] = (u[t.categoryId] ?? 0) + 1;
      }
    }
    final list = _categories.where((c) => !c.archived).toList()
      ..sort((a, b) {
        final c = (u[b.id] ?? 0).compareTo(u[a.id] ?? 0);
        return c != 0 ? c : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    return list;
  }

  /// আগে লেখা নোট, বেশি ব্যবহৃতগুলো আগে।
  List<String> get noteSuggestions {
    return _notes ??= () {
      final m = <String, int>{};
      for (final t in _all) {
        final n = t.note.trim();
        if (n.isEmpty) continue;
        m[n] = (m[n] ?? 0) + 1;
      }
      final list = m.keys.toList()..sort((a, b) => m[b]!.compareTo(m[a]!));
      return list.take(300).toList();
    }();
  }

  // ---------------- পিরিয়ড ও ফিল্টার ----------------
  void setPeriod(PeriodSelection p) {
    _period = p;
    _changed();
  }

  void setFilter(FilterCriteria f, {bool turnOn = true}) {
    _filter = f;
    _filterOn = turnOn && !f.isEmpty;
    _changed();
  }

  void setFilterOn(bool on) {
    _filterOn = on;
    _changed();
  }

  void clearFilter() => setFilter(FilterCriteria.empty, turnOn: false);

  /// চার্ট/তালিকা থেকে একটা ক্যাটাগরিতে ট্যাপ করলে।
  void focusCategory(int categoryId) {
    _filter = _filter.copyWith(useCategories: true, categoryIds: {categoryId});
    _filterOn = true;
    _changed();
  }

  // ---------------- লেনদেন লেখা ----------------
  Future<Txn> addTxn(Txn t) async {
    final id = await db.insertTxn(t);
    final saved = t.copyWith(id: id);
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

  /// "আনডু": মুছে ফেলা লেনদেন একই id-তে ফেরত।
  Future<void> restoreTxn(Txn t) async {
    await db.insertTxn(t);
    _all.add(t);
    _sortAll();
    _changed();
  }

  // ---------------- ক্যাটাগরি ----------------
  TxCategory? findCategoryByName(String name) {
    final n = name.trim().toLowerCase();
    for (final c in _categories) {
      if (c.name.trim().toLowerCase() == n) return c;
    }
    return null;
  }

  /// একই নামে থাকলে সেটাই ফেরত দেয় (ডুপ্লিকেট হয় না)।
  Future<TxCategory> addCategory(String name, {int? color}) async {
    final existing = findCategoryByName(name);
    if (existing != null) {
      if (existing.archived) await updateCategory(existing.copyWith(archived: false));
      return _catById[existing.id]!;
    }
    final c = TxCategory(
      name: name.trim(),
      color: color ?? AppColors.categoryPalette[_categories.length % AppColors.categoryPalette.length].toARGB32(),
    );
    final id = await db.insertCategory(c);
    final saved = TxCategory(id: id, name: c.name, color: c.color);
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

  Future<void> mergeCategory(int fromId, int intoId) async {
    await db.mergeCategory(fromId, intoId);
    _categories.removeWhere((c) => c.id == fromId);
    _all = _all.map((t) => t.categoryId == fromId ? t.copyWith(categoryId: intoId) : t).toList();
    if (_filter.categoryIds.contains(fromId)) {
      _filter = _filter.copyWith(
        categoryIds: {..._filter.categoryIds}
          ..remove(fromId)
          ..add(intoId),
      );
    }
    _sortCategories();
    _changed();
  }

  /// ব্যবহার না হওয়া ক্যাটাগরি মুছে ফেলা যায়।
  Future<bool> deleteCategory(int id) async {
    if ((usage[id] ?? 0) > 0) return false;
    await db.deleteCategory(id);
    _categories.removeWhere((c) => c.id == id);
    _sortCategories();
    _changed();
    return true;
  }

  void _sortCategories() {
    _categories.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    _catById = {for (final c in _categories) c.id!: c};
  }

  /// ইম্পোর্ট/রিস্টোরের পর সব আবার পড়া।
  Future<void> reload() => load();
}

/// উইজেট ট্রির যেকোনো জায়গা থেকে AppState পাওয়ার জন্য।
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child}) : super(notifier: state);

  /// পরিবর্তন হলে উইজেট আবার আঁকা হবে।
  static AppState of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  /// শুধু একবার পড়ার জন্য (বাটনের কাজে)।
  static AppState read(BuildContext context) => context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
