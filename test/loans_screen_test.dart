// The Loans tab: adding a loan, ticking it, the filters, and the wide window.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halal_hisab/app.dart';
import 'package:halal_hisab/data/database.dart';
import 'package:halal_hisab/data/models.dart';
import 'package:halal_hisab/filters/period_bar.dart';
import 'package:halal_hisab/l10n/lang.dart';
import 'package:halal_hisab/loans/loan_day.dart';
import 'package:halal_hisab/loans/loan_sheet.dart';
import 'package:halal_hisab/loans/loans_screen.dart';
import 'package:halal_hisab/screens/overview_screen.dart';
import 'package:halal_hisab/screens/transactions_screen.dart';
import 'package:halal_hisab/state/app_state.dart';
import 'package:halal_hisab/utils/bn_date.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late AppState state;
  late Directory dir;

  Future<void> boot(WidgetTester tester, Size size) async {
    Lang.language = AppLanguage.en;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      dir = await Directory.systemTemp.createTemp('hh_loans_ui');
      await databaseFactory.setDatabasesPath(dir.path);
      state = AppState(await AppDatabase.open());
      await state.load();
    });
    addTearDown(() async {
      await state.db.db.close();
      await dir.delete(recursive: true);
    });
    await tester.pumpWidget(HalalHisabApp(state: state, intro: false));
    await tester.pumpAndSettle();
  }

  /// Taps something that writes to the database, and waits until the app has the change
  /// (however long the computer takes).
  Future<void> tapAndSave(WidgetTester tester, Finder f) async {
    var saved = false;
    void onChange() => saved = true;
    state.addListener(onChange);
    await tester.tap(f);
    for (var i = 0; i < 1000 && !saved; i++) {
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    }
    state.removeListener(onChange);
    expect(saved, isTrue, reason: 'nothing was saved');
    await tester.pumpAndSettle();
  }

  Future<void> addOne(WidgetTester tester, {required String name, required String amount, String note = ''}) async {
    final fields = find.descendant(of: find.byType(LoanSheet), matching: find.byType(TextField));
    await tester.enterText(fields.at(0), name);
    await tester.enterText(fields.at(1), amount);
    await tester.enterText(fields.at(2), note);
    await tapAndSave(tester, find.descendant(of: find.byType(LoanSheet), matching: find.text('Save')));
  }

  testWidgets('phone: add, tick with a date, see it under Paid, and untick', (tester) async {
    await boot(tester, const Size(390, 844));
    expect(find.byType(PeriodBar), findsOneWidget);
    await tester.tap(find.text('Loans'));
    await tester.pumpAndSettle();

    // the same header, but the period chips and the transaction filter make way
    expect(find.text('Halal Hisab'), findsOneWidget);
    expect(find.byType(PeriodBar), findsNothing);
    expect(find.byTooltip('Filter'), findsNothing);
    expect(find.text('No loans taken'), findsOneWidget);

    // + opens the loan form; name and amount are needed
    await tester.tap(find.byTooltip('New loan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a name'), findsOneWidget);
    expect(find.text('Enter a valid amount'), findsOneWidget);
    expect(state.loans, isEmpty);
    await addOne(tester, name: 'Karim', amount: '4500+500', note: 'laptop');
    expect(find.byType(LoanSheet), findsNothing);
    final l = state.loans.single;
    expect((l.side, l.name, l.amount, l.note, l.paid), (LoanSide.taken, 'Karim', 500000, 'laptop', false));
    expect(find.text('laptop'), findsOneWidget);
    expect(state.balance, 500000);

    // the tick asks first; No changes nothing
    final tick = find.byKey(ValueKey('loan-tick-${l.id}'));
    await tester.tap(tick);
    await tester.pumpAndSettle();
    expect(find.text('Mark as paid?'), findsOneWidget);
    expect(find.text('Paid on'), findsOneWidget);
    final today = DateTime.now();
    expect(find.descendant(of: find.byType(AlertDialog), matching: find.text(fmtDateLong(today))), findsOneWidget);
    await tester.tap(find.text('No'));
    await tester.pumpAndSettle();
    expect(state.loans.single.paid, isFalse);

    await tester.tap(tick);
    await tester.pumpAndSettle();
    await tapAndSave(tester, find.text('Yes'));
    expect(state.loans.single.paidAt, loanDay(today));
    expect(state.balance, 0);
    expect(find.text('Karim'), findsNothing, reason: 'Unpaid is shown first');
    expect(find.text('Nothing unpaid'), findsOneWidget);

    await tester.tap(find.text('Paid'));
    await tester.pumpAndSettle();
    expect(find.text('Karim'), findsOneWidget);

    await tester.tap(tick);
    await tester.pumpAndSettle();
    expect(find.text('Mark as unpaid?'), findsOneWidget);
    await tapAndSave(tester, find.text('Yes'));
    expect(state.loans.single.paid, isFalse);
    expect(state.balance, 500000);

    // Given has its own list, and + opens the form on that side
    await tester.tap(find.text('Given'));
    await tester.pumpAndSettle();
    expect(find.text('No loans given'), findsOneWidget);
    await tester.tap(find.byTooltip('New loan'));
    await tester.pumpAndSettle();
    await addOne(tester, name: 'Sohel', amount: '2000');
    expect(state.loans.firstWhere((l) => l.name == 'Sohel').side, LoanSide.given);

    // Overview: the balance has the loans in it
    await tester.tap(find.text('Overview'));
    await tester.pumpAndSettle();
    expect(find.text('+3,000 ৳'), findsOneWidget);
    expect(find.text('With loans +3,000 ৳'), findsOneWidget);
    expect(find.byType(PeriodBar), findsOneWidget);
    expect(find.byTooltip('Filter'), findsOneWidget);
    await tester.tap(find.byTooltip('New transaction'));
    await tester.pumpAndSettle();
    expect(find.text('New transaction'), findsOneWidget);
  });

  testWidgets('tapping a loan edits it; delete asks and can be undone', (tester) async {
    await boot(tester, const Size(390, 844));
    await tester.runAsync(
      () => state.addLoan(
        Loan(
          side: LoanSide.taken,
          name: 'Karim',
          amount: 500000,
          date: DateTime(2026, 1, 10, 12),
          createdAt: DateTime(2026, 1, 10, 12),
        ),
      ),
    );
    await tester.tap(find.text('Loans'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Karim'));
    await tester.pumpAndSettle();
    expect(find.text('Edit loan'), findsOneWidget);
    await addOne(tester, name: 'Karim Bhai', amount: '6000');
    expect((state.loans.single.name, state.loans.single.amount), ('Karim Bhai', 600000));
    expect(state.loans.single.date, DateTime(2026, 1, 10, 12));

    await tester.tap(find.text('Karim Bhai'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    await tapAndSave(tester, find.text('Delete'));
    expect(state.loans, isEmpty);
    await tapAndSave(tester, find.text('Undo'));
    expect(state.loans.single.name, 'Karim Bhai');
  });

  testWidgets('wide window: Loans stands beside the Overview, with its own button', (tester) async {
    await boot(tester, const Size(1280, 800));
    expect(find.byType(OverviewScreen), findsOneWidget);
    expect(find.byType(TransactionsScreen), findsOneWidget);
    expect(find.byType(LoansScreen), findsNothing);

    await tester.tap(find.text('Loans'));
    await tester.pumpAndSettle();
    expect(find.byType(OverviewScreen), findsOneWidget);
    expect(find.byType(LoansScreen), findsOneWidget);
    expect(find.byType(TransactionsScreen), findsNothing);
    expect(find.byType(PeriodBar), findsOneWidget, reason: 'the period belongs to the Overview');

    await tester.tap(find.text('New loan'));
    await tester.pumpAndSettle();
    await addOne(tester, name: 'Karim', amount: '5000');
    expect(find.text('With loans +5,000 ৳'), findsOneWidget);

    await tester.tap(find.text('Transactions'));
    await tester.pumpAndSettle();
    expect(find.byType(TransactionsScreen), findsOneWidget);
  });

  testWidgets('small phone, large font, Bangla: nothing overflows', (tester) async {
    await boot(tester, const Size(320, 568));
    Lang.language = AppLanguage.bn;
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(() => Lang.language = AppLanguage.en);
    await tester.runAsync(
      () => state.addLoan(
        Loan(
          side: LoanSide.taken,
          name: 'মোহাম্মদ আব্দুর রহমান চৌধুরী',
          amount: 1234567890,
          date: DateTime(2025, 1, 10, 12),
          paidAt: DateTime(2026, 3, 5, 12),
          note: 'ল্যাপটপ ঠিক করার জন্য নেওয়া টাকা, ঈদের পরে ফেরত দেওয়ার কথা',
          createdAt: DateTime(2026, 1, 10, 12),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('দেনা-পাওনা'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('সব'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.textContaining('আব্দুর'));
    await tester.tap(find.textContaining('আব্দুর'));
    await tester.pumpAndSettle();
    expect(find.text('ধার এডিট'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
