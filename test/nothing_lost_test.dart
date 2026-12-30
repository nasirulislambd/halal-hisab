// Nothing disappears by accident: the trash, "Undo this import" after "Replace all", and merging
// a backup from before entries were moved into Loans.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:halal_hisab/data/database.dart';
import 'package:halal_hisab/data/models.dart';
import 'package:halal_hisab/import_export/backup_service.dart';
import 'package:halal_hisab/loans/loan_drafts.dart';
import 'package:halal_hisab/state/app_state.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory dir;

  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('hh_lost');
    await databaseFactory.setDatabasesPath(dir.path);
  });

  tearDown(() => dir.delete(recursive: true));

  Future<AppState> device([String name = 'a']) async {
    final s = AppState(await AppDatabase.open(fileName: '$name.db'));
    await s.load();
    return s;
  }

  Future<Txn> add(AppState s, String cat, int taka, {bool income = false, DateTime? at, String note = ''}) async =>
      s.addTxn(
        Txn(
          type: income ? TxType.credit : TxType.debit,
          amount: taka * 100,
          dateTime: at ?? DateTime(2026, 5, 10, 9, 30),
          categoryId: (await s.addCategory(cat)).id!,
          note: note,
          createdAt: DateTime(2026, 5, 10),
        ),
      );

  /// Everything a person would see, without the ids of this device.
  String books(AppState s) => (([
    for (final t in s.allTransactions)
      '${t.type.name} ${t.amount} ${t.dateTime} ${s.categoryName(t.categoryId)} ${t.note} ${t.uid}',
    for (final l in s.loans) '${l.side.name} ${l.name} ${l.amount} ${l.date} ${l.paidAt} ${l.note} ${l.uid}',
    for (final c in s.categories) 'cat ${s.categoryLabel(c)} ${c.color}',
  ])..sort()).join('\n');

  /// A backup as versions before this one made it: transactions without uids.
  String withoutUids(String json) {
    final j = jsonDecode(json) as Map<String, dynamic>;
    for (final t in j['transactions'] as List) {
      (t as Map).remove('uid');
    }
    return jsonEncode(j);
  }

  group('trash', () {
    test('a deleted entry can be restored later, also when its category is gone', () async {
      final s = await device();
      final t = await add(s, 'Transport › Rickshaw', 60, note: 'to the shop');
      await add(s, 'Food', 100);
      final before = books(s);
      await s.deleteTxn(t.id!);
      final sub = s.findCategoryByName('Transport › Rickshaw')!;
      expect(await s.deleteCategory(sub.id!), isTrue);
      expect(await s.deleteCategory(s.findCategoryByName('Transport')!.id!), isTrue);

      final item = (await s.db.trash()).single;
      expect(
        (item.title, item.amount, item.note, item.signedAmount),
        ('Transport › Rickshaw', 6000, 'to the shop', -6000),
      );
      expect(await s.restoreFromTrash([item]), 1);
      expect(books(s), before);
      expect(await s.db.trash(), isEmpty);
      // restoring the same thing again adds nothing
      expect(await s.restoreFromTrash([item]), 0);
      expect(books(s), before);
      await s.db.db.close();
    });

    test('Undo right after a delete also takes it out of the trash', () async {
      final s = await device();
      final t = await add(s, 'Food', 100);
      final gone = (await s.deleteTxn(t.id!))!;
      expect(await s.db.trash(), hasLength(1));
      await s.restoreTxn(gone);
      expect(await s.db.trash(), isEmpty);
      await s.db.db.close();
    });

    test('a category that was merged away: the entry comes back in the one it went into', () async {
      final s = await device();
      final t = await add(s, 'Bazar', 100);
      await add(s, 'Groceries', 50);
      await s.deleteTxn(t.id!);
      await s.mergeCategory(s.findCategoryByName('Bazar')!.id!, s.findCategoryByName('Groceries')!.id!);
      await s.restoreFromTrash(await s.db.trash());
      expect(s.categories.map((c) => c.name), ['Groceries']);
      expect(s.totalDebit, 15000);
      await s.db.db.close();
    });

    test('loans too, with the day they were paid', () async {
      final s = await device();
      final l = await s.addLoan(
        Loan(
          side: LoanSide.taken,
          name: 'Karim',
          amount: 500000,
          date: DateTime(2026, 1, 10, 12),
          paidAt: DateTime(2026, 3, 5, 12),
          note: 'laptop',
          createdAt: DateTime(2026, 1, 10),
        ),
      );
      final before = books(s);
      await s.deleteLoan(l.id!);
      expect(s.loans, isEmpty);
      final item = (await s.db.trash()).single;
      expect((item.isLoan, item.title), (true, 'Karim'));
      await s.restoreFromTrash([item]);
      expect(books(s), before);
      await s.db.db.close();
    });

    test('goes by itself after 30 days, and at once with "Empty"', () async {
      final s = await device();
      final a = await add(s, 'Food', 100), b = await add(s, 'Food', 200);
      await s.deleteTxn(a.id!);
      await s.db.db.update('trash', {
        'deleted_at': DateTime.now().subtract(const Duration(days: 31)).millisecondsSinceEpoch,
      });
      await s.deleteTxn(b.id!);
      await s.db.db.close();
      final again = await device();
      expect((await again.db.trash()).map((i) => i.amount), [20000]);
      await again.db.emptyTrash();
      expect(await again.db.trash(), isEmpty);
      await again.db.db.close();
    });

    test('entries moved into Loans are not in the trash (they are still in the books)', () async {
      final s = await device();
      final t = await add(s, 'Lend', 500, note: 'Karim');
      final d = LoanDrafts([t], categoryName: (_) => 'Lend').list.single;
      await s.moveToLoans([t], [d.toLoan()]);
      expect(await s.db.trash(), isEmpty);
      await s.db.db.close();
    });

    test('a version 6 database keeps everything when it is opened', () async {
      final s = await device();
      await add(s, 'Food', 100);
      final before = books(s);
      await s.db.db.execute('DROP TABLE trash');
      await s.db.db.setVersion(6);
      await s.db.db.close();
      final again = await device();
      expect(books(again), before);
      expect(await again.db.trash(), isEmpty);
      await again.db.db.close();
    });
  });

  group('"Replace all"', () {
    Future<AppState> full() async {
      final s = await device();
      await add(s, 'Food', 100);
      await add(s, 'Transport › Rickshaw', 60);
      await add(s, 'Salary', 50000, income: true);
      await s.addCategory('Unused');
      await s.addLoan(
        Loan(
          side: LoanSide.given,
          name: 'Sohel',
          amount: 200000,
          date: DateTime(2026, 2, 1, 12),
          createdAt: DateTime(2026, 2, 1),
        ),
      );
      return s;
    }

    test('"Undo this import" brings back exactly what was there', () async {
      final s = await full();
      final before = books(s), balance = s.balance;
      final other = await device('other');
      await add(other, 'Food', 999);
      await add(other, 'Transport › Bus', 20);
      await add(other, 'Books', 300);
      final svc = BackupService(s);
      final r = await svc.apply(svc.parse('b.json', BackupService(other).exportJson()), ImportMode.replace);
      expect(s.allTransactions, hasLength(3));
      expect(s.loans, isEmpty);
      expect(books(s), isNot(before));

      final u = await svc.undoImport(r.source);
      expect((u.removed, u.restored), (3, 4));
      expect(books(s), before);
      expect(s.balance, balance);
      expect(await s.db.trash(), isEmpty);
      await s.db.db.close();
      await other.db.db.close();
    });

    test('also when the backup is of the same entries, and later from the trash', () async {
      final s = await full();
      final svc = BackupService(s);
      final old = svc.exportJson();
      final extra = await add(s, 'Food', 77); // since the backup
      final before = books(s);
      final r = await svc.apply(svc.parse('b.json', old), ImportMode.replace);
      expect(s.allTransactions, hasLength(3));
      // typed in after the restore, in a category the old data has too
      await add(s, 'Food', 5);
      await s.undoReplace(r.source);
      expect(s.allTransactions.map((t) => t.amount), containsAll([7700, 500]));
      await s.deleteTxn(s.allTransactions.firstWhere((t) => t.amount == 500).id!);
      expect(books(s), before);
      expect(s.allTransactions.any((t) => t.uid == extra.uid), isTrue);
      await s.db.db.close();
    });

    test('twice in a row: each undo goes one step back', () async {
      final s = await full();
      final svc = BackupService(s);
      final file = svc.exportJson();
      await add(s, 'Food', 1);
      final one = books(s);
      final r1 = await svc.apply(svc.parse('b.json', file), ImportMode.replace);
      await Future<void>.delayed(const Duration(milliseconds: 3));
      final two = books(s);
      final r2 = await svc.apply(svc.parse('b.json', file), ImportMode.replace);
      await svc.undoImport(r2.source);
      expect(books(s), two);
      await svc.undoImport(r1.source);
      expect(books(s), one);
      await s.db.db.close();
    });

    test('a file that breaks half way leaves everything as it was', () async {
      final s = await full();
      final before = books(s);
      final svc = BackupService(s);
      // two loans that want the same row: the second cannot be written
      final bad = Loan(
        id: 7,
        side: LoanSide.taken,
        name: 'x',
        amount: 1,
        date: DateTime(2026),
        createdAt: DateTime(2026),
      );
      await expectLater(
        svc.apply(ImportBundle(rows: const [], loans: [bad, bad], isBackup: true), ImportMode.replace),
        throwsA(anything),
      );
      expect(books(s), before);
      await s.db.db.close();
    });
  });

  group('merging a backup from before "Move to Loans"', () {
    for (final uids in [true, false]) {
      test(uids ? 'with uids' : 'made by an older version (no uids)', () async {
        final s = await device();
        final taken = await add(
          s,
          'Lend',
          5000,
          income: true,
          note: 'Karim, for the laptop',
          at: DateTime(2026, 1, 10, 18),
        );
        final back = await add(s, 'Lend', 5000, note: 'Karim', at: DateTime(2026, 3, 5, 9));
        final given = await add(s, 'Lend', 700, at: DateTime(2026, 4, 1, 20));
        await add(s, 'Food', 100);
        final svc = BackupService(s);
        final old = uids ? svc.exportJson() : withoutUids(svc.exportJson());
        final balance = s.balance;

        final drafts = LoanDrafts([taken, back, given], categoryName: (_) => 'Lend');
        for (final d in [...drafts.list]) {
          if (d.entry.uid == taken.uid && d.back == null) {
            drafts.join(d, drafts.list.firstWhere((x) => x.entry.uid == back.uid));
          }
        }
        expect(drafts.list, hasLength(2));
        await s.moveToLoans([taken, back, given], [for (final d in drafts.list) d.toLoan()]);
        expect(s.balance, balance);

        final bundle = svc.parse('b.json', old);
        expect(svc.countDuplicates(bundle), 4);
        final r = await svc.apply(bundle, ImportMode.merge);
        expect((r.added, r.skipped), (0, 4));
        expect(s.balance, balance);
        await s.db.db.close();
      });
    }

    test('an entry that only looks alike is still added', () async {
      final s = await device();
      final t = await add(s, 'Lend', 500, note: 'Karim', at: DateTime(2026, 1, 10, 18));
      await s.moveToLoans(
        [t],
        [
          LoanDrafts([t], categoryName: (_) => 'Lend').list.single.toLoan(),
        ],
      );
      final other = await device('other');
      await add(other, 'Food', 500, note: 'dinner', at: DateTime(2026, 1, 10, 21));
      final svc = BackupService(s);
      final r = await svc.apply(svc.parse('b.json', withoutUids(BackupService(other).exportJson())), ImportMode.merge);
      expect(r.added, 1);
      await s.db.db.close();
      await other.db.db.close();
    });

    test('the other way round: a newer backup with the loans, into a device that still has the entries', () async {
      final a = await device();
      final t = await add(a, 'Lend', 500, note: 'Karim');
      final b = await device('b');
      final svcB = BackupService(b);
      await svcB.apply(svcB.parse('b.json', BackupService(a).exportJson()), ImportMode.merge);
      await a.moveToLoans(
        [t],
        [
          LoanDrafts([t], categoryName: (_) => 'Lend').list.single.toLoan(),
        ],
      );
      final before = books(b);
      final r = await svcB.apply(svcB.parse('b2.json', BackupService(a).exportJson()), ImportMode.merge);
      expect((b.allTransactions.length, b.loans.length, b.balance), (0, 1, a.balance));
      await svcB.undoImport(r.source);
      expect(books(b), before);
      await a.db.db.close();
      await b.db.db.close();
    });
  });

  test('a backup keeps the uids, and entries edited since are not added a second time', () async {
    final s = await device();
    final t = await add(s, 'Food', 100);
    await add(s, 'Tea', 10);
    await add(s, 'Tea', 10); // the same twice is real
    final svc = BackupService(s);
    final file = svc.exportJson();
    await s.updateTxn(t.copyWith(amount: 12000));
    var r = await svc.apply(svc.parse('b.json', file), ImportMode.merge);
    expect(r.added, 0);
    expect(s.totalDebit, 14000);

    final b = await device('b');
    final svcB = BackupService(b);
    r = await svcB.apply(svcB.parse('b.json', file), ImportMode.merge);
    expect(r.added, 3);
    expect({for (final x in b.allTransactions) x.uid}, {for (final x in s.allTransactions) x.uid});
    r = await svcB.apply(svcB.parse('old.json', withoutUids(file)), ImportMode.merge);
    expect(r.added, 0);
    await s.db.db.close();
    await b.db.db.close();
  });
}
