// The entry form: typed text is never thrown away unasked, and saving says so. And the Trash page.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halal_hisab/app.dart';
import 'package:halal_hisab/data/database.dart';
import 'package:halal_hisab/data/models.dart';
import 'package:halal_hisab/entry/entry_sheet.dart';
import 'package:halal_hisab/filters/period.dart';
import 'package:halal_hisab/l10n/lang.dart';
import 'package:halal_hisab/settings/trash_screen.dart';
import 'package:halal_hisab/state/app_state.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late AppState state;
  late Directory dir;

  Future<void> boot(WidgetTester tester, {Widget? home, Future<void> Function()? data, Size? size}) async {
    Lang.language = AppLanguage.en;
    tester.view.physicalSize = size ?? const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      dir = await Directory.systemTemp.createTemp('hh_form');
      await databaseFactory.setDatabasesPath(dir.path);
      state = AppState(await AppDatabase.open());
      await state.load();
      await state.addCategory('Food');
      await data?.call();
    });
    addTearDown(() async {
      await state.db.db.close();
      await dir.delete(recursive: true);
    });
    await tester.pumpWidget(HalalHisabApp(state: state, intro: false, home: home));
    await tester.pumpAndSettle();
  }

  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 500 && !done(); i++) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    }
    expect(done(), isTrue);
    // and let the database finish what it is writing
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    }
  }

  Finder amount() => find.descendant(of: find.byType(EntrySheet), matching: find.byType(TextField)).first;
  final open = find.byTooltip('New transaction');
  bool sheet() => find.byType(EntrySheet).evaluate().isNotEmpty;

  testWidgets('a tap outside, Back and dragging down ask before typed text goes', (tester) async {
    await boot(tester);
    await tester.tap(open);
    await tester.pumpAndSettle();
    await tester.enterText(amount(), '500+45');

    await tester.tapAt(const Offset(200, 20));
    await tester.pumpAndSettle();
    expect(find.text('Discard this entry?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.text('500+45'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Discard this entry?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();

    final top = tester.getTopLeft(find.byType(EntrySheet));
    await tester.flingFrom(top + const Offset(195, 20), const Offset(0, 300), 1500);
    await tester.pumpAndSettle();
    expect(find.text('Discard this entry?'), findsOneWidget);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(sheet(), isFalse);
    expect(state.allTransactions, isEmpty);
  });

  testWidgets('an empty form closes without a question', (tester) async {
    await boot(tester);
    for (final how in ['tap', 'drag']) {
      await tester.tap(open);
      await tester.pumpAndSettle();
      if (how == 'tap') {
        await tester.tapAt(const Offset(200, 20));
      } else {
        await tester.flingFrom(
          tester.getTopLeft(find.byType(EntrySheet)) + const Offset(195, 20),
          const Offset(0, 300),
          1500,
        );
      }
      await tester.pumpAndSettle();
      expect(sheet(), isFalse, reason: how);
    }
  });

  Future<void> addFood(WidgetTester tester, String taka) async {
    await tester.tap(open);
    await tester.pumpAndSettle();
    await tester.enterText(amount(), taka);
    await tester.tap(find.descendant(of: find.byType(EntrySheet), matching: find.text('Food')));
    await tester.pump();
    await tester.ensureVisible(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await until(tester, () => state.allTransactions.isNotEmpty && !sheet());
  }

  testWidgets('saving says so, with Undo', (tester) async {
    await boot(tester);
    await addFood(tester, '120');
    expect(find.textContaining('Saved: Food'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await until(tester, () => state.allTransactions.isEmpty);
  });

  testWidgets('an entry the chosen period hides: it says so, and Show shows it', (tester) async {
    await boot(tester);
    state.setPeriod(const PeriodSelection(PeriodKind.lastMonth));
    await tester.pumpAndSettle();
    await addFood(tester, '120');
    expect(state.visible, isEmpty);
    expect(find.textContaining('outside the period'), findsOneWidget);
    await tester.tap(find.text('Show'));
    await tester.pumpAndSettle();
    expect(state.visible, hasLength(1));
    expect(find.text('Food'), findsWidgets);
  });

  for (final (name, size, big) in [
    ('phone', const Size(390, 844), 1.0),
    ('small phone, large letters', const Size(320, 640), 1.6),
    ('computer', const Size(1366, 768), 1.0),
  ]) {
    testWidgets('the Trash page: restore, delete for good, empty ($name)', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = big;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await boot(
        tester,
        size: size,
        home: const TrashScreen(),
        data: () async {
          final food = state.findCategoryByName('Food')!.id!;
          Future<Txn> add(int a, String note) => state.addTxn(
            Txn(
              type: TxType.debit,
              amount: a * 100,
              dateTime: DateTime(2026, 5, 1),
              categoryId: food,
              note: note,
              createdAt: DateTime(2026, 5, 1),
            ),
          );
          for (final (a, n) in [(100, 'one'), (200, 'two'), (300, 'three')]) {
            await state.deleteTxn((await add(a, n)).id!);
            await Future<void>.delayed(const Duration(milliseconds: 2));
          }
          final many = [for (var i = 0; i < 25; i++) (await add(1, 'm$i')).id!];
          await state.deleteTxns(many);
        },
      );
      await until(tester, () => find.text('Deleted together').evaluate().isNotEmpty);
      expect(find.text('25 transactions'), findsOneWidget);
      // the last deleted first: the 25 together, then "three"
      await tester.tap(find.text('Restore').first);
      await until(tester, () => state.allTransactions.length == 25);
      expect(find.text('25 restored'), findsOneWidget);
      await until(tester, () => find.text('Deleted together').evaluate().isEmpty);

      await tester.tap(find.byTooltip('Delete for good').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('300'), findsWidgets);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await until(tester, () => find.textContaining('three').evaluate().isEmpty);
      expect(find.textContaining('two'), findsOneWidget);

      await tester.tap(find.text('Empty'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await until(tester, () => find.text('The trash is empty').evaluate().isNotEmpty);
      await tester.pump(const Duration(seconds: 5));
    });
  }
}
