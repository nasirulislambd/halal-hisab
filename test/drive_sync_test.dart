// Phone and computer syncing through a pretend Google Drive (in memory).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:halal_hisab/backup/drive_client.dart';
import 'package:halal_hisab/data/database.dart';
import 'package:halal_hisab/data/models.dart';
import 'package:halal_hisab/import_export/backup_service.dart';
import 'package:halal_hisab/loans/loan_drafts.dart';
import 'package:halal_hisab/state/app_state.dart';
import 'package:halal_hisab/sync/drive_sync.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// The files of one pretend Drive.
class FakeDrive {
  final files = <String, (String name, Uint8List content, int version)>{};
  var _next = 0;
  bool offline = false;
}

class FakeDriveClient extends DriveClient {
  FakeDriveClient(this.drive) : super('token');
  final FakeDrive drive;

  void _net() {
    if (drive.offline) throw DriveException(0, 'offline');
  }

  @override
  Future<String?> userEmail() async => 'me@example.com';

  @override
  Future<String> ensureFolder({String? knownId}) async => 'folder';

  @override
  Future<List<DriveFile>> findByName(String name) async {
    _net();
    return [
      for (final e in drive.files.entries)
        if (e.value.$1 == name)
          DriveFile(id: e.key, name: name, size: e.value.$2.length, created: null, version: '${e.value.$3}'),
    ];
  }

  @override
  Future<String?> version(String fileId) async {
    _net();
    final f = drive.files[fileId];
    return f == null ? null : '${f.$3}';
  }

  @override
  Future<Uint8List> download(String fileId) async {
    _net();
    return drive.files[fileId]!.$2;
  }

  @override
  Future<DriveFile> upload(String folderId, String name, List<int> content) async {
    _net();
    final id = 'f${drive._next++}';
    drive.files[id] = (name, Uint8List.fromList(content), 1);
    return DriveFile(id: id, name: name, size: content.length, created: null, version: '1');
  }

  @override
  Future<String> replaceContent(String fileId, List<int> content) async {
    _net();
    final f = drive.files[fileId]!;
    drive.files[fileId] = (f.$1, Uint8List.fromList(content), f.$3 + 1);
    return '${f.$3 + 1}';
  }

  @override
  Future<void> delete(String fileId) async => drive.files.remove(fileId);
}

void main() {
  late Directory dir;
  late FakeDrive drive;

  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('hh_sync');
    await databaseFactory.setDatabasesPath(dir.path);
    drive = FakeDrive();
    DriveSync.timers = false;
    DriveSync.authOverride = ({required bool interactive}) async => DriveAuthResult(DriveAuthStatus.ok, token: 'token');
    DriveSync.clientOverride = (_) => FakeDriveClient(drive);
  });

  tearDown(() => dir.delete(recursive: true));

  Future<AppState> device(String name) async {
    final s = AppState(await AppDatabase.open(fileName: '$name.db'));
    await s.load();
    await DriveSync.of(s).load();
    return s;
  }

  Txn entry(int catId, int amount, {String note = ''}) => Txn(
    type: TxType.debit,
    amount: amount,
    dateTime: DateTime(2026, 12, 1, 10),
    categoryId: catId,
    note: note,
    createdAt: DateTime(2026, 12, 1, 10),
  );

  String summary(AppState s) =>
      (s.allTransactions.map((t) => '${s.categoryName(t.categoryId)}:${t.amount}:${t.note}').toList()..sort()).join(
        ', ',
      );

  test('phone data reaches a new computer, then changes go both ways', () async {
    final phone = await device('phone');
    final food = await phone.addCategory('Food');
    final rent = await phone.addCategory('Rent');
    await phone.addTxn(entry(food.id!, 500, note: 'rice'));
    final rentTxn = await phone.addTxn(entry(rent.id!, 9000));

    // Phone turns sync on first: the file is made in Drive.
    var (o, _, _) = await DriveSync.of(phone).enable();
    expect(o, SyncOutcome.done);
    expect(drive.files, hasLength(1));
    expect(drive.files.values.first.$1, DriveClient.syncFileName);

    // A fresh computer turns it on: no question, it gets everything.
    final pc = await device('pc');
    (o, _, _) = await DriveSync.of(pc).enable();
    expect(o, SyncOutcome.done);
    expect(summary(pc), summary(phone));
    expect(pc.categories.map((c) => c.name), unorderedEquals(['Food', 'Rent']));

    // The computer edits one, deletes one, adds one with a new category.
    final pcRice = pc.allTransactions.firstWhere((t) => t.note == 'rice');
    await pc.updateTxn(pcRice.copyWith(amount: 650));
    await pc.deleteTxn(pc.allTransactions.firstWhere((t) => t.amount == 9000).id!);
    final travel = await pc.addCategory('Travel');
    await pc.addTxn(entry(travel.id!, 1200, note: 'bus'));
    expect(DriveSync.of(pc).dirty, isTrue);
    expect(await DriveSync.of(pc).syncNow(), SyncOutcome.done);
    expect(DriveSync.of(pc).dirty, isFalse);

    // The phone picks it all up.
    expect(await DriveSync.of(phone).check(), SyncOutcome.done);
    expect(summary(phone), 'Food:650:rice, Travel:1200:bus');
    expect(phone.allTransactions.any((t) => t.id == rentTxn.id), isFalse);

    // Nothing new: nothing to do on either side.
    expect(await DriveSync.of(phone).check(), SyncOutcome.unchanged);
    expect(await DriveSync.of(pc).check(), SyncOutcome.unchanged);
  });

  test('changes made offline on both devices are combined; the same entry keeps the later edit', () async {
    final phone = await device('phone');
    final food = await phone.addCategory('Food');
    final shared = await phone.addTxn(entry(food.id!, 100, note: 'tea'));
    await DriveSync.of(phone).enable();
    final pc = await device('pc');
    await DriveSync.of(pc).enable();

    drive.offline = true;
    // phone: adds one and edits "tea"
    await phone.addTxn(entry(food.id!, 300, note: 'from phone'));
    await phone.updateTxn(shared.copyWith(note: 'tea (phone)'));
    expect(await DriveSync.of(phone).syncNow(), SyncOutcome.offline);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    // computer: adds one and edits "tea" later; a new "food" category made separately
    final pcFood2 = await pc.addCategory('Snacks');
    await pc.addTxn(entry(pcFood2.id!, 40, note: 'from pc'));
    final pcTea = pc.allTransactions.firstWhere((t) => t.note == 'tea');
    await pc.updateTxn(pcTea.copyWith(note: 'tea (pc)'));
    drive.offline = false;

    await DriveSync.of(phone).syncNow();
    await DriveSync.of(pc).syncNow();
    await DriveSync.of(phone).syncNow();

    expect(summary(phone), summary(pc));
    expect(summary(phone), 'Food:100:tea (pc), Food:300:from phone, Snacks:40:from pc');
  });

  test('turning sync on where both sides already have data asks first', () async {
    final phone = await device('phone');
    final a = await phone.addCategory('Food');
    await phone.addTxn(entry(a.id!, 100));
    await DriveSync.of(phone).enable();

    final pc = await device('pc');
    final b = await pc.addCategory('Food');
    await pc.addTxn(entry(b.id!, 999, note: 'typed on pc'));
    var (o, _, counts) = await DriveSync.of(pc).enable();
    expect(o, SyncOutcome.needsChoice);
    expect(counts, (here: 1, there: 1, same: 0));
    expect(DriveSync.of(pc).enabled, isFalse);

    // "Use Drive's data": the computer's own entry goes, the phone is not touched.
    (o, _, _) = await DriveSync.of(pc).enable(choice: FirstSyncChoice.useDrive);
    expect(o, SyncOutcome.done);
    expect(summary(pc), 'Food:100:');
    await DriveSync.of(phone).syncNow();
    expect(summary(phone), 'Food:100:');
  });

  test('"Combine both" keeps both and makes the two same-name categories one', () async {
    final phone = await device('phone');
    final a = await phone.addCategory('Food');
    await phone.addTxn(entry(a.id!, 100));
    await DriveSync.of(phone).enable();

    final pc = await device('pc');
    final b = await pc.addCategory('food');
    await pc.addTxn(entry(b.id!, 999));
    final (o, _, _) = await DriveSync.of(pc).enable(choice: FirstSyncChoice.combine);
    expect(o, SyncOutcome.done);
    await DriveSync.of(phone).syncNow();
    expect(phone.categories, hasLength(1));
    expect(pc.categories, hasLength(1));
    expect(phone.allTransactions.map((t) => t.amount), unorderedEquals([100, 999]));
    expect(summary(pc), summary(phone));
  });

  test('undo after a delete brings the same entry back on the other device too', () async {
    final phone = await device('phone');
    final a = await phone.addCategory('Food');
    final t = await phone.addTxn(entry(a.id!, 100));
    await DriveSync.of(phone).enable();
    final pc = await device('pc');
    await DriveSync.of(pc).enable();

    final removed = await phone.deleteTxns([t.id!]);
    await DriveSync.of(phone).syncNow();
    await DriveSync.of(pc).syncNow();
    expect(pc.allTransactions, isEmpty);

    await Future<void>.delayed(const Duration(milliseconds: 5));
    await phone.restoreTxns(removed);
    await DriveSync.of(phone).syncNow();
    await DriveSync.of(pc).syncNow();
    expect(pc.allTransactions.single.uid, t.uid);
  });

  test('merging categories and "Replace all data" reach the other device', () async {
    final phone = await device('phone');
    final bajar = await phone.addCategory('Bajar');
    final groceries = await phone.addCategory('Groceries');
    await phone.addTxn(entry(bajar.id!, 100));
    await DriveSync.of(phone).enable();
    final pc = await device('pc');
    await DriveSync.of(pc).enable();

    // the computer adds to Bajar while the phone merges Bajar into Groceries
    final pcBajar = pc.categories.firstWhere((c) => c.name == 'Bajar');
    await pc.addTxn(entry(pcBajar.id!, 55));
    await phone.mergeCategory(bajar.id!, groceries.id!);
    await DriveSync.of(phone).syncNow();
    await DriveSync.of(pc).syncNow();
    await DriveSync.of(phone).syncNow();
    expect(summary(pc), 'Groceries:100:, Groceries:55:');
    expect(summary(phone), summary(pc));

    // everything deleted on the phone (before a restore) is deleted on the computer too
    await phone.db.deleteAll();
    await phone.reload();
    await DriveSync.of(phone).syncNow();
    await DriveSync.of(pc).syncNow();
    expect(pc.allTransactions, isEmpty);
    expect(pc.categories, isEmpty);
  });

  group('entries moved into Loans', () {
    late AppState phone;
    late AppState pc;

    /// Moves the whole "Lend" category, as the page does.
    Future<LoanMove> move(AppState s, {bool split = false}) async {
      final id = s.categories.firstWhere((c) => c.name == 'Lend').id!;
      final d = LoanDrafts(s.entriesOf(id), categoryName: (t) => s.categoryName(t.categoryId));
      if (split) {
        for (final x in d.list.where((x) => x.back != null).toList()) {
          d.split(x);
        }
      }
      return (await s.moveToLoans([for (final x in d.list) ...x.entries], [for (final x in d.list) x.toLoan()]))!;
    }

    Future<void> sync() async {
      for (final s in [phone, pc, phone, pc]) {
        await DriveSync.of(s).syncNow();
      }
    }

    String view(AppState s) => ([
      for (final t in s.allTransactions) 'txn ${t.note} ${t.signedAmount}',
      for (final l in s.loans) 'loan ${l.name} ${l.signedAmount} ${l.paid}',
    ]..sort()).join(', ');

    /// Both devices have: Karim 5,000 taken and paid back, Sohel 2,000 given, Food 100.
    setUp(() async {
      phone = await device('phone');
      pc = await device('pc');
      final lend = await phone.addCategory('Lend');
      final food = await phone.addCategory('Food');
      Future<void> add(TxCategory c, TxType type, int amount, int month, String note) => phone.addTxn(
        Txn(
          type: type,
          amount: amount,
          dateTime: DateTime(2026, month, 1, 10),
          categoryId: c.id!,
          note: note,
          createdAt: DateTime(2026, month, 1, 10),
        ),
      );
      await add(lend, TxType.credit, 5000, 1, 'Karim');
      await add(lend, TxType.debit, 5000, 2, 'Karim');
      await add(lend, TxType.debit, 2000, 3, 'Sohel');
      await add(food, TxType.debit, 100, 4, 'Rice');
      await DriveSync.of(phone).enable();
      await DriveSync.of(pc).enable();
      await sync();
      expect(pc.allTransactions, hasLength(4));
      expect(pc.balance, -2100);
    });

    const moved = 'loan Karim 5000 true, loan Sohel -2000 false, txn Rice -100';

    test('the move and its undo reach the other device', () async {
      final m = await move(phone);
      await sync();
      expect(view(phone), moved);
      expect(view(pc), moved);
      expect(pc.balance, -2100);
      await phone.undoMoveToLoans(m);
      await sync();
      expect(phone.allTransactions, hasLength(4));
      expect(view(pc), view(phone));
      expect(pc.loans, isEmpty);
      expect(pc.balance, -2100);
    });

    test('moved on both devices before they sync: one loan each, not two', () async {
      await move(phone);
      await move(pc);
      await sync();
      expect(view(phone), moved);
      expect(view(pc), moved);
    });

    test('moved on both, on one of them with the repayment split off: the balance is still right', () async {
      await move(phone);
      await move(pc, split: true);
      await sync();
      expect(view(phone), view(pc));
      expect(phone.balance, -2100);
      expect(pc.balance, -2100);
      expect(phone.allTransactions, hasLength(1));
    });

    test('an entry edited on the other device meanwhile does not count twice', () async {
      await move(phone);
      final t = pc.allTransactions.firstWhere((t) => t.note == 'Sohel');
      await pc.updateTxn(t.copyWith(note: 'Sohel Rana'));
      await sync();
      expect(view(phone), moved);
      expect(view(pc), moved);
      expect(pc.balance, -2100);
    });

    test('a new entry in the category on the other device stays an entry', () async {
      await move(phone);
      final lend = pc.categories.firstWhere((c) => c.name == 'Lend');
      await pc.addTxn(entry(lend.id!, 300, note: 'Rafiq'));
      await sync();
      expect(view(phone), 'loan Karim 5000 true, loan Sohel -2000 false, txn Rafiq -300, txn Rice -100');
      expect(view(pc), view(phone));
    });
  });

  test('loans reach the other device: new, paid, edited, deleted and undone', () async {
    String loans(AppState s) => ([
      for (final l in s.loans) '${l.side.name}:${l.name}:${l.amount}:${l.paidAt?.month ?? '-'}',
    ]..sort()).join(', ');
    Loan loan(LoanSide side, String name, int amount) => Loan(
      side: side,
      name: name,
      amount: amount,
      date: DateTime(2026, 1, 10, 12),
      createdAt: DateTime(2026, 1, 10, 12),
    );
    final phone = await device('phone');
    final food = await phone.addCategory('Food');
    await phone.addTxn(entry(food.id!, 500));
    await DriveSync.of(phone).enable();
    final pc = await device('pc');
    await DriveSync.of(pc).enable();

    final karim = await phone.addLoan(loan(LoanSide.taken, 'Karim', 5000));
    await phone.addLoan(loan(LoanSide.given, 'Sohel', 2000));
    expect(DriveSync.of(phone).dirty, isTrue);
    await DriveSync.of(phone).syncNow();
    await DriveSync.of(pc).check();
    expect(loans(pc), 'given:Sohel:2000:-, taken:Karim:5000:-');
    expect(pc.balance, phone.balance);

    // ticked on the computer, a third one added on the phone at the same time
    await pc.setLoanPaid(pc.loans.firstWhere((l) => l.name == 'Karim'), DateTime(2026, 3, 5, 12));
    await phone.addLoan(loan(LoanSide.taken, 'Rafiq', 300));
    await DriveSync.of(pc).syncNow();
    await DriveSync.of(phone).syncNow();
    await DriveSync.of(pc).syncNow();
    expect(loans(phone), 'given:Sohel:2000:-, taken:Karim:5000:3, taken:Rafiq:300:-');
    expect(loans(pc), loans(phone));
    expect(pc.balance, phone.balance);

    // the tick taken off again reaches the other side too (null must win over the old date)
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await phone.setLoanPaid(phone.loans.firstWhere((l) => l.name == 'Karim'), null);
    await DriveSync.of(phone).syncNow();
    await DriveSync.of(pc).syncNow();
    expect(pc.loans.firstWhere((l) => l.name == 'Karim').paid, isFalse);

    final gone = await phone.deleteLoan(karim.id!);
    await DriveSync.of(phone).syncNow();
    await DriveSync.of(pc).syncNow();
    expect(pc.loans.map((l) => l.name), isNot(contains('Karim')));
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await phone.restoreLoan(gone!);
    await DriveSync.of(phone).syncNow();
    await DriveSync.of(pc).syncNow();
    expect(loans(pc), loans(phone));
    expect(pc.loans, hasLength(3));

    // "Use Drive's data" on a third device with loans of its own
    final tablet = await device('tablet');
    await tablet.addLoan(loan(LoanSide.taken, 'Mine', 1));
    expect((await DriveSync.of(tablet).enable()).$1, SyncOutcome.needsChoice);
    await DriveSync.of(tablet).enable(choice: FirstSyncChoice.useDrive);
    expect(loans(tablet), loans(phone));
    expect(await DriveSync.of(phone).check(), SyncOutcome.unchanged);
  });

  test('a database from before sync gets uids, and deletes leave tombstones', () async {
    final old = await databaseFactory.openDatabase(
      p.join(dir.path, 'halal_hisab.db'),
      options: OpenDatabaseOptions(
        version: 4,
        onCreate: (db, _) async {
          await db.execute(
            'CREATE TABLE categories(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, '
            'color INTEGER, archived INTEGER NOT NULL DEFAULT 0, parent_id INTEGER)',
          );
          await db.execute(
            'CREATE TABLE transactions(id INTEGER PRIMARY KEY AUTOINCREMENT, type INTEGER NOT NULL, '
            'amount INTEGER NOT NULL, date_time INTEGER NOT NULL, category_id INTEGER NOT NULL, '
            "note TEXT NOT NULL DEFAULT '', source TEXT NOT NULL DEFAULT 'manual', created_at INTEGER NOT NULL)",
          );
          await db.execute('CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT)');
          await db.insert('categories', {'name': 'Food', 'color': 1});
          for (var i = 0; i < 3; i++) {
            await db.insert('transactions', {
              'type': 0,
              'amount': 100 + i,
              'date_time': 0,
              'category_id': 1,
              'created_at': 77,
            });
          }
        },
      ),
    );
    await old.close();

    final db = await AppDatabase.open();
    final snap = await db.exportSnapshot();
    expect(snap.cats, hasLength(1));
    expect(snap.txns, hasLength(3));
    expect(snap.txns.values.map((t) => t.upd).toSet(), {77});
    expect(snap.txns.keys.toSet(), hasLength(3), reason: 'every row has its own uid');
    final txns = await db.transactions();
    await db.deleteTxn(txns.first.id!);
    final after = await db.exportSnapshot();
    expect(after.txns[txns.first.uid]!.del, isTrue);
    expect(jsonDecode(after.encode())['transactions'], hasLength(3));
    await db.db.close();
  });

  group('trash and sync', () {
    late AppState phone, pc;

    setUp(() async {
      phone = await device('phone');
      final food = await phone.addCategory('Food');
      for (var i = 1; i <= 3; i++) {
        await phone.addTxn(entry(food.id!, i * 100, note: 'n$i'));
      }
      await DriveSync.of(phone).enable();
      pc = await device('pc');
      await DriveSync.of(pc).enable();
    });

    Future<void> both() async {
      await DriveSync.of(phone).syncNow();
      await DriveSync.of(pc).syncNow();
      await DriveSync.of(phone).syncNow();
    }

    test('deleted on the phone, restored on the computer: back on both', () async {
      final all = summary(phone);
      await phone.deleteTxn(phone.allTransactions.first.id!);
      await both();
      expect(summary(pc), summary(phone));
      expect(pc.allTransactions, hasLength(2));
      // each device has it in its own trash; the file in Drive carries no trash
      expect(await pc.db.trash(), hasLength(1));
      expect(utf8.decode(drive.files.values.single.$2), isNot(contains('trash')));

      await pc.restoreFromTrash(await pc.db.trash());
      await DriveSync.of(pc).syncNow();
      await both();
      expect(summary(phone), all);
      expect(summary(pc), all);
      expect(await phone.db.trash(), isEmpty, reason: 'it is not deleted any more');
    });

    test('a category deleted together with its last entry comes back everywhere', () async {
      final all = summary(phone);
      await phone.deleteTxns(phone.allTransactions.map((t) => t.id!));
      expect(await phone.deleteCategory(phone.categories.single.id!), isTrue);
      await both();
      expect((pc.allTransactions.length, pc.categories.length), (0, 0));
      await phone.restoreFromTrash(await phone.db.trash());
      await both();
      expect((summary(phone), summary(pc)), (all, all));
      expect(pc.categories, hasLength(1));
    });

    test('"Replace all" and its undo reach the other device', () async {
      final all = summary(phone);
      final svc = BackupService(phone);
      final r = await svc.apply(
        svc.parse('b.json', '{"app":"halal_hisab","categories":[],"loans":[],"transactions":[]}'),
        ImportMode.replace,
      );
      await both();
      expect(pc.allTransactions, isEmpty);
      await svc.undoImport(r.source);
      await both();
      expect((summary(phone), summary(pc)), (all, all));
      expect(await pc.db.trash(), isEmpty);
    });

    test('a loan deleted on one device, restored on the other', () async {
      await phone.addLoan(
        Loan(
          side: LoanSide.taken,
          name: 'Karim',
          amount: 5000,
          date: DateTime(2026, 1, 10, 12),
          createdAt: DateTime(2026, 1, 10),
        ),
      );
      await both();
      await phone.deleteLoan(phone.loans.single.id!);
      await both();
      expect(pc.loans, isEmpty);
      await pc.restoreFromTrash(await pc.db.trash());
      await DriveSync.of(pc).syncNow();
      await both();
      expect((phone.loans.single.name, pc.loans.single.name), ('Karim', 'Karim'));
    });

    test('moving into Loans, or undoing that, puts nothing in the other trash', () async {
      final t = phone.allTransactions.first;
      final m = await phone.moveToLoans(
        [t],
        [
          LoanDrafts([t], categoryName: (_) => 'Food').list.single.toLoan(),
        ],
      );
      await both();
      expect(await pc.db.trash(), isEmpty);
      await phone.undoMoveToLoans(m!);
      await both();
      expect(await pc.db.trash(), isEmpty);
      expect(summary(pc), summary(phone));
    });
  });
}
