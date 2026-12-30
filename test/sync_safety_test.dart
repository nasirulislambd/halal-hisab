// Things that go wrong between devices: clocks, cut-off uploads, wrong accounts, the first sync with
// the same entries on both, and many random changes in a random order.
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:halal_hisab/backup/drive_client.dart';
import 'package:halal_hisab/data/database.dart';
import 'package:halal_hisab/data/models.dart';
import 'package:halal_hisab/import_export/backup_service.dart';
import 'package:halal_hisab/state/app_state.dart';
import 'package:halal_hisab/sync/drive_sync.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'drive_sync_test.dart' show FakeDrive, FakeDriveClient;

class _Client extends FakeDriveClient {
  _Client(super.drive, this.onUpload, this.who);
  final void Function()? onUpload;
  final String who;
  @override
  Future<String?> userEmail() async => who;
  @override
  Future<String> replaceContent(String fileId, List<int> content) {
    onUpload?.call();
    return super.replaceContent(fileId, content);
  }
}

/// More with: flutter test --dart-define=SEEDS=500 test/sync_safety_test.dart
const _seeds = int.fromEnvironment('SEEDS', defaultValue: 25);

void main() {
  late Directory dir;
  late FakeDrive drive;
  late String account;
  void Function()? onUpload;

  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('hh_safe');
    await databaseFactory.setDatabasesPath(dir.path);
    drive = FakeDrive();
    account = 'me@example.com';
    onUpload = null;
    DriveSync.timers = false;
    DriveSync.authOverride = ({required bool interactive}) async => DriveAuthResult(DriveAuthStatus.ok, token: 'token');
    DriveSync.clientOverride = (_) => _Client(drive, onUpload, account);
  });

  tearDown(() => dir.delete(recursive: true));

  Future<AppState> device(String name) async {
    final s = AppState(await AppDatabase.open(fileName: '$name.db'));
    await s.load();
    await DriveSync.of(s).load();
    return s;
  }

  Txn entry(int catId, int amount, {String note = '', TxType type = TxType.debit, int day = 1}) => Txn(
    type: type,
    amount: amount,
    dateTime: DateTime(2026, 12, day, 10),
    categoryId: catId,
    note: note,
    createdAt: DateTime(2026, 12, day, 10),
  );

  Loan loan(String name, int amount, {LoanSide side = LoanSide.taken, DateTime? paid, List<String> from = const []}) =>
      Loan(
        side: side,
        paidAt: paid,
        from: from,
        name: name,
        amount: amount,
        date: DateTime(2026, 12, 1, 10),
        createdAt: DateTime(2026, 12, 1, 10),
      );

  String view(AppState s) => ([
    for (final t in s.allTransactions) '${s.categoryName(t.categoryId)}:${t.type.name}:${t.amount}:${t.note}',
    for (final l in s.loans) 'loan:${l.side.name}:${l.name}:${l.amount}:${l.paid}',
  ]..sort()).join(', ');

  Future<void> sync(List<AppState> all, {int rounds = 2}) async {
    for (var i = 0; i < rounds; i++) {
      for (final s in all) {
        await DriveSync.of(s).syncNow();
      }
    }
  }

  test('a merge never undoes an edit or a delete made on the other device', () async {
    final phone = await device('phone'), pc = await device('pc');
    await phone.addCategory('Food');
    final old = await phone.addCategory('Old');
    for (final (a, n) in [(100, 'keep'), (200, 'edit'), (300, 'delete')]) {
      await phone.addTxn(entry(old.id!, a, note: n));
    }
    for (final s in [phone, pc]) {
      await DriveSync.of(s).enable();
    }
    Txn on(AppState s, String note) => s.allTransactions.firstWhere((t) => t.note == note);
    await phone.updateTxn(on(phone, 'edit').copyWith(amount: 250));
    await phone.deleteTxn(on(phone, 'delete').id!);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    // the computer has not seen these yet
    await pc.mergeCategory(pc.findCategoryByName('Old')!.id!, pc.findCategoryByName('Food')!.id!);
    await sync([pc, phone]);
    for (final s in [phone, pc]) {
      expect(view(s), 'Food:debit:100:keep, Food:debit:250:edit');
    }
    expect(phone.findCategoryByName('Old'), isNull);
  });

  /// The old backup restored on both devices, before sync was ever on.
  Future<(AppState, AppState)> sameBackup({String Function(String)? change}) async {
    final old = await device('old');
    final food = await old.addCategory('Food');
    await old.addTxn(entry(food.id!, 100, note: 'tea'));
    await old.addTxn(entry(food.id!, 100, note: 'tea')); // two equal ones, really bought twice
    await old.addTxn(entry(food.id!, 900, note: 'rice'));
    await old.addLoan(loan('Karim', 5000));
    var file = BackupService(old).exportJson();
    if (change != null) file = change(file);
    final out = <AppState>[];
    for (final n in ['phone', 'pc']) {
      final s = await device(n);
      final svc = BackupService(s);
      await svc.apply(svc.parse('b.json', file), ImportMode.replace);
      out.add(s);
    }
    return (out[0], out[1]);
  }

  String noUids(String json) {
    final j = jsonDecode(json) as Map;
    for (final l in [j['transactions'], j['loans']]) {
      for (final x in l as List) {
        (x as Map).remove('uid');
      }
    }
    return jsonEncode(j);
  }

  group('the first sync', () {
    test('the same new backup on both: no question, nothing doubles', () async {
      final (phone, pc) = await sameBackup();
      final before = view(phone);
      expect((await DriveSync.of(phone).enable()).$1, SyncOutcome.done);
      expect((await DriveSync.of(pc).enable()).$1, SyncOutcome.done);
      await sync([phone, pc]);
      expect((view(phone), view(pc)), (before, before));
    });

    test('the same old backup (without ids) on both: it asks, and keeps one of each', () async {
      final (phone, pc) = await sameBackup(change: noUids);
      final before = view(phone);
      final food = pc.categories.single.id!;
      await pc.addTxn(entry(food, 100, note: 'tea')); // a third one, only here
      await DriveSync.of(phone).enable();
      final (o, _, n) = await DriveSync.of(pc).enable();
      expect(o, SyncOutcome.needsChoice);
      expect(n, (here: 5, there: 4, same: 4));
      expect((await DriveSync.of(pc).enable(choice: FirstSyncChoice.combine)).$1, SyncOutcome.done);
      await sync([phone, pc]);
      expect(view(phone), view(pc));
      expect(phone.allTransactions, hasLength(4));
      expect(phone.allTransactions.where((t) => t.note == 'tea'), hasLength(3));
      expect(phone.loans, hasLength(1));
      expect(phone.categories, hasLength(1));
      expect(before, isNot(view(phone)));
    });

    test('"keep every one" really keeps all', () async {
      final (phone, pc) = await sameBackup(change: noUids);
      await DriveSync.of(phone).enable();
      await DriveSync.of(pc).enable(choice: FirstSyncChoice.keepAll);
      await sync([phone, pc]);
      expect((phone.allTransactions.length, phone.loans.length), (6, 2));
      expect(view(phone), view(pc));
    });

    test('moved into Loans on one, still transactions on the other', () async {
      for (final phoneFirst in [true, false]) {
        drive.files.clear();
        final phone = await device('p$phoneFirst'), pc = await device('c$phoneFirst');
        for (final s in [phone, pc]) {
          final lend = await s.addCategory('Lend');
          await s.addTxn(entry(lend.id!, 700, note: 'Karim', type: TxType.credit));
          await s.addTxn(entry(lend.id!, 700, note: 'Karim', day: 5));
          await s.addTxn(entry(lend.id!, 300, note: 'Rahim'));
        }
        final t = {for (final x in phone.allTransactions) x.dateTime.day * 1000 + x.amount: x};
        await phone.moveToLoans(phone.allTransactions, [
          loan('Karim', 700, paid: DateTime(2026, 12, 5, 10), from: [t[1700]!.uid!, t[5700]!.uid!]),
          loan('Rahim', 300, side: LoanSide.given, from: [t[1300]!.uid!]),
        ]);
        final before = view(phone);
        final order = phoneFirst ? [phone, pc] : [pc, phone];
        await DriveSync.of(order[0]).enable();
        final (o, _, n) = await DriveSync.of(order[1]).enable();
        expect((o, n?.same), (SyncOutcome.needsChoice, 3));
        await DriveSync.of(order[1]).enable(choice: FirstSyncChoice.combine);
        await sync(order);
        expect((view(phone), view(pc)), (before, before));
        expect(phone.balance, -300);
      }
    });

    test("use only Drive's data: what was here stays in the trash", () async {
      final phone = await device('phone'), pc = await device('pc');
      await phone.addTxn(entry((await phone.addCategory('Food')).id!, 100));
      await pc.addTxn(entry((await pc.addCategory('Rent')).id!, 999, note: 'mine'));
      await pc.addLoan(loan('Karim', 50));
      await DriveSync.of(phone).enable();
      drive.offline = true;
      expect((await DriveSync.of(pc).enable(choice: FirstSyncChoice.useDrive)).$1, SyncOutcome.offline);
      expect((pc.allTransactions.length, pc.loans.length), (1, 1), reason: 'nothing goes before Drive was read');
      drive.offline = false;
      await DriveSync.of(pc).enable(choice: FirstSyncChoice.useDrive);
      expect(view(pc), view(phone));
      await pc.restoreFromTrash(await pc.db.trash());
      await sync([pc, phone]);
      expect(view(phone), view(pc));
      expect(view(phone), contains('Rent:debit:999:mine'));
      expect(phone.loans, hasLength(1));
    });

    test('sync turned off, everything deleted here, turned on again: the others keep theirs', () async {
      final phone = await device('phone'), pc = await device('pc');
      final food = await phone.addCategory('Food');
      for (var i = 1; i < 5; i++) {
        await phone.addTxn(entry(food.id!, i));
      }
      await DriveSync.of(phone).enable();
      await DriveSync.of(pc).enable();
      final all = view(phone);
      await DriveSync.of(pc).disable();
      await pc.deleteTxns(pc.allTransactions.map((t) => t.id!));
      expect((await DriveSync.of(pc).enable()).$1, SyncOutcome.done);
      await sync([pc, phone]);
      expect((view(pc), view(phone)), (all, all));
      // While sync is on, a delete is a delete.
      await pc.deleteTxn(pc.allTransactions.first.id!);
      await sync([pc, phone]);
      expect(phone.allTransactions, hasLength(3));
    });

    test('an old backup on a new phone does not undo what happened since', () async {
      final phone = await device('phone');
      final food = await phone.addCategory('Food');
      final a = await phone.addTxn(entry(food.id!, 100, note: 'edited later'));
      final b = await phone.addTxn(entry(food.id!, 200, note: 'deleted later'));
      await phone.addTxn(entry(food.id!, 300, note: 'same'));
      final file = BackupService(phone).exportJson();
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await phone.updateTxn(a.copyWith(amount: 150));
      await phone.deleteTxn(b.id!);
      await DriveSync.of(phone).enable();
      final now = view(phone);
      final fresh = await device('fresh');
      final svc = BackupService(fresh);
      await svc.apply(svc.parse('b.json', file), ImportMode.replace);
      expect((await DriveSync.of(fresh).enable()).$1, SyncOutcome.done);
      await sync([fresh, phone]);
      expect((view(fresh), view(phone)), (now, now));
    });
  });

  group('clocks', () {
    test('a computer an hour behind can still edit, delete and restore', () async {
      final phone = await device('phone'), pc = await device('pc');
      pc.db.clock = () => DateTime.now().millisecondsSinceEpoch - 3600000;
      final food = await phone.addCategory('Food');
      await phone.addTxn(entry(food.id!, 100, note: 'a'));
      await phone.addTxn(entry(food.id!, 200, note: 'b'));
      await phone.addLoan(loan('Karim', 50));
      await DriveSync.of(phone).enable();
      await DriveSync.of(pc).enable();
      Txn at(AppState s, String n) => s.allTransactions.firstWhere((t) => t.note == n);
      await pc.updateTxn(at(pc, 'a').copyWith(amount: 111));
      await pc.deleteTxn(at(pc, 'b').id!);
      await pc.setLoanPaid(pc.loans.single, DateTime(2026, 12, 9));
      await pc.updateCategory(pc.categories.single.copyWith(name: 'Bazar'));
      await sync([pc, phone]);
      expect(view(phone), 'Bazar:debit:111:a, loan:taken:Karim:50:true');
      expect(view(pc), view(phone));
      // and the phone after it, though its own clock is ahead of what it got
      await phone.updateTxn(at(phone, 'a').copyWith(amount: 122));
      await phone.restoreFromTrash(await phone.db.trash());
      await sync([phone, pc]);
      expect(pc.allTransactions.map((t) => t.amount), unorderedEquals([122, 200]));
    });

    test('after a restart it still knows the newest change', () async {
      var s = await device('phone');
      s.db.clock = () => DateTime.now().millisecondsSinceEpoch + 3600000;
      final food = await s.addCategory('Food');
      final t = await s.addTxn(entry(food.id!, 100));
      await s.db.db.close();
      s = await device('phone');
      final before = (await s.db.exportSnapshot()).txns[t.uid]!.upd;
      await s.updateTxn(t.copyWith(amount: 5));
      expect((await s.db.exportSnapshot()).txns[t.uid]!.upd, greaterThan(before));
    });
  });

  group('interrupted', () {
    late AppState phone, pc;
    setUp(() async {
      phone = await device('phone');
      pc = await device('pc');
      final food = await phone.addCategory('Food');
      await phone.addTxn(entry(food.id!, 100, note: 'a'));
      await DriveSync.of(phone).enable();
      await DriveSync.of(pc).enable();
    });

    test('the internet goes during an upload: nothing is lost, it goes later', () async {
      await phone.addTxn(entry(phone.categories.single.id!, 200, note: 'b'));
      onUpload = () => throw DriveException(0, 'cut off');
      expect(await DriveSync.of(phone).syncNow(), SyncOutcome.offline);
      expect(DriveSync.of(phone).dirty, isTrue);
      onUpload = null;
      await pc.addTxn(entry(pc.categories.single.id!, 300, note: 'c'));
      await sync([pc, phone]);
      expect(phone.allTransactions, hasLength(3));
      expect(view(pc), view(phone));
    });

    test('a half-written file is written again by a device that has the data', () async {
      final id = drive.files.keys.single;
      final f = drive.files[id]!;
      for (final bad in [Uint8List(0), Uint8List.sublistView(f.$2, 0, f.$2.length ~/ 2)]) {
        drive.files[id] = (f.$1, bad, drive.files[id]!.$3 + 1);
        final fresh = await device('fresh${bad.length}');
        expect((await DriveSync.of(fresh).enable()).$1, SyncOutcome.failed, reason: 'an empty device leaves it alone');
        expect(drive.files[id]!.$2, bad);
        expect(await DriveSync.of(pc).check(), SyncOutcome.done);
        await sync([phone, pc]);
        expect((await DriveSync.of(fresh).enable()).$1, SyncOutcome.done);
        expect((view(fresh), view(phone)), (view(pc), view(pc)));
      }
    });

    test('closed right after a change, before it was noted: sent at the next start', () async {
      await phone.addTxn(entry(phone.categories.single.id!, 200, note: 'b'));
      await phone.db.setMeta('sync_dirty', '0');
      await phone.db.db.close();
      phone = await device('phone');
      expect(DriveSync.of(phone).dirty, isFalse);
      expect(await DriveSync.of(phone).check(), SyncOutcome.done);
      await sync([pc]);
      expect(pc.allTransactions, hasLength(2));
    });

    test('two sync files: the second goes only after the combined one is saved', () async {
      final f = drive.files.values.single;
      final other = await device('other');
      final c = await other.addCategory('Rent');
      await other.addTxn(entry(c.id!, 5));
      drive.files['x'] = (f.$1, Uint8List.fromList(utf8.encode((await other.db.exportSnapshot()).encode())), 1);
      final fresh = await device('fresh');
      onUpload = () => throw DriveException(0, 'cut off');
      await DriveSync.of(fresh).enable();
      expect(drive.files, hasLength(2));
      onUpload = null;
      await sync([fresh]);
      expect(drive.files, hasLength(1));
      await sync([phone, pc]);
      expect(view(phone), 'Food:debit:100:a, Rent:debit:5:');
      expect((view(pc), view(fresh)), (view(phone), view(phone)));
    });

    test("another Google account's data never mixes in", () async {
      final mine = view(phone);
      final theirs = FakeDrive();
      await FakeDriveClient(theirs).upload('folder', 'something else', const []);
      theirs.files.clear(); // so its files get other ids
      final saved = drive;
      drive = theirs;
      account = 'other@example.com';
      final stranger = await device('stranger');
      await stranger.addTxn(entry((await stranger.addCategory('X')).id!, 1));
      await DriveSync.of(stranger).enable();
      expect(await DriveSync.of(phone).check(), SyncOutcome.failed);
      expect(DriveSync.of(phone).lastError, contains('other@example.com'));
      expect(view(phone), mine);
      expect(theirs.files, hasLength(1));
      drive = saved;
      account = 'me@example.com';
      expect(await DriveSync.of(phone).check(), isNot(SyncOutcome.failed));
      expect(DriveSync.of(phone).lastError, isNull);
    });

    test('an entry open here while it is deleted there: what is saved here comes back', () async {
      final open = pc.allTransactions.single;
      await phone.deleteTxn(phone.allTransactions.single.id!);
      await sync([phone, pc]);
      expect(pc.allTransactions, isEmpty);
      await pc.updateTxn(open.copyWith(amount: 123));
      await pc.reload();
      expect(pc.allTransactions.single.amount, 123);
      await sync([pc, phone]);
      expect(phone.allTransactions.single.amount, 123);
      expect(await phone.db.trash(), isEmpty);
    });

    test('saving while a sync result is being loaded does not hide the entry', () async {
      final food = phone.categories.single.id!;
      for (var i = 0; i < 20; i++) {
        final load = phone.reload();
        final add = phone.addTxn(entry(food, 1000 + i));
        await Future.wait([load, add]);
        expect(phone.allTransactions, hasLength(i + 2));
      }
    });
  });

  test('random changes on three devices, in any order, end the same everywhere', () async {
    for (var seed = 0; seed < _seeds; seed++) {
      final r = Random(seed);
      drive.files.clear();
      final all = [for (var i = 0; i < 3; i++) await device('r$seed-$i')];
      for (var i = 0; i < 3; i++) {
        final skew = [0, -3600000, 5000][i];
        all[i].db.clock = () => DateTime.now().millisecondsSinceEpoch + skew;
      }
      final first = await all[0].addCategory('A');
      await all[0].addTxn(entry(first.id!, 1));
      for (final s in all) {
        await DriveSync.of(s).enable();
      }
      final added = <String>{}, deleted = <String>{};
      T? any<T>(List<T> l) => l.isEmpty ? null : l[r.nextInt(l.length)];
      for (var step = 0; step < 60; step++) {
        final s = any(all)!;
        final cat = any(s.categories), t = any(s.allTransactions), l = any(s.loans);
        switch (r.nextInt(14)) {
          case 0 || 1 || 2:
            final c = cat ?? await s.addCategory('N$step');
            added.add((await s.addTxn(entry(c.id!, 100 + step, note: 'n$step'))).uid!);
          case 3 when t != null:
            await s.updateTxn(t.copyWith(amount: 5000 + step, categoryId: cat!.id));
          case 4 when t != null:
            deleted.add(t.uid!);
            await s.deleteTxn(t.id!);
          case 5:
            await s.addCategory('C${r.nextInt(4)}');
          case 6 when cat != null && s.categories.length > 1:
            final into = any(s.categories.where((c) => c.id != cat.id).toList())!;
            await s.mergeCategory(cat.id!, into.id!);
          case 7 when t != null:
            deleted.add(t.uid!);
            await s.moveToLoans(
              [t],
              [
                loan(t.note, t.amount, side: t.type == TxType.credit ? LoanSide.taken : LoanSide.given, from: [t.uid!]),
              ],
            );
          case 8 when l != null:
            await s.setLoanPaid(l, l.paid ? null : DateTime(2026, 12, 20));
          case 9:
            await s.restoreFromTrash(await s.db.trash());
          case 10 when l != null:
            await s.deleteLoan(l.id!);
          case 11 when cat != null:
            await s.updateCategory(cat.copyWith(name: 'R${r.nextInt(5)}'));
          default:
            await DriveSync.of(s).syncNow();
        }
      }
      await sync(all, rounds: 3);
      final text = [for (final s in all) (await s.db.exportSnapshot()).canonical];
      expect(text[1], text[0], reason: 'seed $seed');
      expect(text[2], text[0], reason: 'seed $seed');
      expect({for (final s in all) view(s)}, hasLength(1), reason: 'seed $seed');
      expect({for (final s in all) s.balance}, hasLength(1), reason: 'seed $seed');
      final live = {for (final t in all[0].allTransactions) t.uid};
      expect(added.difference(deleted).difference(live), isEmpty, reason: 'seed $seed: nothing is lost');
      for (final s in all) {
        await s.db.db.close();
      }
    }
  });
}
