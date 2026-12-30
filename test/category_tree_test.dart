import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halal_hisab/categories/category_tree.dart';
import 'package:halal_hisab/data/database.dart';
import 'package:halal_hisab/data/models.dart';
import 'package:halal_hisab/filters/filter_criteria.dart';
import 'package:halal_hisab/filters/filter_sheet.dart';
import 'package:halal_hisab/l10n/lang.dart';
import 'package:halal_hisab/report/report_screen.dart';
import 'package:halal_hisab/state/app_state.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late AppState state;
  late TxCategory transport, bus, rickshaw, train, food, rent;

  /// Transport (Bus 3, Rickshaw 1, Train 0, itself 1), Food (Fish 1), Rent without sub-categories.
  Future<void> demo() async {
    Lang.language = AppLanguage.en;
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final dir = await Directory.systemTemp.createTemp('hh_tree');
    await databaseFactory.setDatabasesPath(dir.path);
    state = AppState(await AppDatabase.open());
    await state.load();
    transport = await state.addCategory('Transport');
    rickshaw = await state.addCategory('Rickshaw', parentId: transport.id);
    bus = await state.addCategory('Bus', parentId: transport.id);
    train = await state.addCategory('Train', parentId: transport.id);
    food = await state.addCategory('Food');
    final fish = await state.addCategory('Fish', parentId: food.id);
    rent = await state.addCategory('Rent');
    for (final (c, amount) in [
      (transport, 100),
      (bus, 10),
      (bus, 11),
      (bus, 12),
      (rickshaw, 50),
      (fish, 500),
      (fish, 501),
      (rent, 9000),
    ]) {
      await state.addTxn(
        Txn(
          type: TxType.debit,
          amount: amount,
          dateTime: DateTime(2026, 11, 1),
          categoryId: c.id!,
          createdAt: DateTime(2026),
        ),
      );
    }
  }

  test('groups: sub-categories under their main category, also in a search', () async {
    await demo();
    List<String> names(String q) => [
      for (final g in categoryGroups(state, q)) '${g.main.name}: ${g.subs.map((c) => c.name).join(', ')}',
    ];
    expect(names(''), ['Transport: Bus, Rickshaw, Train', 'Food: Fish', 'Rent: ']);
    expect(names('RICK'), ['Transport: Rickshaw']);
    expect(names('transport'), ['Transport: Bus, Rickshaw, Train']);
    expect(names('transport › b'), ['Transport: Bus']);
    expect(names('nothing'), isEmpty);
    expect(categoryGroups(state, 'transport').single.subHit, isFalse);
    expect(categoryGroups(state, 'rick').single.subHit, isTrue);
  });

  test('ticking: a main category covers its sub-categories, a sub-category can be alone', () async {
    await demo();
    Set<int> tap(Set<int> s, TxCategory c) => toggleCategory(state, s, c);

    expect(tap({}, bus), {bus.id});
    expect(tap({bus.id!}, bus), isEmpty);
    // The main one replaces the single ones, and goes with all of them
    expect(tap({bus.id!, food.id!}, transport), {transport.id, food.id});
    expect(tap({transport.id!, food.id!}, transport), {food.id});
    // One taken out of a chosen main category: the others stay
    expect(tap({transport.id!}, bus), {rickshaw.id, train.id});
    // Also when both were chosen, as filters from before could be
    expect(tap({transport.id!, bus.id!}, bus), {rickshaw.id, train.id});

    // Select all, without and with a search
    expect(selectGroups(state, {bus.id!}, categoryGroups(state)), {transport.id, food.id, rent.id});
    expect(selectGroups(state, {rent.id!}, categoryGroups(state, 'rick')), {rent.id, rickshaw.id});
    expect(selectGroups(state, {transport.id!}, categoryGroups(state, 'rick')), {transport.id});

    int count(Set<int> ids) => state.countWith(FilterCriteria(categoryIds: ids));
    expect(count({transport.id!}), 5);
    expect(count({bus.id!}), 3);
  });

  Future<void> openFilter(WidgetTester tester, {Set<int> Function()? chosen, Size size = const Size(390, 844)}) async {
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.runAsync(demo);
    if (chosen != null) state.setFilter(FilterCriteria(categoryIds: chosen()));
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: const MaterialApp(home: Scaffold(body: FilterSheet())),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder tile(String name) => find.widgetWithText(CheckboxListTile, name);
  bool? box(WidgetTester tester, String name) => tester.widget<CheckboxListTile>(tile(name)).value;
  Future<void> tapOn(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  Finder arrow(String name) => find.descendant(of: tile(name), matching: find.byType(IconButton));

  testWidgets('filter: the arrow opens the sub-categories and one can be picked alone', (tester) async {
    await openFilter(tester);
    expect(tile('Transport'), findsOneWidget);
    expect(tile('Bus'), findsNothing);
    expect(arrow('Rent'), findsNothing); // nothing inside it

    await tapOn(tester, arrow('Transport'));
    expect(tile('Bus'), findsOneWidget);
    expect(tile('Fish'), findsNothing);
    expect(box(tester, 'Transport'), isFalse); // the arrow only opens, it ticks nothing

    await tapOn(tester, tile('Bus'));
    expect(box(tester, 'Bus'), isTrue);
    expect(box(tester, 'Transport'), isNull); // a dash: only some of it
    expect(find.text('1 of 3 sub-categories'), findsOneWidget);
    expect(find.text('Show 3 transactions'), findsOneWidget);

    await tapOn(tester, tile('Transport'));
    expect(box(tester, 'Transport'), isTrue);
    expect(box(tester, 'Rickshaw'), isTrue);
    expect(find.text('Show 5 transactions'), findsOneWidget);

    await tapOn(tester, arrow('Transport'));
    expect(tile('Bus'), findsNothing);
    expect(box(tester, 'Transport'), isTrue);

    await tapOn(tester, find.byTooltip('Clear the selection'));
    expect(box(tester, 'Transport'), isFalse);
    expect(find.text('Show all transactions'), findsOneWidget); // nothing chosen is everything
    await tester.enterText(find.widgetWithText(TextField, 'Search categories'), 'o');
    await tester.pumpAndSettle();
    await tapOn(tester, find.text('Select all found'));
    expect([box(tester, 'Transport'), box(tester, 'Food')], [true, true]);
  });

  testWidgets('filter: opening a category on a small phone scrolls its sub-categories into view', (tester) async {
    await openFilter(tester, size: const Size(360, 600));
    await tapOn(tester, arrow('Transport'));
    expect(tile('Train').hitTestable(), findsOneWidget);
  });

  testWidgets('filter: a search opens the main category of the sub-category it finds', (tester) async {
    await openFilter(tester);
    final search = find.widgetWithText(TextField, 'Search categories');
    await tester.enterText(search, 'rick');
    await tester.pumpAndSettle();
    expect(tile('Transport'), findsOneWidget);
    expect(tile('Rickshaw'), findsOneWidget);
    expect(tile('Bus'), findsNothing);
    expect(tile('Food'), findsNothing);

    await tapOn(tester, tile('Rickshaw'));
    await tester.enterText(search, '');
    await tester.pumpAndSettle();
    // What was ticked in the search can still be seen after it
    expect(box(tester, 'Rickshaw'), isTrue);
    expect(box(tester, 'Transport'), isNull);
    expect(tile('Fish'), findsNothing);
  });

  testWidgets('filter: opens with the chosen sub-category in view', (tester) async {
    await openFilter(tester, chosen: () => {bus.id!});
    expect(box(tester, 'Bus'), isTrue);
    expect(box(tester, 'Transport'), isNull);
    expect(tile('Fish'), findsNothing);
  });

  testWidgets('report: the same list, for its own category choice', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.runAsync(demo);
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: const MaterialApp(home: ReportScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tapOn(tester, find.text('All time'));
    await tapOn(tester, find.text('All categories'));
    expect(tile('Bus'), findsNothing);
    await tapOn(tester, arrow('Transport'));
    await tapOn(tester, tile('Bus'));
    expect(box(tester, 'Transport'), isNull);
    await tapOn(tester, find.text('Use 1'));
    expect(find.text('Transport › Bus'), findsOneWidget);
  });
}
