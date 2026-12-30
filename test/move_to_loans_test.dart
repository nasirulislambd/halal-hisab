// "Move to Loans": the entries of a category become loans, and nothing is lost on the way.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halal_hisab/app.dart';
import 'package:halal_hisab/categories/categories_screen.dart';
import 'package:halal_hisab/data/database.dart';
import 'package:halal_hisab/data/models.dart';
import 'package:halal_hisab/filters/period.dart';
import 'package:halal_hisab/l10n/lang.dart';
import 'package:halal_hisab/loans/loan_drafts.dart';
import 'package:halal_hisab/loans/loan_sheet.dart';
import 'package:halal_hisab/loans/move_to_loans_screen.dart';
import 'package:halal_hisab/state/app_state.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory dir;
  late AppState s;

  Future<void> open() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('hh_move');
    await databaseFactory.setDatabasesPath(dir.path);
    s = AppState(await AppDatabase.open());
    await s.load();
  }

  Future<void> close() async {
    await s.db.db.close();
    await dir.delete(recursive: true);
  }

  Future<Txn> add(TxCategory c, TxType type, int taka, DateTime day, String note) =>
      s.addTxn(Txn(type: type, amount: taka * 100, dateTime: day, categoryId: c.id!, note: note, createdAt: day));

  /// Lend: Karim 5,000 in and paid back, Sohel 2,000 out, Rafiq 3,000 in with 1,000 returned,
  /// one without a note, and one in a sub-category. Plus an ordinary income and expense.
  Future<TxCategory> lend() async {
    final salary = await s.addCategory('Salary');
    final food = await s.addCategory('Food');
    final lend = await s.addCategory('Lend');
    final sub = await s.addCategory('Jamal', parentId: lend.id);
    await add(salary, TxType.credit, 20000, DateTime(2026, 1, 2, 9), 'January');
    await add(food, TxType.debit, 4000, DateTime(2026, 2, 3, 9), 'Rice, oil');
    await add(lend, TxType.credit, 5000, DateTime(2026, 1, 10, 22, 30), 'Karim, for the laptop');
    await add(lend, TxType.debit, 5000, DateTime(2026, 3, 5, 8), 'karim');
    await add(lend, TxType.debit, 2000, DateTime(2026, 2, 20, 8), 'Sohel');
    await add(lend, TxType.credit, 3000, DateTime(2026, 4, 1, 8), 'Rafiq (cousin)');
    await add(lend, TxType.debit, 1000, DateTime(2026, 5, 1, 8), 'Rafiq');
    await add(lend, TxType.debit, 700, DateTime(2026, 5, 9, 8), '');
    await add(sub, TxType.debit, 800, DateTime(2026, 6, 9, 8), '');
    return lend;
  }

  /// The balance at the end of every month, and of every single month.
  List<int> balances() {
    final out = <int>[];
    for (var m = 1; m <= 12; m++) {
      for (final from in [DateTime(2026), DateTime(2026, m)]) {
        s.setPeriod(PeriodSelection(PeriodKind.custom, customFrom: from, customTo: DateTime(2026, m + 1, 0)));
        out.add(s.balance);
      }
    }
    s.setPeriod(const PeriodSelection(PeriodKind.all));
    return out..add(s.balance);
  }

  Future<List<Map<String, Object?>>> rows(String table) => s.db.db.query(table, orderBy: 'id');

  LoanDrafts draftsOf(TxCategory c) =>
      LoanDrafts(s.entriesOf(c.id!), categoryName: (t) => s.categoryById[t.categoryId]!.name);

  test('the name is the first part of the note', () {
    expect(nameFromNote('Karim, for the laptop'), 'Karim');
    expect(nameFromNote('Rafiq (cousin)'), 'Rafiq');
    expect(nameFromNote('করিম - বাজার'), 'করিম');
    expect(nameFromNote('Al-Amin'), 'Al-Amin');
    expect(nameFromNote('করিম ভাইকে দিলাম'), 'করিম ভাইকে দিলাম');
    expect(nameFromNote('  '), '');
    expect(nameFromNote(', x'), 'x');
    expect(nameFromNote('a' * 300), hasLength(100));
  });

  group('data', () {
    setUp(open);
    tearDown(close);

    test('sides, names, notes, days, and a repayment that belongs to its loan', () async {
      final d = draftsOf(await lend());
      final loans = {for (final x in d.list) '${x.name} ${x.entry.amount ~/ 100}': x.toLoan()};
      expect(loans.keys, {'Karim 5000', 'Sohel 2000', 'Rafiq 3000', 'Rafiq 1000', 'Lend 700', 'Jamal 800'});
      final karim = loans['Karim 5000']!;
      expect(karim.side, LoanSide.taken);
      expect(karim.date, DateTime(2026, 1, 10, 12));
      expect(karim.paidAt, DateTime(2026, 3, 5, 12));
      expect(karim.note, 'Karim, for the laptop · karim');
      expect(karim.from, hasLength(2));
      expect(loans['Sohel 2000']!.side, LoanSide.given);
      expect(loans['Sohel 2000']!.note, '');
      expect(loans['Rafiq 3000']!.note, 'Rafiq (cousin)');
      expect(loans['Rafiq 3000']!.paid, isFalse);
      // a part repayment is a loan of its own, and is pointed out
      expect(loans['Rafiq 1000']!.side, LoanSide.given);
      expect(d.list.where(d.hasOtherWay).map((x) => x.entry.amount), {300000, 100000});
      // a changed name keeps the note
      expect((d.list.firstWhere((x) => x.name == 'Sohel')..name = 'Sohel vai').toLoan().note, 'Sohel');
    });

    test('split and join', () async {
      final d = draftsOf(await lend());
      final karim = d.list.firstWhere((x) => x.back != null);
      d.split(karim);
      expect(karim.back, isNull);
      expect(d.list, hasLength(7));
      final other = d.possibleRepayment(karim)!;
      expect(other.name, 'karim');
      expect(d.possibleRepayment(other), isNull, reason: 'a repayment comes after its loan');
      other.name = 'Someone else';
      d.join(karim, other);
      expect(d.list, hasLength(6));
      expect(karim.toLoan().paidAt, DateTime(2026, 3, 5, 12));
    });

    test('two entries without a note are never joined by themselves', () async {
      final c = await s.addCategory('Lend');
      await add(c, TxType.credit, 500, DateTime(2026, 1, 1), '');
      await add(c, TxType.debit, 500, DateTime(2026, 1, 2), '');
      final d = draftsOf(c);
      expect(d.list, hasLength(2));
      expect(d.possibleRepayment(d.list.last), d.list.first);
    });

    test('the balance of every period stays the same, and undo brings back every entry', () async {
      final c = await lend();
      final before = balances();
      final txns = await rows('transactions');
      final d = draftsOf(c);
      d.list.firstWhere((x) => x.name == 'Sohel').on = false;
      final chosen = d.chosen.toList();
      final move = (await s.moveToLoans([for (final x in chosen) ...x.entries], [for (final x in chosen) x.toLoan()]))!;
      expect(balances(), before);
      expect(s.loans, hasLength(5));
      expect(s.entriesOf(c.id!).map((t) => t.note), ['Sohel']);
      expect(s.totalCredit, 2000000, reason: 'a loan is not income');
      // the same after a restart
      await s.load();
      expect(balances(), before);
      expect(s.loans.firstWhere((l) => l.name == 'Karim').from, hasLength(2));

      await s.undoMoveToLoans(move);
      expect(balances(), before);
      expect(s.loans, isEmpty);
      List<Map<String, Object?>> plain(List<Map<String, Object?>> r) => [
        for (final x in r) {...x}..remove('updated_at'),
      ];
      expect(plain(await rows('transactions')), plain(txns));
      final dead = await s.db.db.query('tombstones');
      expect(dead.map((t) => t['kind']).toSet(), {'loan'});

      // and it can be moved again
      final again = draftsOf(c).list;
      expect(
        await s.moveToLoans([for (final x in again) ...x.entries], [for (final x in again) x.toLoan()]),
        isNotNull,
      );
      expect(balances(), before);
    });

    test('all or nothing: when an entry is gone, or saving a loan fails, nothing changes', () async {
      final c = await lend();
      final d = draftsOf(c).list;
      final txns = [for (final x in d) ...x.entries];
      final loans = [for (final x in d) x.toLoan()];
      final before = await rows('transactions');
      // changed since the list was made
      final t = txns.first;
      await s.updateTxn(t.copyWith(amount: t.amount + 1));
      expect(await s.moveToLoans(txns, loans), isNull);
      await s.updateTxn(t);
      // deleted behind the app's back
      expect(await s.db.moveTxnsToLoans([...txns.map((t) => t.id!), 9999], loans), isFalse);
      // two loans with one uid: the last step fails
      await expectLater(
        s.db.moveTxnsToLoans([for (final t in txns) t.id!], [...loans, loans.first]),
        throwsA(anything),
      );
      await s.load();
      expect(s.loans, isEmpty);
      expect((await rows('transactions')).length, before.length);
      expect(await s.db.db.query('tombstones'), isEmpty);
    });
  });

  // ------------------------------------------------------------------ the page
  Future<void> boot(
    WidgetTester tester,
    Size size, {
    Widget? home,
    AppLanguage lang = AppLanguage.en,
    double font = 1,
  }) async {
    Lang.language = lang;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = font;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    addTearDown(() => Lang.language = AppLanguage.en);
    await tester.runAsync(() async {
      await open();
      await lend();
    });
    addTearDown(close);
    await tester.pumpWidget(HalalHisabApp(state: s, intro: false, home: home));
    await tester.pumpAndSettle();
  }

  Future<void> tapAndWait(WidgetTester tester, Finder f, bool Function() done) async {
    await tester.tap(f);
    for (var i = 0; i < 1000 && !done(); i++) {
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    }
    expect(done(), isTrue);
    await tester.pumpAndSettle();
  }

  testWidgets('from the category: untick, rename, move, undo, move', (tester) async {
    await boot(tester, const Size(390, 1500), home: const CategoriesScreen());
    final before = s.balance;
    await tester.tap(find.text('Lend'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move to Loans'));
    await tester.pumpAndSettle();
    expect(find.text('6 of 6 chosen'), findsOneWidget);
    expect(find.textContaining('The balance stays the same'), findsOneWidget);
    expect(find.text('Split'), findsOneWidget);

    final sohel = s.allTransactions.firstWhere((t) => t.note == 'Sohel');
    await tester.tap(find.byKey(ValueKey('move-tick-${sohel.id}')));
    await tester.pumpAndSettle();
    expect(find.text('5 of 6 chosen'), findsOneWidget);

    // the entry without a note gets a name; its side can be changed too, with a warning
    await tester.tap(find.text('Lend'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Taken').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('changing the side changes your balance'), findsOneWidget);
    await tester.tap(find.text('Given').last);
    await tester.enterText(find.byType(TextField), 'Hasan');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Hasan'), findsOneWidget);

    Future<void> move() async {
      await tester.tap(find.text('Move 5 to Loans'));
      await tester.pumpAndSettle();
      expect(find.textContaining('6 transactions will leave'), findsOneWidget);
      await tapAndWait(tester, find.text('Yes, move'), () => s.loans.isNotEmpty);
      expect(find.text('5 loans are in the Loans tab now.'), findsOneWidget);
      expect(s.balance, before);
    }

    await move();
    await tapAndWait(tester, find.text('Undo'), () => s.loans.isEmpty && s.allTransactions.length == 9);
    expect(s.balance, before);
    expect(find.text('5 of 6 chosen'), findsOneWidget, reason: 'the choices are still there');
    await tester.pumpAndSettle(const Duration(seconds: 5)); // the message at the bottom goes
    await move();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.byType(CategoriesScreen), findsOneWidget);
    expect(s.loans.map((l) => l.name), containsAll(['Hasan', 'Karim', 'Rafiq', 'Jamal']));
    expect(s.allTransactions.map((t) => t.note), containsAll(['Sohel', 'January', 'Rice, oil']));
  });

  testWidgets('from the Loans tab: the empty list and the New loan form', (tester) async {
    await boot(tester, const Size(390, 844));
    await tester.tap(find.text('Loans'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bring entries from a category'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Food').last);
    await tester.pumpAndSettle();
    expect(find.byType(MoveToLoansScreen), findsOneWidget);
    expect(find.text('Rice'), findsOneWidget, reason: 'any category can be moved');
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('New loan'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Bring entries from a category').last);
    await tester.tap(find.text('Bring entries from a category').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salary').last);
    await tester.pumpAndSettle();
    expect(find.byType(MoveToLoansScreen), findsOneWidget);
    expect(find.byType(LoanSheet), findsNothing);
  });

  testWidgets('a change by sync while the page is open shows up in it', (tester) async {
    await boot(tester, const Size(390, 1500), home: const CategoriesScreen());
    await tester.tap(find.text('Lend'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move to Loans'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      final sohel = s.allTransactions.firstWhere((t) => t.note == 'Sohel');
      await s.updateTxn(sohel.copyWith(note: 'Sohel Rana'));
    });
    await tester.pumpAndSettle();
    expect(find.text('Sohel Rana'), findsOneWidget);
  });

  for (final (name, size, font) in [
    ('small phone, large letters', const Size(320, 568), 1.5),
    ('computer', const Size(1280, 760), 1.0),
  ]) {
    testWidgets('nothing overflows: $name', (tester) async {
      await boot(tester, size, home: const CategoriesScreen(), lang: AppLanguage.bn, font: font);
      await tester.ensureVisible(find.text('Lend'));
      await tester.tap(find.text('Lend'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('দেনা-পাওনায় নিন'));
      await tester.tap(find.text('দেনা-পাওনায় নিন'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Karim'), 200, scrollable: find.byType(Scrollable).last);
      await tester.pumpAndSettle();
      expect(find.text('Karim'), findsOneWidget);
      await tester.tap(find.text('Karim'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ঠিক আছে'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('টি দেনা-পাওনায় নিন'));
      await tester.pumpAndSettle();
      expect(find.text('দেনা-পাওনায় নেবেন?'), findsOneWidget);
    });
  }
}
