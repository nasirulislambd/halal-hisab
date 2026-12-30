// Search, opening a category from the Overview, the category picker's arrows, adding an entry again,
// loan names, undoing a merge, and the strip that tells when sync has stopped.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halal_hisab/app.dart';
import 'package:halal_hisab/categories/categories_screen.dart';
import 'package:halal_hisab/data/database.dart';
import 'package:halal_hisab/data/models.dart';
import 'package:halal_hisab/entry/entry_sheet.dart';
import 'package:halal_hisab/filters/filter_criteria.dart';
import 'package:halal_hisab/filters/period.dart';
import 'package:halal_hisab/l10n/lang.dart';
import 'package:halal_hisab/loans/loan_sheet.dart';
import 'package:halal_hisab/state/app_state.dart';
import 'package:halal_hisab/sync/drive_sync.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late AppState state;
  late Directory dir;
  late TxCategory food, fish, extra;

  Future<Txn> add(TxCategory c, int taka, {String note = '', TxType type = TxType.debit, DateTime? on}) => state.addTxn(
    Txn(
      type: type,
      amount: taka * 100,
      dateTime: on ?? DateTime.now(),
      categoryId: c.id!,
      note: note,
      createdAt: DateTime.now(),
    ),
  );

  Future<void> open() async {
    Lang.language = AppLanguage.en;
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('hh_easy');
    await databaseFactory.setDatabasesPath(dir.path);
    state = AppState(await AppDatabase.open());
    await state.load();
    food = await state.addCategory('Food');
    fish = await state.addCategory('Fish', parentId: food.id);
    extra = await state.addCategory('Extra');
    await add(food, 450, note: 'rice');
    await add(fish, 900, note: 'rui');
    await add(extra, 1250, note: 'bus', on: DateTime(2020));
    await add(extra, 5000, type: TxType.credit);
  }

  Future<void> close() async {
    await state.db.db.close();
    await dir.delete(recursive: true);
  }

  group('search and filter', () {
    setUp(open);
    tearDown(close);

    List<int> find(String q) {
      state.setSearch(q);
      return state.visible.map((t) => t.amount ~/ 100).toList()..sort();
    }

    test('finds notes, categories and amounts', () {
      expect(find('RICE'), [450]);
      expect(find('food'), [450, 900], reason: 'a sub-category is found by its main category too');
      expect(find('fish'), [900]);
      expect(find('450'), [450]);
      expect(find('৪৫০'), [450]);
      expect(find('1,250'), [1250]);
      expect(find('45'), isEmpty);
      expect(find('450.50'), isEmpty);
      expect(find('  '), hasLength(4));
    });

    test('works together with the filter; the balance leaves loans out', () async {
      await state.addLoan(
        Loan(side: LoanSide.taken, name: 'K', amount: 700, date: DateTime.now(), createdAt: DateTime.now()),
      );
      state.setFilter(FilterCriteria(categoryIds: {extra.id!}));
      expect(find('extra'), [1250, 5000]);
      expect(state.loansInView, isFalse);
      state.clearFilter();
      expect(state.loansInView, isTrue);
    });

    test('a category from the Overview: only that kind, and back to how it was', () {
      const mine = FilterCriteria(search: 'x');
      state.setFilter(mine);
      state.focusCategory(extra.id!, TxType.debit);
      expect(state.filter.type, TypeFilter.debit);
      state.focusCategory(food.id!, TxType.debit); // another one after it
      expect(state.filter.categoryIds, {food.id});
      state.endFocus();
      expect(state.filter, same(mine));
      state.focusCategory(extra.id!, TxType.credit);
      state.clearFilter(); // the ×
      expect(state.filter, same(mine));
    });
  });

  group('undo a merge', () {
    setUp(open);
    tearDown(close);
    String view() => ([
      for (final t in state.allTransactions) '${state.categoryName(t.categoryId)} ${t.amount}',
      for (final c in state.categories) '${state.categoryLabel(c)} ${c.color}',
    ]..sort()).join('\n');

    test('the category, its sub-categories and their entries come back', () async {
      final into = await state.addCategory('Bazar');
      await state.addCategory('Fish', parentId: into.id); // the two Fish become one
      await state.addCategory('Meat', parentId: food.id);
      final before = view();
      final uid = state.categoryById[food.id]!.uid;
      final m = await state.mergeCategory(food.id!, into.id!);
      expect(state.findCategoryByName('Food'), isNull);
      expect(view(), isNot(before));
      await state.undoMerge(m!);
      expect(view(), before);
      expect(state.findCategoryByName('Food')!.uid, uid);
      final snap = await state.db.exportSnapshot();
      expect(snap.cats.values.where((c) => c.del), isEmpty);
    });
  });

  test('names for a new loan: the last used first, what fits the typed text before the rest', () async {
    await open();
    for (final (i, n) in ['Karim', 'Rahim', 'Abdul Karim', 'karim ', 'Sohel'].indexed) {
      await state.addLoan(
        Loan(side: LoanSide.taken, name: n, amount: 1, date: DateTime(2026), createdAt: DateTime(2026, 1, 1 + i)),
      );
    }
    expect(state.loanNames(''), ['Sohel', 'karim', 'Abdul Karim', 'Rahim']);
    expect(state.loanNames('ka'), ['karim', 'Abdul Karim']);
    expect(state.loanNames('Rahim'), isEmpty);
    await close();
  });

  Future<void> boot(WidgetTester tester, {Widget? home, Size size = const Size(390, 844), double text = 1}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.runAsync(open);
    addTearDown(close);
    await tester.pumpWidget(HalalHisabApp(state: state, intro: false, home: home));
    await tester.pumpAndSettle();
  }

  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 500 && !done(); i++) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    }
    expect(done(), isTrue);
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    }
  }

  testWidgets('phone: search opens the list, says what other dates have, and Back closes it', (tester) async {
    await boot(tester);
    state.setPeriod(const PeriodSelection(PeriodKind.thisMonth));
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'rice');
    await tester.pumpAndSettle();
    expect(find.text('rice · ', findRichText: true).evaluate().length + state.visible.length, 1);
    await tester.enterText(find.byType(TextField), 'bus');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show 1 from other dates'));
    await tester.pumpAndSettle();
    expect(state.visible.single.note, 'bus');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(state.filterActive, isFalse);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('By category'), findsOneWidget);
  });

  testWidgets('a category of the Overview opens its own kind only; Back brings the whole Overview back', (
    tester,
  ) async {
    await boot(tester);
    await tester.drag(find.text('By category'), const Offset(0, -500));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Extra'));
    await tester.pumpAndSettle();
    expect(state.visible.map((t) => t.amount), [125000]);
    expect(find.text('Expense only · Category: Extra'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(state.filterActive, isFalse);
  });

  testWidgets('the category picker: sub-categories behind an arrow, a search opens them', (tester) async {
    await boot(tester);
    await tester.tap(find.byTooltip('New transaction'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All / search'));
    await tester.pumpAndSettle();
    Finder row(String n) => find.widgetWithText(ListTile, n);
    expect(row('Food'), findsOneWidget);
    expect(row('Fish'), findsNothing);
    await tester.tap(find.byTooltip('Show sub-categories'));
    await tester.pumpAndSettle();
    expect(row('Fish'), findsOneWidget);
    await tester.tap(find.byTooltip('Hide sub-categories'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Search or type a new name'), 'fis');
    await tester.pumpAndSettle();
    expect(row('Fish'), findsOneWidget);
    await tester.tap(row('Fish'));
    await tester.pumpAndSettle();
    expect(find.text('Food › Fish'), findsWidgets);
  });

  testWidgets('"Add again" makes a new entry of today with the same things', (tester) async {
    await boot(tester);
    final old = state.allTransactions.firstWhere((t) => t.note == 'bus');
    showEntrySheet(tester.element(find.byType(TabBarView)), existing: old);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text("Add again with today's date"));
    await tester.tap(find.text("Add again with today's date"));
    await tester.pumpAndSettle();
    expect(find.text('New transaction'), findsOneWidget);
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await until(tester, () => state.allTransactions.length == 5);
    final two = state.allTransactions.where((t) => t.note == 'bus').toList();
    expect(two.map((t) => (t.amount, t.categoryId, t.dateTime.year)), [
      (125000, extra.id, DateTime.now().year),
      (125000, extra.id, 2020),
    ]);
  });

  testWidgets('"Save + new" asks for the category again', (tester) async {
    await boot(tester);
    await tester.tap(find.byTooltip('New transaction'));
    await tester.pumpAndSettle();
    final sheet = find.byType(EntrySheet);
    await tester.enterText(find.descendant(of: sheet, matching: find.byType(TextField)).first, '10');
    await tester.tap(find.descendant(of: sheet, matching: find.text('Extra')));
    await tester.ensureVisible(find.text('Save + new'));
    await tester.tap(find.text('Save + new'));
    await until(tester, () => state.allTransactions.length == 5);
    expect(find.text('Saved: Extra 10'), findsOneWidget);
    await tester.enterText(find.descendant(of: sheet, matching: find.byType(TextField)).first, '20');
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Choose a category'), findsOneWidget);
    expect(state.allTransactions, hasLength(5));
  });

  testWidgets('a name of before goes into a new loan with one tap', (tester) async {
    await boot(tester);
    await tester.runAsync(
      () => state.addLoan(
        Loan(side: LoanSide.taken, name: 'Karim', amount: 1, date: DateTime(2026), createdAt: DateTime(2026)),
      ),
    );
    showLoanSheet(tester.element(find.byType(TabBarView)));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ActionChip, 'Karim'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Karim'), findsOneWidget);
    expect(find.byType(ActionChip), findsNothing);
  });

  testWidgets('merging a category offers Undo', (tester) async {
    await boot(tester, home: const CategoriesScreen());
    await tester.tap(find.text('Extra'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Merge into another category'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Food').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Merge'));
    await until(tester, () => state.findCategoryByName('Extra') == null);
    await tester.tap(find.text('Undo'));
    await until(tester, () => state.findCategoryByName('Extra') != null);
    expect(state.usage[extra.id], 2);
  });

  for (final (name, size, text) in [
    ('phone', const Size(390, 844), 1.0),
    ('small phone, large letters', const Size(320, 568), 1.6),
    ('computer', const Size(1240, 800), 1.0),
  ]) {
    testWidgets('sync that has stopped says why; the menu shows the last sync ($name)', (tester) async {
      await boot(tester, size: size, text: text);
      final sync = DriveSync.of(state);
      await tester.runAsync(sync.load);
      sync
        ..enabled = true
        ..last = DateTime(2026, 12, 30, 21, 4);
      await tester.pumpAndSettle();
      expect(find.text('Sync has stopped'), findsNothing);
      sync
        ..problem = SyncOutcome.offline
        ..lastError = 'No internet connection'
        ..last = DateTime.now();
      expect(sync.stopped, isFalse, reason: 'it goes on by itself');
      sync
        ..problem = SyncOutcome.needsSignIn
        ..lastError = 'Please sign in to Google again'
        ..last = DateTime(2026, 12, 30, 21, 4);
      state.setPeriod(state.period);
      await tester.pumpAndSettle();
      expect(find.text('Sync has stopped'), findsOneWidget);
      expect(find.text('Sign in'), findsOneWidget);
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      expect(find.text('30 December 2026, 9:04 PM'), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      // the bar for selected entries has their total, and everything fits
      state.selection.value = {for (final t in state.allTransactions.take(2)) t.id!};
      await tester.pumpAndSettle();
      expect(find.text('2 selected'), findsOneWidget);
    });
  }
}
