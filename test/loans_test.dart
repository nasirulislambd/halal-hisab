// Loans: the database upgrade, the balance, and backup / restore.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halal_hisab/data/database.dart';
import 'package:halal_hisab/data/models.dart';
import 'package:halal_hisab/filters/filter_criteria.dart';
import 'package:halal_hisab/filters/period.dart';
import 'package:halal_hisab/import_export/backup_service.dart';
import 'package:halal_hisab/import_export/table_import.dart';
import 'package:halal_hisab/report/report_renderer.dart';
import 'package:halal_hisab/report/report_xlsx.dart';
import 'package:halal_hisab/state/app_state.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;

  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('hh_loans');
    await databaseFactory.setDatabasesPath(dir.path);
    // "Replace all" keeps a safety copy in the app's own folder.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => dir.path,
    );
  });

  tearDown(() => dir.delete(recursive: true));

  Future<AppState> device([String name = 'a']) async {
    final s = AppState(await AppDatabase.open(fileName: '$name.db'));
    await s.load();
    return s;
  }

  Loan loan(LoanSide side, String name, int taka, DateTime date, {DateTime? paid, String note = ''}) => Loan(
    side: side,
    name: name,
    amount: taka * 100,
    date: date,
    paidAt: paid,
    note: note,
    createdAt: DateTime(2026, 12, 30, 9),
  );

  /// 10,000 income and 4,000 expense in January 2026.
  Future<void> addTxns(AppState s) async {
    final c = await s.addCategory('Food');
    for (final (type, taka) in [(TxType.credit, 10000), (TxType.debit, 4000)]) {
      await s.addTxn(
        Txn(
          type: type,
          amount: taka * 100,
          dateTime: DateTime(2026, 1, 5, 10),
          categoryId: c.id!,
          createdAt: DateTime(2026, 1, 5, 10),
        ),
      );
    }
  }

  void period(AppState s, DateTime from, DateTime to) =>
      s.setPeriod(PeriodSelection(PeriodKind.custom, customFrom: from, customTo: to));

  test('upgrading from the version before loans keeps every entry as it was', () async {
    // Exactly the tables of version 5, with data and a tombstone.
    final old = await databaseFactory.openDatabase(
      p.join(dir.path, 'halal_hisab.db'),
      options: OpenDatabaseOptions(
        version: 5,
        onCreate: (db, _) async {
          await db.execute(
            'CREATE TABLE categories(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, color INTEGER, '
            'archived INTEGER NOT NULL DEFAULT 0, parent_id INTEGER, uid TEXT, updated_at INTEGER NOT NULL DEFAULT 0)',
          );
          await db.execute(
            'CREATE TABLE transactions(id INTEGER PRIMARY KEY AUTOINCREMENT, type INTEGER NOT NULL, '
            'amount INTEGER NOT NULL, date_time INTEGER NOT NULL, category_id INTEGER NOT NULL, '
            "note TEXT NOT NULL DEFAULT '', source TEXT NOT NULL DEFAULT 'manual', created_at INTEGER NOT NULL, "
            'uid TEXT, updated_at INTEGER NOT NULL DEFAULT 0)',
          );
          await db.execute('CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT)');
          await db.execute(
            'CREATE TABLE tombstones(uid TEXT PRIMARY KEY, kind TEXT NOT NULL, deleted_at INTEGER NOT NULL, '
            'merged_into TEXT, data TEXT)',
          );
          await db.insert('categories', {'name': 'Lend', 'color': 1, 'uid': 'c1', 'updated_at': 5});
          await db.insert('transactions', {
            'type': 1,
            'amount': 500000,
            'date_time': 1000,
            'category_id': 1,
            'note': 'Karim',
            'created_at': 1000,
            'uid': 't1',
            'updated_at': 7,
          });
          await db.insert('tombstones', {'uid': 't0', 'kind': 'txn', 'deleted_at': 3});
          await db.insert('meta', {'key': 'lang', 'value': 'bn'});
        },
      ),
    );
    final before = {
      for (final t in ['categories', 'transactions', 'tombstones', 'meta']) t: await old.query(t),
    };
    await old.close();

    final db = await AppDatabase.open();
    for (final t in before.keys) {
      expect(await db.db.query(t), before[t], reason: t);
    }
    expect(await db.loans(), isEmpty);
    // and a loan can be saved in the upgraded database
    final saved = await db.insertLoans([loan(LoanSide.taken, 'Rahim', 100, DateTime(2026, 1, 1))]);
    expect((await db.loans()).single.uid, saved.single.uid);
    await db.db.close();
  });

  test('a taken loan raises the balance until it is paid back; a given one lowers it', () async {
    final s = await device();
    await addTxns(s);
    expect(s.balance, 600000);

    final taken = await s.addLoan(loan(LoanSide.taken, 'Karim', 5000, DateTime(2026, 1, 10, 12)));
    expect(s.balance, 1100000);
    final given = await s.addLoan(loan(LoanSide.given, 'Sohel', 2000, DateTime(2026, 2, 1, 12)));
    expect(s.balance, 900000);
    expect((s.unpaidTotal(LoanSide.taken), s.unpaidTotal(LoanSide.given)), (500000, 200000));
    // never income or expense
    expect((s.totalCredit, s.totalDebit), (1000000, 400000));

    await s.setLoanPaid(taken, DateTime(2026, 3, 5, 12));
    expect(s.balance, 400000);
    await s.setLoanPaid(given, DateTime(2026, 3, 6, 12));
    expect(s.balance, 600000);
    expect((s.unpaidTotal(LoanSide.taken), s.unpaidTotal(LoanSide.given)), (0, 0));
    expect(s.loans, hasLength(2), reason: 'paid loans stay');

    // the tick taken off again
    await s.setLoanPaid(s.loans.firstWhere((l) => l.name == 'Karim'), null);
    expect(s.balance, 1100000);

    // everything is still there after a restart
    final again = AppState(s.db);
    await again.load();
    expect(again.balance, 1100000);
    expect(again.loans.firstWhere((l) => l.name == 'Sohel').paidAt, DateTime(2026, 3, 6, 12));
    await s.db.db.close();
  });

  test('in a period a loan counts on its own day and on the day it was paid', () async {
    final s = await device();
    await addTxns(s);
    await s.addLoan(loan(LoanSide.taken, 'Karim', 5000, DateTime(2026, 6, 10, 12), paid: DateTime(2026, 7, 5, 12)));

    period(s, DateTime(2026, 6, 1), DateTime(2026, 6, 30));
    expect((s.balance, s.loanBalance), (500000, 500000));
    period(s, DateTime(2026, 7, 1), DateTime(2026, 7, 31));
    expect(s.balance, -500000);
    period(s, DateTime(2026, 6, 1), DateTime(2026, 7, 31));
    expect(s.balance, 0);
    period(s, DateTime(2026, 8, 1), DateTime(2026, 8, 31));
    expect(s.balance, 0);
    // from the start to 30 June: the loan was still there on that day
    period(s, DateTime(2000), DateTime(2026, 6, 30));
    expect(s.balance, 1100000);

    // A filter on dates only is a period too; one on category or note shows matching entries only.
    s.setPeriod(const PeriodSelection(PeriodKind.all));
    s.setFilter(FilterCriteria(useDate: true, to: DateTime(2026, 6, 30)));
    expect(s.balance, 1100000);
    s.setFilter(const FilterCriteria(useNote: true, note: 'x'));
    expect(s.balance, 0);
    s.setFilter(const FilterCriteria(useType: true, type: TypeFilter.debit));
    expect(s.balance, -400000);
    await s.db.db.close();
  });

  test('delete and undo', () async {
    final s = await device();
    final l = await s.addLoan(loan(LoanSide.taken, 'Karim', 5000, DateTime(2026, 1, 10)));
    final gone = await s.deleteLoan(l.id!);
    expect(s.loans, isEmpty);
    expect((await s.db.exportSnapshot()).loans[l.uid]!.del, isTrue);
    await s.restoreLoan(gone!);
    expect((s.loans.single.id, s.loans.single.uid), (l.id, l.uid));
    expect((await s.db.exportSnapshot()).loans[l.uid]!.del, isFalse);
    await s.db.db.close();
  });

  group('backup', () {
    test('loans go into the backup file and come back on a new phone', () async {
      final a = await device();
      await addTxns(a);
      await a.addLoan(
        loan(LoanSide.taken, 'Karim', 5000, DateTime(2026, 1, 10, 12), paid: DateTime(2026, 3, 5, 12), note: 'laptop'),
      );
      await a.addLoan(loan(LoanSide.given, 'সোহেল', 2000, DateTime(2026, 2, 1, 12)));
      final file = BackupService(a).exportJson();

      for (final mode in ImportMode.values) {
        final b = await device('new_${mode.name}');
        final svc = BackupService(b);
        final r = await svc.apply(svc.parse('b.json', file), mode);
        expect((r.added, r.addedLoans, r.skippedLoans), (2, 2, 0));
        String text(AppState s) => [
          for (final l in s.loans)
            '${l.uid} ${l.side} ${l.name} ${l.amount} ${l.date} ${l.note} ${l.paidAt} ${l.createdAt}',
        ].join('\n');
        expect(text(b), text(a));
        expect(b.balance, a.balance);

        // the same file again changes nothing
        final again = await svc.apply(svc.parse('b.json', file), ImportMode.merge);
        expect((again.added, again.addedLoans, again.skippedLoans), (0, 0, 2));

        // "Undo this import" takes both away
        expect((await svc.undoImport(r.source)).removed, 4);
        expect(b.loans, isEmpty);
        await b.db.db.close();
      }
      await a.db.db.close();
    });

    test('merging an older backup does not undo a tick made since', () async {
      final s = await device();
      final l = await s.addLoan(loan(LoanSide.taken, 'Karim', 5000, DateTime(2026, 1, 10, 12)));
      final svc = BackupService(s);
      final file = svc.exportJson();
      await s.setLoanPaid(l, DateTime(2026, 3, 5, 12));
      await svc.apply(svc.parse('b.json', file), ImportMode.merge);
      expect(s.loans.single.paidAt, DateTime(2026, 3, 5, 12));
      await s.db.db.close();
    });

    test('"Replace all" with a file that cannot hold loans leaves the loans alone', () async {
      final s = await device();
      await addTxns(s);
      await s.addLoan(loan(LoanSide.taken, 'Karim', 5000, DateTime(2026, 1, 10, 12)));
      final svc = BackupService(s);
      final before = jsonDecode(svc.exportJson()) as Map<String, dynamic>..remove('loans');
      await svc.apply(svc.parse('old.json', jsonEncode(before)), ImportMode.replace);
      expect((s.allTransactions.length, s.loans.length), (2, 1));
      await svc.apply(svc.parse('x.csv', svc.exportCsv()), ImportMode.replace);
      expect((s.allTransactions.length, s.loans.length), (2, 1));

      // a new backup with an empty list of loans does replace them
      await svc.apply(svc.parse('new.json', jsonEncode({...before, 'loans': <Object>[]})), ImportMode.replace);
      expect(s.loans, isEmpty);
      await s.db.db.close();
    });

    test('a backup with only loans can be restored', () async {
      final a = await device();
      await a.addLoan(loan(LoanSide.taken, 'Karim', 5000, DateTime(2026, 1, 10, 12)));
      final b = await device('b');
      final svc = BackupService(b);
      final bundle = svc.parse('b.json', BackupService(a).exportJson());
      expect(bundle.isEmpty, isFalse);
      expect((await svc.apply(bundle, ImportMode.merge)).addedLoans, 1);
      await a.db.db.close();
      await b.db.db.close();
    });
  });

  group('report', () {
    ReportData report(AppState s, DateWindow w) => ReportData(
      txns: s.allTransactions.where((t) => w.contains(t.dateTime)).toList(),
      categories: s.categoryById,
      labels: s.categoryLabels,
      rangeText: 'x',
      filterText: '',
      groupByCategory: false,
      loans: s.loans,
      window: w,
    );

    test('a report up to 30 June shows what was unpaid on that day', () async {
      final s = await device();
      await addTxns(s);
      await s.addLoan(loan(LoanSide.taken, 'Karim', 5000, DateTime(2026, 6, 10, 12), paid: DateTime(2026, 7, 5, 12)));
      await s.addLoan(loan(LoanSide.given, 'Sohel', 2000, DateTime(2026, 5, 1, 12), paid: DateTime(2026, 6, 1, 12)));
      await s.addLoan(loan(LoanSide.taken, 'Later', 900, DateTime(2026, 8, 1, 12)));

      final june = report(s, DateWindow(null, DateTime(2026, 7, 1)));
      expect(june.loans.map((l) => l.name), ['Sohel', 'Karim']);
      expect(june.unpaidAtEnd(LoanSide.taken), 500000);
      expect(june.unpaidAtEnd(LoanSide.given), 0);
      expect(june.balance, 1100000);
      period(s, DateTime(2000), DateTime(2026, 6, 30));
      expect(june.balance, s.balance, reason: 'the report and the Overview agree');

      // A loan over before the period is not in it.
      final july = report(s, DateWindow(DateTime(2026, 7, 1), DateTime(2026, 8, 1)));
      expect(july.loans.map((l) => l.name), ['Karim']);
      expect(july.balance, -500000);

      // Excel: the first sheet is still the plain transactions table that can be imported back.
      final bytes = buildReportXlsx(june);
      final table = readTable('r.xlsx', bytes);
      expect(table.rows.first, ['Date', 'Time', 'Type', 'Category', 'Note', 'Amount']);
      expect(applyMapping(table, guessMapping(table)).bundle.rows, hasLength(2));
      await s.db.db.close();
    });

    testWidgets('the PDF is made with and without loans', (tester) async {
      await tester.runAsync(() async {
        final s = await device();
        expect(await ReportRenderer(report(s, const DateWindow(null, null))).build(), isNotEmpty);
        for (var i = 0; i < 60; i++) {
          await s.addLoan(loan(LoanSide.values[i % 2], 'Name $i', 100 + i, DateTime(2026, 1, 1 + i, 12)));
        }
        final r = ReportRenderer(report(s, const DateWindow(null, null)));
        expect(await r.build(), isNotEmpty);
        expect(r.pageCount, 2);
        await s.db.db.close();
      });
    });
  });
}
