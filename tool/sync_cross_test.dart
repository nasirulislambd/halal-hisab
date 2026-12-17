// Cross-device sync check: the phone / computer code (this test, run natively) and the
// web version (in a browser) share one fake Google Drive over HTTP.
//
// Not part of `flutter test` (it needs the fake Drive server running). Used by hand:
//   HH_STEP=a|b|c HH_DIR=/tmp/x HH_DRIVE=http://127.0.0.1:8099 flutter test tool/sync_cross_test.dart
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:halal_hisab/backup/drive_client.dart';
import 'package:halal_hisab/data/database.dart';
import 'package:halal_hisab/data/models.dart';
import 'package:halal_hisab/state/app_state.dart';
import 'package:halal_hisab/sync/drive_sync.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  final step = Platform.environment['HH_STEP'] ?? 'a';
  final dir = Platform.environment['HH_DIR'] ?? '/tmp/hh_cross';
  final drive = Uri.parse(Platform.environment['HH_DRIVE'] ?? 'http://127.0.0.1:8099');
  final device = Platform.environment['HH_DEVICE'] ?? 'phone';

  test('sync step $step on $device', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await Directory(dir).create(recursive: true);
    await databaseFactory.setDatabasesPath(dir);
    DriveSync.timers = false;
    DriveSync.authOverride = ({required bool interactive}) async =>
        DriveAuthResult(DriveAuthStatus.ok, token: 'tok-native');
    DriveSync.clientOverride = (t) =>
        DriveClient(t, apiBase: drive.resolve('/drive/v3/'), uploadBase: drive.resolve('/upload/drive/v3/'));

    final s = AppState(await AppDatabase.open(fileName: '$device.db'));
    await s.load();
    final sync = DriveSync.of(s);
    await sync.load();

    String summary() =>
        (s.allTransactions.map((t) => '${s.categoryName(t.categoryId)}:${t.type.name}:${t.amount}:${t.note}').toList()
              ..sort())
            .join(', ');

    if (step == 'a') {
      // The phone has some data and turns sync on first.
      final food = await s.addCategory('Food');
      final salary = await s.addCategory('Salary');
      final bazar = await s.addCategory('Food › Bazar');
      Txn t(int cat, TxType type, int amount, String note) => Txn(
        type: type,
        amount: amount,
        dateTime: DateTime(2026, 12, 1, 10),
        categoryId: cat,
        note: note,
        createdAt: DateTime(2026, 12, 1, 10),
      );
      await s.addTxn(t(salary.id!, TxType.credit, 5000000, 'December salary'));
      await s.addTxn(t(food.id!, TxType.debit, 45050, 'rice ও ডাল'));
      await s.addTxn(t(bazar.id!, TxType.debit, 120000, 'weekly bazar'));
      final (o, msg, _) = await sync.enable();
      expect(o, SyncOutcome.done, reason: msg);
    } else {
      final o = await sync.syncNow();
      expect(o, anyOf(SyncOutcome.done, SyncOutcome.unchanged), reason: sync.lastError);
      if (step == 'b') {
        // Delete the weekly bazar entry (the web version should lose it too).
        final bazar = s.allTransactions.firstWhere((t) => t.note == 'weekly bazar');
        await s.deleteTxn(bazar.id!);
        final o2 = await sync.syncNow();
        expect(o2, SyncOutcome.done, reason: sync.lastError);
      }
    }
    // ignore: avoid_print
    print('SUMMARY[$device/$step] email=${sync.email} ${summary()}');
  });
}
