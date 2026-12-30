// Screenshot generator (demo data only, never personal data).
// Run: flutter test tool/screens_test.dart --update-goldens
// Pictures are written to tool/screens/. This does not run in CI.
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halal_hisab/app.dart';
import 'package:halal_hisab/backup/drive_backup.dart';
import 'package:halal_hisab/backup/drive_screen.dart';
import 'package:halal_hisab/categories/categories_screen.dart';
import 'package:halal_hisab/data/database.dart';
import 'package:halal_hisab/data/models.dart';
import 'package:halal_hisab/entry/entry_sheet.dart';
import 'package:halal_hisab/filters/filter_sheet.dart';
import 'package:halal_hisab/filters/period.dart';
import 'package:halal_hisab/filters/period_bar.dart';
import 'package:halal_hisab/import_export/files_screen.dart';
import 'package:halal_hisab/import_export/import_screen.dart';
import 'package:halal_hisab/import_export/table_import.dart';
import 'package:halal_hisab/l10n/lang.dart';
import 'package:halal_hisab/loans/loan_sheet.dart';
import 'package:halal_hisab/loans/move_to_loans_screen.dart';
import 'package:halal_hisab/security/app_lock.dart';
import 'package:halal_hisab/security/lock_screen.dart';
import 'package:halal_hisab/security/lock_settings.dart';
import 'package:halal_hisab/report/report_renderer.dart';
import 'package:halal_hisab/report/report_screen.dart';
import 'package:halal_hisab/settings/settings_screen.dart';
import 'package:halal_hisab/settings/trash_screen.dart';
import 'package:halal_hisab/state/app_state.dart';
import 'package:halal_hisab/sync/drive_sync.dart';
import 'package:halal_hisab/theme/app_theme.dart';
import 'package:halal_hisab/widgets/app_intro.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<void> _loadFonts() async {
  Future<void> fam(String name, List<String> files) async {
    final l = FontLoader(name);
    for (final f in files) {
      l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
    }
    await l.load();
  }

  final sdk = p.dirname(p.dirname(Platform.resolvedExecutable));
  final icons = [
    '$sdk/../../../artifacts/material_fonts/MaterialIcons-Regular.otf',
    '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  ].firstWhere((f) => File(f).existsSync());
  await fam('MaterialIcons', [icons]);
  await fam('Inter', [
    for (final w in [400, 500, 600, 700, 800]) 'assets/fonts/Inter-Latin-$w.ttf',
  ]);
  await fam('Montserrat', [
    for (final w in [800]) 'assets/fonts/Montserrat-Latin-$w.ttf',
  ]);
  await fam('HindSiliguri', [
    for (final w in [400, 500, 600, 700]) 'assets/fonts/HindSiliguri-Bengali-$w.ttf',
  ]);
}

Future<AppState> _demoState() async {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  final dir = await Directory.systemTemp.createTemp('hh');
  final path = p.join(dir.path, 'halal_hisab.db');
  await databaseFactory.setDatabasesPath(dir.path);
  if (File(path).existsSync()) File(path).deleteSync();
  final db = await AppDatabase.open();
  final state = AppState(db);
  await state.load();
  // The app starts without categories; the demo makes its own.
  final cats = <String, int>{};
  for (final n in [
    'Fiverr',
    'Extra income',
    'House rent',
    'Bajar',
    'Family expense',
    'Wifi',
    'Mother',
    'Travel',
    'Donate',
    'Pocket money',
    'Study',
  ]) {
    cats[n] = (await state.addCategory(n)).id!;
  }
  final rnd = Random(7);
  final now = DateTime.now();
  Future<void> add(TxType t, String cat, int taka, int daysAgo, int hour, String note) => state.addTxn(
    Txn(
      type: t,
      amount: taka * 100,
      dateTime: DateTime(now.year, now.month, now.day - daysAgo, hour, rnd.nextInt(60)),
      categoryId: cats[cat]!,
      note: note,
      createdAt: now,
    ),
  );
  await add(TxType.credit, 'Fiverr', 42500, 1, 11, 'Logo project');
  await add(TxType.credit, 'Extra income', 8000, 3, 18, '');
  await add(TxType.debit, 'House rent', 12000, 2, 10, 'November');
  await add(TxType.debit, 'Bajar', 1450, 0, 9, 'dal, chal, tel');
  await add(TxType.debit, 'Bajar', 860, 1, 19, 'sobji');
  await add(TxType.debit, 'Family expense', 3500, 0, 13, 'medicine');
  await add(TxType.debit, 'Wifi', 1000, 4, 20, '');
  await add(TxType.debit, 'Mother', 5000, 5, 16, '');
  await add(TxType.debit, 'Travel', 650, 2, 8, 'CNG');
  await add(TxType.debit, 'Donate', 1000, 6, 14, 'masjid');
  await add(TxType.debit, 'Pocket money', 300, 0, 17, 'cha nasta');
  await add(TxType.debit, 'Study', 2200, 7, 12, 'books');
  // Sub-categories
  cats['Fish'] = (await state.addCategory('Fish', parentId: cats['Bajar'])).id!;
  cats['CNG'] = (await state.addCategory('CNG', parentId: cats['Travel'])).id!;
  cats['Bus'] = (await state.addCategory('Bus', parentId: cats['Travel'])).id!;
  await add(TxType.debit, 'Fish', 900, 0, 8, 'rui');
  await add(TxType.debit, 'CNG', 250, 1, 9, '');
  await add(TxType.debit, 'Bus', 60, 3, 9, '');
  // Loans
  DateTime day(int ago) => DateTime(now.year, now.month, now.day - ago, 12);
  for (final (side, name, taka, ago, paidAgo, note) in [
    (LoanSide.taken, 'Karim', 5000, 18, null, 'For the laptop repair'),
    (LoanSide.taken, 'Rafiq', 3000, 10, null, 'Return in January'),
    (LoanSide.taken, 'Hasan', 2000, 57, 20, 'House rent'),
    (LoanSide.given, 'Sohel', 2000, 12, null, 'For bus fare home'),
    (LoanSide.given, 'Jamal', 1500, 86, 30, 'Books'),
  ]) {
    await state.addLoan(
      Loan(
        side: side,
        name: name,
        amount: taka * 100,
        date: day(ago),
        paidAt: paidAgo == null ? null : day(paidAgo),
        note: note,
        createdAt: now,
      ),
    );
  }
  return state;
}

/// Images are decoded outside the fake test clock, so load them for real first.
Future<void> _precache(WidgetTester tester) async {
  final ctx = tester.element(find.byType(Navigator).first);
  await tester.runAsync(() async {
    for (final a in ['assets/brand/logo.png', AppIntro.logoAsset]) {
      await precacheImage(AssetImage(a), ctx);
    }
  });
  await tester.pump();
}

Future<void> _shot(WidgetTester tester, String name, {bool settle = true}) async {
  if (settle) await tester.pumpAndSettle(const Duration(milliseconds: 400));
  await expectLater(find.byType(MaterialApp), matchesGoldenFile('screens/$name.png'));
}

void main() {
  late AppState state;

  setUpAll(() async {
    await _loadFonts();
  });

  Future<void> boot(WidgetTester tester, {Widget? home, ThemeMode mode = ThemeMode.light}) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      state = await _demoState();
      await state.setThemeMode(mode);
    });
    await tester.pumpWidget(HalalHisabApp(state: state, home: home, intro: false));
    await tester.pumpAndSettle();
    await _precache(tester);
  }

  testWidgets('opening animation', (tester) async {
    Lang.language = AppLanguage.en;
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async => state = await _demoState());
    await tester.pumpWidget(HalalHisabApp(state: state));
    await _precache(tester);
    await tester.pump();
    await _shot(tester, '0a_opening_start', settle: false);
    await tester.pump(const Duration(milliseconds: 950));
    await _shot(tester, '0b_opening', settle: false);
    await tester.pumpAndSettle();
  });

  testWidgets('overview bn light', (tester) async {
    Lang.language = AppLanguage.bn;
    Lang.bnDigits = true;
    await boot(tester);
    await _shot(tester, '1_overview');
    await tester.drag(find.byType(TabBarView), const Offset(-600, 0));
    await _shot(tester, '2_transactions');
  });

  testWidgets('entry sheet', (tester) async {
    Lang.language = AppLanguage.bn;
    Lang.bnDigits = true;
    await boot(tester);
    final ctx = tester.element(find.byType(TabBarView));
    showEntrySheet(ctx, type: TxType.debit);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '450+50');
    await _shot(tester, '3_entry');
  });

  testWidgets('categories with sub-categories', (tester) async {
    Lang.language = AppLanguage.en;
    await boot(tester, home: const CategoriesScreen());
    await _shot(tester, '17_categories');
    await tester.tap(find.text('Travel'));
    await _shot(tester, '18_category_actions');
  });

  testWidgets('select transactions and move', (tester) async {
    Lang.language = AppLanguage.en;
    await boot(tester);
    await tester.drag(find.byType(TabBarView), const Offset(-600, 0));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Pocket money'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bajar').first);
    await _shot(tester, '19_select_transactions');
    await tester.tap(find.text('Move'));
    await _shot(tester, '20_move_to_category');
  });

  testWidgets('entry sheet en', (tester) async {
    Lang.language = AppLanguage.en;
    await boot(tester);
    final ctx = tester.element(find.byType(TabBarView));
    showEntrySheet(ctx, type: TxType.debit);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '450+50×2');
    await _shot(tester, '21_entry_en');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.tap(find.text('='));
    await _shot(tester, '22_entry_equals');
  });

  testWidgets('dark', (tester) async {
    Lang.language = AppLanguage.bn;
    Lang.bnDigits = true;
    await boot(tester, mode: ThemeMode.dark);
    await _shot(tester, '4_overview_dark');
  });

  testWidgets('english', (tester) async {
    Lang.language = AppLanguage.en;
    await boot(tester);
    await _shot(tester, '5_overview_en');
  });

  testWidgets('settings', (tester) async {
    Lang.language = AppLanguage.bn;
    Lang.bnDigits = true;
    await boot(tester, home: const SettingsScreen());
    await _shot(tester, '6_settings');
  });

  testWidgets('chart popup', (tester) async {
    Lang.language = AppLanguage.en;
    await boot(tester);
    final chart = find.byType(PieChart);
    final c = tester.getCenter(chart);
    await tester.tapAt(c + const Offset(30, -92));
    await _shot(tester, '8_chart_popup');
  });

  testWidgets('backup', (tester) async {
    Lang.language = AppLanguage.en;
    await boot(tester, home: const FilesScreen());
    await _shot(tester, '9_backup');
  });

  for (final bn in [false, true]) {
    testWidgets('import section with AI prompt ${bn ? 'bn' : 'en'}', (tester) async {
      Lang.language = bn ? AppLanguage.bn : AppLanguage.en;
      await boot(tester, home: const FilesScreen());
      await tester.drag(find.byType(ListView).first, const Offset(0, -3000));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).first, const Offset(0, -3000));
      await _shot(tester, '12_import_ai_prompt_${bn ? 'bn' : 'en'}');
    });
  }

  testWidgets('report excel', (tester) async {
    Lang.language = AppLanguage.en;
    await boot(tester, home: const ReportScreen());
    await tester.tap(find.text('Excel (.xlsx)'));
    await _shot(tester, '13_report_excel');
  });

  testWidgets('import mapping', (tester) async {
    Lang.language = AppLanguage.en;
    final table = readTable('bookkeeper_export.pdf', File('test/fixtures/sample_bookkeeper.pdf').readAsBytesSync());
    await boot(
      tester,
      home: ImportMappingScreen(fileName: 'bookkeeper_export.pdf', table: table),
    );
    await _shot(tester, '10_import_top');
    await tester.drag(find.byType(ListView).first, const Offset(0, -1400));
    await _shot(tester, '11_import_preview');
  });

  testWidgets('report', (tester) async {
    Lang.language = AppLanguage.bn;
    Lang.bnDigits = true;
    await boot(tester, home: const ReportScreen());
    await _shot(tester, '7_report');
    await tester.runAsync(() async {
      for (final group in [false, true]) {
        final r = ReportRenderer(
          ReportData(
            txns: state.allTransactions,
            categories: state.categoryById,
            rangeText: state.window.describe(),
            filterText: '',
            groupByCategory: group,
            loans: state.loans,
          ),
        );
        final bytes = await r.build();
        File('tool/screens/report_${group ? 'by_category' : 'by_date'}.pdf').writeAsBytesSync(bytes);
      }
    });
  });

  testWidgets('loans', (tester) async {
    Lang.language = AppLanguage.en;
    await boot(tester);
    await _shot(tester, '23_overview_with_loans');
    await tester.tap(find.text('Loans'));
    await _shot(tester, '24_loans');
    await tester.tap(find.byTooltip('Mark as paid').first);
    await _shot(tester, '25_loan_mark_paid');
    await tester.tap(find.text('No'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All'));
    await _shot(tester, '26_loans_all');
    await tester.tap(find.byTooltip('New loan'));
    await _shot(tester, '27_new_loan');
  });

  testWidgets('loans dark bangla', (tester) async {
    Lang.language = AppLanguage.bn;
    Lang.bnDigits = true;
    await boot(tester, mode: ThemeMode.dark);
    await tester.tap(find.text('দেনা-পাওনা'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('সব'));
    await _shot(tester, '28_loans_dark_bn');
  });

  /// Loans that are still ordinary entries of a "Lend" category.
  Future<TxCategory> lend(WidgetTester tester) async {
    late TxCategory c;
    await tester.runAsync(() async {
      final now = DateTime.now();
      c = await state.addCategory('Lend');
      for (final (type, taka, ago, note) in [
        (TxType.credit, 6000, 62, 'Nayeem, for the bike'),
        (TxType.debit, 6000, 31, 'Nayeem'),
        (TxType.debit, 1200, 25, 'Tanvir'),
        (TxType.credit, 4000, 20, 'Imran'),
        (TxType.debit, 4000, 6, 'returned'),
        (TxType.credit, 2500, 4, 'Rakib, phone bill'),
      ]) {
        await state.addTxn(
          Txn(
            type: type,
            amount: taka * 100,
            dateTime: DateTime(now.year, now.month, now.day - ago, 11),
            categoryId: c.id!,
            note: note,
            createdAt: now,
          ),
        );
      }
    });
    await tester.pumpAndSettle();
    return c;
  }

  testWidgets('move to loans', (tester) async {
    Lang.language = AppLanguage.en;
    await boot(tester, home: const CategoriesScreen());
    await lend(tester);
    await tester.scrollUntilVisible(find.text('Lend'), 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.text('Lend'));
    await _shot(tester, '40_category_actions');
    await tester.tap(find.text('Move to Loans'));
    await _shot(tester, '41_move_to_loans');
    await tester.tap(find.text('Tanvir'));
    await _shot(tester, '42_move_edit');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move 5 to Loans'));
    await _shot(tester, '43_move_confirm');
  });

  testWidgets('move to loans dark bangla', (tester) async {
    Lang.language = AppLanguage.bn;
    Lang.bnDigits = true;
    await boot(tester, home: const CategoriesScreen(), mode: ThemeMode.dark);
    final c = await lend(tester);
    tester
        .state<NavigatorState>(find.byType(Navigator).first)
        .push(MaterialPageRoute(builder: (_) => MoveToLoansScreen(category: c)));
    await _shot(tester, '44_move_dark_bn');
  });

  for (final bn in [false, true]) {
    testWidgets('trash and unsaved text ${bn ? 'bn' : 'en'}', (tester) async {
      Lang.language = bn ? AppLanguage.bn : AppLanguage.en;
      Lang.bnDigits = bn;
      final s = bn ? 'bn' : 'en';
      await boot(tester);
      await tester.runAsync(() async {
        await state.deleteLoan(state.loans.last.id!);
        await state.deleteTxns(state.allTransactions.skip(4).take(2).map((t) => t.id!));
        await state.deleteTxn(state.allTransactions.first.id!);
      });
      await tester.pumpAndSettle();
      final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
      nav.push(MaterialPageRoute<void>(builder: (_) => const TrashScreen()));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      }
      await _shot(tester, '27_trash_$s');
      nav.pop();
      await tester.pumpAndSettle();
      showEntrySheet(tester.element(find.byType(TabBarView)), type: TxType.debit);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '450+50');
      await tester.binding.handlePopRoute();
      await _shot(tester, '28_unsaved_$s');
    });
  }

  for (final bn in [false, true]) {
    testWidgets('search, filter, picker, menu, sync strip ${bn ? 'bn' : 'en'}', (tester) async {
      Lang.language = bn ? AppLanguage.bn : AppLanguage.en;
      Lang.bnDigits = bn;
      final s = bn ? 'bn' : 'en';
      await boot(tester);
      final sync = DriveSync.of(state);
      await tester.runAsync(sync.load);
      sync
        ..enabled = true
        ..last = DateTime.now();
      final menu = find.byIcon(Icons.more_horiz_rounded);
      await tester.tap(menu);
      await _shot(tester, '50_menu_$s');
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.filter_alt_outlined));
      await _shot(tester, '51_filter_$s');
      Navigator.pop(tester.element(find.byType(FilterSheet)));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.search_rounded));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'bajar');
      await _shot(tester, '52_search_$s');
      state.closeSearch();
      sync
        ..problem = SyncOutcome.needsSignIn
        ..lastError = tr('Google-এ আবার লগইন করতে হবে', 'Please sign in to Google again');
      state.focusCategory(state.findCategoryByName('Bajar')!.id!, TxType.debit);
      await _shot(tester, '53_strip_banner_$s');
      state.selection.value = {for (final t in state.allTransactions.take(3)) t.id!};
      await _shot(tester, '54_selected_$s');
      state.clearSelection();
      showEntrySheet(tester.element(find.byType(TabBarView)), existing: state.allTransactions.first);
      await tester.pumpAndSettle();
      await tester.drag(find.byType(SingleChildScrollView).last, const Offset(0, -900));
      await _shot(tester, '55_edit_$s');
      await tester.tap(find.byIcon(Icons.search_rounded).last);
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.expand_more_rounded).first);
      await _shot(tester, '56_picker_$s');
      Navigator.pop(tester.element(find.byIcon(Icons.expand_more_rounded).first));
      await tester.pumpAndSettle();
      Navigator.pop(tester.element(find.byType(EntrySheet)));
      await tester.pumpAndSettle();
      showLoanSheet(tester.element(find.byType(TabBarView)));
      await _shot(tester, '57_loan_names_$s');
    });
  }

  for (final bn in [false, true]) {
    testWidgets('balance on a date, drive page ${bn ? 'bn' : 'en'}', (tester) async {
      Lang.language = bn ? AppLanguage.bn : AppLanguage.en;
      Lang.bnDigits = bn;
      final s = bn ? 'bn' : 'en';
      await boot(tester);
      await tester.runAsync(() async {
        for (final (y, m, taka, type) in [
          (2024, 11, 60000, TxType.credit),
          (2025, 3, 21500, TxType.debit),
          (2025, 9, 85000, TxType.credit),
          (2026, 2, 47200, TxType.debit),
        ]) {
          await state.addTxn(
            Txn(
              type: type,
              amount: taka * 100,
              dateTime: DateTime(y, m, 5, 11),
              categoryId: state.findCategoryByName(type == TxType.credit ? 'Fiverr' : 'Bajar')!.id!,
              note: '',
              createdAt: DateTime(y, m, 5),
            ),
          );
        }
      });
      state.setPeriod(const PeriodSelection(PeriodKind.taxYear));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(PeriodKind.taxYear.label));
      await _shot(tester, '60_tax_year_$s');
      final ctx = tester.element(find.byType(TabBarView));
      showDatesSheet(ctx, PeriodSelection(PeriodKind.custom, customTo: DateTime(2026, 6, 30)));
      await _shot(tester, '61_dates_$s');
      Navigator.pop(ctx);
      await tester.pumpAndSettle();
      final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
      nav.push(MaterialPageRoute<void>(builder: (_) => const ReportScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tr('আয়কর বছর', 'Tax year')).last);
      await _shot(tester, '62_report_$s');
      await tester.runAsync(() async {
        final w = state.window;
        final r = ReportRenderer(
          ReportData(
            txns: state.visible,
            categories: state.categoryById,
            rangeText: w.describe(),
            filterText: '',
            groupByCategory: false,
            loans: state.loans,
            window: w,
            opening: state.opening,
          ),
        );
        File('tool/screens/report_tax_year_$s.pdf').writeAsBytesSync(await r.build());
      });
      nav.pop();
      nav.push(MaterialPageRoute<void>(builder: (_) => const DriveScreen()));
      await _shot(tester, '63_drive_off_$s');
      final sync = DriveSync.of(state), backup = DriveBackup.of(state);
      await tester.runAsync(() async {
        await sync.load();
        await backup.load();
      });
      sync
        ..enabled = true
        ..email = 'you@example.com'
        ..last = DateTime.now();
      backup.settings
        ..enabled = true
        ..last = DateTime.now().subtract(const Duration(days: 2));
      nav.pop();
      await tester.pumpAndSettle();
      nav.push(MaterialPageRoute<void>(builder: (_) => const DriveScreen()));
      await _shot(tester, '64_drive_on_$s');
      nav.pop();
      nav.push(MaterialPageRoute<void>(builder: (_) => const FilesScreen()));
      await _shot(tester, '65_files_$s');
    });
  }

  testWidgets('app lock', (tester) async {
    Lang.language = AppLanguage.en;
    await boot(tester, home: const SettingsScreen());
    final lock = AppLock.of(state.db);
    await tester.runAsync(() => lock.setPin('4821'));
    await tester.pumpWidget(HalalHisabApp(state: state, home: const SettingsScreen(), intro: false));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -500));
    await _shot(tester, '14_lock_settings');
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        home: LockScreen(lock: lock, onUnlocked: () {}),
      ),
    );
    await tester.tap(find.text('4'));
    await tester.tap(find.text('8'));
    await _shot(tester, '15_lock_screen');
    expect(find.byType(LockSettingsCard), findsNothing);
  });

  // ---------------- the Windows app (wide window) ----------------
  Future<void> bootDesktop(WidgetTester tester, {Widget? home, ThemeMode mode = ThemeMode.light}) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    tester.view.physicalSize = const Size(2480, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      state = await _demoState();
      await state.setThemeMode(mode);
    });
    await tester.pumpWidget(HalalHisabApp(state: state, home: home, intro: false));
    await tester.pumpAndSettle();
    await _precache(tester);
  }

  testWidgets('windows overview', (tester) async {
    Lang.language = AppLanguage.en;
    await bootDesktop(tester);
    await _shot(tester, '30_windows_overview');
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('windows loans', (tester) async {
    Lang.language = AppLanguage.en;
    await bootDesktop(tester);
    await tester.tap(find.text('Loans'));
    await _shot(tester, '36_windows_loans');
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('windows move to loans', (tester) async {
    Lang.language = AppLanguage.en;
    await bootDesktop(tester);
    final c = await lend(tester);
    tester
        .state<NavigatorState>(find.byType(Navigator).first)
        .push(MaterialPageRoute(builder: (_) => MoveToLoansScreen(category: c)));
    await _shot(tester, '37_windows_move_to_loans');
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('windows dark bangla', (tester) async {
    Lang.language = AppLanguage.bn;
    Lang.bnDigits = true;
    await bootDesktop(tester, mode: ThemeMode.dark);
    await _shot(tester, '31_windows_dark_bn');
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('windows tax year and first run', (tester) async {
    Lang.language = AppLanguage.en;
    await bootDesktop(tester);
    state.setPeriod(const PeriodSelection(PeriodKind.taxYear, taxYear: 2026));
    await _shot(tester, '38_windows_tax_year');
    await tester.runAsync(() async {
      await state.deleteTxns(state.allTransactions.map((t) => t.id!).toList());
      for (final l in [...state.loans]) {
        await state.deleteLoan(l.id!);
      }
    });
    state.setPeriod(const PeriodSelection(PeriodKind.all));
    await _shot(tester, '39_windows_first_run');
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('windows entry', (tester) async {
    Lang.language = AppLanguage.en;
    await bootDesktop(tester);
    await tester.tap(find.text('Add expense').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '450+50');
    await _shot(tester, '32_windows_entry');
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('windows sync screen', (tester) async {
    Lang.language = AppLanguage.en;
    await bootDesktop(tester, home: const DriveScreen());
    final sync = DriveSync.of(state);
    await tester.runAsync(() async {
      await sync.load();
      sync
        ..enabled = true
        ..email = 'you@example.com'
        ..last = DateTime.now().subtract(const Duration(minutes: 1));
      await DriveBackup.of(state).load();
      DriveBackup.of(state).settings
        ..enabled = true
        ..last = DateTime.now().subtract(const Duration(days: 2));
    });
    await tester.pumpWidget(HalalHisabApp(state: state, home: const DriveScreen(), intro: false));
    await _shot(tester, '33_windows_sync');
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('phone sync screen', (tester) async {
    Lang.language = AppLanguage.bn;
    Lang.bnDigits = true;
    await boot(tester, home: const DriveScreen());
    await _shot(tester, '34_phone_sync_bn');
  });

  testWidgets('windows backup', (tester) async {
    Lang.language = AppLanguage.en;
    await bootDesktop(tester, home: const FilesScreen());
    await _shot(tester, '35_windows_backup');
    debugDefaultTargetPlatformOverride = null;
  });
}
