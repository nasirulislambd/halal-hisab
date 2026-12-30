// The balance on a day (tax year, custom dates, loans, reports), and the one Google Drive page.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halal_hisab/app.dart';
import 'package:halal_hisab/backup/drive_backup.dart';
import 'package:halal_hisab/backup/drive_client.dart';
import 'package:halal_hisab/backup/drive_screen.dart';
import 'package:halal_hisab/data/database.dart';
import 'package:halal_hisab/data/models.dart';
import 'package:halal_hisab/filters/filter_criteria.dart';
import 'package:halal_hisab/filters/period.dart';
import 'package:halal_hisab/filters/period_bar.dart';
import 'package:halal_hisab/import_export/backup_service.dart';
import 'package:halal_hisab/l10n/lang.dart';
import 'package:halal_hisab/report/report_renderer.dart';
import 'package:halal_hisab/report/report_xlsx.dart';
import 'package:halal_hisab/state/app_state.dart';
import 'package:halal_hisab/sync/drive_sync.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'drive_sync_test.dart' show FakeDrive, FakeDriveClient;

/// Sync and backups in the same Drive folder, like the real one
class _Client extends FakeDriveClient {
  _Client(super.drive);
  @override
  Future<List<DriveFile>> list(String folderId) async => [
    for (final e in drive.files.entries)
      DriveFile(id: e.key, name: e.value.$1, size: e.value.$2.length, created: DateTime(2026, 12, 20, 9)),
  ];
}

void main() {
  late AppState state;
  late Directory dir;
  late TxCategory work, food;

  Future<AppState> device(String name) async {
    final s = AppState(await AppDatabase.open(fileName: '$name.db'));
    await s.load();
    return s;
  }

  Future<void> add(int taka, DateTime on, {TxCategory? cat, AppState? to}) => (to ?? state).addTxn(
    Txn(
      type: taka > 0 ? TxType.credit : TxType.debit,
      amount: taka.abs() * 100,
      dateTime: on,
      categoryId: (cat ?? (taka > 0 ? work : food)).id!,
      note: '',
      createdAt: on,
    ),
  );

  Future<void> open({bool entries = true}) async {
    Lang.language = AppLanguage.en;
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('hh_bal');
    await databaseFactory.setDatabasesPath(dir.path);
    state = await device('main');
    if (!entries) return;
    work = await state.addCategory('Work');
    food = await state.addCategory('Food');
    await add(60000, DateTime(2024, 11, 5));
    await add(-21500, DateTime(2025, 6, 30, 23, 59)); // the last minute of 2024-25
    await add(85000, DateTime(2025, 7, 1)); // the first moment of 2025-26
    await add(-47200, DateTime(2026, 2, 5));
    await add(1000, DateTime(2026, 9, 5));
  }

  group('balance on a day', () {
    setUp(open);
    tearDown(() async {
      await state.db.db.close();
      await dir.delete(recursive: true);
    });

    test('the tax year is July to June, and opens on the last one that is over', () {
      const p = PeriodSelection(PeriodKind.taxYear);
      expect(p.window(DateTime(2026, 6, 30, 23)).describe(), '01/07/2024 – 30/06/2025');
      expect(p.window(DateTime(2026, 7, 1)).describe(), '01/07/2025 – 30/06/2026');
      expect(p.window(DateTime(2027, 1, 2)).describe(), '01/07/2025 – 30/06/2026');
      expect(const PeriodSelection(PeriodKind.taxYear, taxYear: 2023).window().describe(), '01/07/2023 – 30/06/2024');
    });

    test('start + in this period = the balance on the last day', () {
      state.setPeriod(const PeriodSelection(PeriodKind.taxYear, taxYear: 2025));
      expect(state.opening, 3850000);
      expect(state.balance, 3780000);
      expect(state.balanceBefore(state.window.end), 7630000);
      state.setPeriod(const PeriodSelection(PeriodKind.taxYear, taxYear: 2024));
      expect(state.opening, 0);
      expect(state.balance, 3850000);
      // from the very beginning up to a day
      state.setPeriod(PeriodSelection(PeriodKind.custom, customTo: DateTime(2025, 6, 30)));
      expect(state.opening, 0);
      expect(state.balance, 3850000);
      state.setPeriod(const PeriodSelection(PeriodKind.all));
      expect(state.opening, isNull);
      expect(state.balance, 7730000);
    });

    test('every period adds up, with loans that are open, paid in it or paid later', () async {
      Loan loan(LoanSide side, int amount, DateTime on, [DateTime? paid]) =>
          Loan(side: side, name: 'K', amount: amount * 100, date: on, paidAt: paid, createdAt: on);
      await state.addLoan(loan(LoanSide.taken, 5000, DateTime(2025, 5, 1), DateTime(2026, 3, 1)));
      await state.addLoan(loan(LoanSide.given, 700, DateTime(2026, 6, 30), DateTime(2026, 7, 1)));
      await state.addLoan(loan(LoanSide.taken, 40, DateTime(2024, 1, 1)));
      expect(state.balanceBefore(DateTime(2025, 7)), (38500 + 5000 + 40) * 100);
      expect(state.balanceBefore(DateTime(2026, 7)), (76300 + 40 - 700) * 100);
      expect(state.balanceBefore(null), (77300 + 40) * 100);
      for (final p in [
        for (var y = 2022; y < 2027; y++) PeriodSelection(PeriodKind.taxYear, taxYear: y),
        for (final k in PeriodKind.values)
          if (k != PeriodKind.all) PeriodSelection(k),
        PeriodSelection(PeriodKind.custom, customFrom: DateTime(2025, 6, 30), customTo: DateTime(2025, 7, 1)),
      ]) {
        state.setPeriod(p);
        expect(state.opening! + state.balance, state.balanceBefore(state.window.end), reason: '${p.kind} ${p.taxYear}');
      }
    });

    test('with a filter or a search there is no balance of a day', () {
      state.setPeriod(const PeriodSelection(PeriodKind.taxYear));
      state.setFilter(FilterCriteria(categoryIds: {food.id!}));
      expect(state.opening, isNull);
    });
  });

  // ------------------------------------------------------------------ the pages

  Future<void> show(WidgetTester tester, {Size size = const Size(390, 844), double text = 1}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(HalalHisabApp(state: state));
    await tester.pumpAndSettle(const Duration(seconds: 1));
  }

  Future<void> until(WidgetTester tester, bool Function() ok) async {
    for (var i = 0; i < 100 && !ok(); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(ok(), isTrue);
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// Lets reads that are still under way end first.
  Future<void> done(WidgetTester tester) => tester.runAsync(() async {
    await Future<void>.delayed(const Duration(milliseconds: 200));
    await state.db.db.close();
  });

  for (final (name, size, text) in [
    ('phone', const Size(390, 844), 1.0),
    ('small phone, large letters', const Size(320, 568), 1.6),
    ('computer', const Size(1240, 800), 1.0),
  ]) {
    testWidgets('tax year, arrows and custom dates ($name)', (tester) async {
      await tester.runAsync(open);
      await show(tester, size: size, text: text);
      await tester.ensureVisible(find.text('Tax year'));
      await tester.tap(find.text('Tax year'));
      await tester.pumpAndSettle();
      state.setPeriod(const PeriodSelection(PeriodKind.taxYear, taxYear: 2025));
      await tester.pumpAndSettle();
      expect(find.text('Balance on 30 June 2026'), findsOneWidget);
      expect(find.text('At the start (1 July 2025)'), findsOneWidget);
      expect(find.text('In this period'), findsWidgets);
      expect(find.text('+76,300 ৳'), findsOneWidget);
      await tester.tap(find.byTooltip('Year before'));
      await tester.pumpAndSettle();
      expect(find.text('Balance on 30 June 2025'), findsOneWidget);
      await tester.tap(find.byTooltip('Next year'));
      await tester.pumpAndSettle();
      expect(state.period.taxYear, 2025);
      final sheet = showDatesSheet(
        tester.element(find.text('Tax year')),
        PeriodSelection(PeriodKind.custom, customTo: DateTime(2026, 6, 30)),
      );
      await tester.pumpAndSettle();
      expect(find.text('The very beginning'), findsOneWidget);
      expect(find.text('76,300 ৳'), findsOneWidget);
      await tester.ensureVisible(find.text('Show'));
      await tester.tap(find.text('Show'));
      await tester.pumpAndSettle();
      expect((await sheet)!.window().describe(), 'Start – 30/06/2026');
      expect(tester.takeException(), isNull);
      await done(tester);
    });
  }

  group('Google Drive page', () {
    late FakeDrive drive;

    Future<void> openPage(WidgetTester tester, {bool entries = true, Size? size, double text = 1}) async {
      drive = FakeDrive();
      DriveSync.timers = false;
      Future<DriveAuthResult> auth({required bool interactive}) async =>
          DriveAuthResult(DriveAuthStatus.ok, token: 'token');

      DriveSync.authOverride = auth;
      DriveBackup.authOverride = auth;
      DriveSync.clientOverride = (_) => _Client(drive);
      DriveBackup.clientOverride = (_) => _Client(drive);
      addTearDown(() {
        DriveSync.authOverride = DriveBackup.authOverride = null;
        DriveSync.clientOverride = DriveBackup.clientOverride = null;
      });
      await tester.runAsync(() => open(entries: entries));
      await show(tester, size: size ?? const Size(390, 844), text: text);
      final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
      nav.push(MaterialPageRoute<void>(builder: (_) => const DriveScreen()));
      await tester.pumpAndSettle();
    }

    int backups() => drive.files.values.where((f) => f.$1.startsWith(DriveBackup.filePrefix)).length;
    int syncFiles() => drive.files.length - backups();

    testWidgets('one button turns on both; each has its switch', (tester) async {
      await openPage(tester);
      final sync = DriveSync.of(state), backup = DriveBackup.of(state);
      expect(find.text('Automatic backup'), findsNothing);
      await tester.tap(find.text('Turn on with Google'));
      await until(tester, () => sync.enabled && backup.settings.enabled && !backup.busy && backups() == 1);
      expect(syncFiles(), 1);
      await until(tester, () => find.text('Everything is synced').evaluate().isNotEmpty);
      await tester.pump(const Duration(seconds: 1));

      await tester.tap(find.byType(Switch).first);
      await until(tester, () => !sync.enabled);
      expect(backup.settings.enabled, isTrue);
      expect(find.text('Sync now'), findsNothing);
      expect(find.text('Automatic backup is on'), findsOneWidget);
      await until(tester, () => tester.widget<Switch>(find.byType(Switch).first).onChanged != null);
      await tester.tap(find.byType(Switch).first);
      await until(tester, () => sync.enabled && !sync.busy);
      await until(tester, () => tester.widget<Switch>(find.byType(Switch).last).onChanged != null);
      await tester.tap(find.byType(Switch).last);
      await until(tester, () => !backup.settings.enabled);
      expect(find.text('Back up now'), findsNothing);
      expect(backups(), 1, reason: 'what is in Drive stays');
      expect(find.text('Restore an old backup'), findsOneWidget);
      await done(tester);
    });

    testWidgets('both sides have entries: closing the question turns nothing on', (tester) async {
      await openPage(tester);
      await tester.runAsync(() async {
        final other = await device('other');
        final c = await other.addCategory('Other');
        await add(5, DateTime(2026, 1, 1), cat: c, to: other);
        await DriveSync.of(other).enable();
        await other.db.db.close();
      });
      expect(syncFiles(), 1);
      final before = drive.files.values.single.$3;
      await tester.tap(find.text('Turn on with Google'));
      await until(tester, () => find.byType(AlertDialog).evaluate().isNotEmpty);
      await tester.tap(find.text('Cancel'));
      await tester.pump(const Duration(milliseconds: 500));
      await until(tester, () => find.byType(LinearProgressIndicator).evaluate().isEmpty);
      expect(DriveSync.of(state).enabled, isFalse);
      expect(DriveBackup.of(state).settings.enabled, isFalse);
      expect(drive.files.values.single.$3, before);
      expect(find.text('Turn on with Google'), findsOneWidget);
      await done(tester);
    });

    testWidgets('a new, empty phone is offered the old backups and never writes over them', (tester) async {
      await openPage(tester, entries: false);
      late Uint8List old;
      await tester.runAsync(() async {
        final o = await device('old');
        final c = await o.addCategory('Shop');
        await add(300, DateTime(2026, 1, 1), cat: c, to: o);
        old = utf8.encode(BackupService(o).exportJson());
        await o.db.db.close();
      });
      drive.files['b1'] = ('${DriveBackup.filePrefix}2026-12-20.json', old, 1);
      await tester.tap(find.text('Turn on with Google'));
      await until(tester, () => find.textContaining('There are backups in Drive').evaluate().isNotEmpty);
      expect(backups(), 1);
      expect(drive.files['b1']!.$2, old);
      await tester.tap(find.textContaining('20 December 2026'));
      await until(tester, () => find.textContaining('Merge').evaluate().isNotEmpty);
      await tester.tap(find.textContaining('Merge').last);
      await until(tester, () => state.allTransactions.length == 1);
      await done(tester);
    });

    testWidgets('a sync that failed says so; everything fits with large letters', (tester) async {
      await openPage(tester, size: const Size(320, 568), text: 1.6);
      final sync = DriveSync.of(state);
      await tester.runAsync(sync.load);
      sync
        ..enabled = true
        ..last = DateTime(2026, 12, 30, 21, 4)
        ..lastError = 'No internet connection'
        ..email = 'someone.with.a.long.address@example.com';
      state.setPeriod(state.period);
      final nav = tester.state<NavigatorState>(find.byType(Navigator).first)..pop();
      await tester.pumpAndSettle();
      nav.push(MaterialPageRoute<void>(builder: (_) => const DriveScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Not synced'), findsOneWidget);
      expect(find.textContaining('No internet connection'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await done(tester);
    });
  });

  test('the report has the balance at the start and on the last day', () async {
    await open();
    state.setPeriod(const PeriodSelection(PeriodKind.taxYear, taxYear: 2025));
    final d = ReportData(
      txns: state.visible,
      categories: state.categoryById,
      rangeText: '',
      filterText: '',
      groupByCategory: false,
      loans: state.loans,
      window: state.window,
      opening: state.opening,
    );
    expect(d.opening, 3850000);
    expect(d.closing, 7630000);
    expect(d.openingLabel, 'At the start (1 July 2025)');
    expect(d.closingLabel, 'Balance on 30 June 2026');
    final sheets = [
      for (final f in ZipDecoder().decodeBytes(buildReportXlsx(d)).files)
        if (f.isFile) utf8.decode(f.content as List<int>, allowMalformed: true),
    ];
    final sum = sheets.firstWhere((x) => x.contains('Balance on 30 June 2026'));
    for (final v in ['At the start (1 July 2025)', '>38500', '>37800', '>76300']) {
      expect(sum, contains(v));
    }
    await state.db.db.close();
    await dir.delete(recursive: true);
  });
}
