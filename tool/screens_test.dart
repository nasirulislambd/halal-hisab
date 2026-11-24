// স্ক্রিনশট তৈরির টেস্ট (নমুনা ডাটা দিয়ে, কোনো ব্যক্তিগত ডাটা নয়)।
// চালাতে: flutter test tool/screens_test.dart --update-goldens
// ছবি তৈরি হয় tool/screens/ ফোল্ডারে। CI-তে এটা চলে না।
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halal_hisab/app.dart';
import 'package:halal_hisab/data/database.dart';
import 'package:halal_hisab/data/models.dart';
import 'package:halal_hisab/entry/entry_sheet.dart';
import 'package:halal_hisab/l10n/lang.dart';
import 'package:halal_hisab/report/report_renderer.dart';
import 'package:halal_hisab/report/report_screen.dart';
import 'package:halal_hisab/settings/settings_screen.dart';
import 'package:halal_hisab/state/app_state.dart';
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
  final cats = {for (final c in state.categories) c.name: c.id!};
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
  return state;
}

Future<void> _shot(WidgetTester tester, String name) async {
  await tester.pumpAndSettle(const Duration(milliseconds: 400));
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
    await tester.pumpWidget(HalalHisabApp(state: state, home: home));
    await tester.pumpAndSettle();
  }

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
          ),
        );
        final bytes = await r.build();
        File('tool/screens/report_${group ? 'by_category' : 'by_date'}.pdf').writeAsBytesSync(bytes);
      }
    });
  });
}
