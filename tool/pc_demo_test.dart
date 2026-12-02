// Runs the "Use from PC" server on this computer with demo data (never personal
// data), so the web page can be tried in a browser at http://127.0.0.1:8080.
// Run: PC_DEMO_MINUTES=10 flutter test tool/pc_demo_test.dart
// The pairing code is printed. This does not run in CI.
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:halal_hisab/data/database.dart';
import 'package:halal_hisab/data/models.dart';
import 'package:halal_hisab/pc_access/pc_server.dart';
import 'package:halal_hisab/state/app_state.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test('demo server', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final dir = await Directory.systemTemp.createTemp('hh_demo');
    await databaseFactory.setDatabasesPath(dir.path);
    final state = AppState(await AppDatabase.open());
    await state.load();
    final cats = <String, int>{};
    for (final n in [
      'Fiverr',
      'Extra income',
      'House rent',
      'Bajar',
      'Family expense',
      'Wifi',
      'Travel',
      'Study',
      'Transport › Rickshaw',
      'Transport › Bus',
    ]) {
      cats[n] = (await state.addCategory(n)).id!;
    }
    final rnd = Random(3);
    final now = DateTime.now();
    Future<void> add(TxType t, String cat, int taka, int daysAgo, String note) => state.addTxn(
      Txn(
        type: t,
        amount: taka * 100,
        dateTime: DateTime(now.year, now.month, now.day - daysAgo, 8 + rnd.nextInt(12), rnd.nextInt(60)),
        categoryId: cats[cat]!,
        note: note,
        createdAt: now,
      ),
    );
    await add(TxType.credit, 'Fiverr', 42500, 1, 'Logo project');
    await add(TxType.credit, 'Extra income', 8000, 3, '');
    await add(TxType.debit, 'House rent', 12000, 2, 'November');
    await add(TxType.debit, 'Bajar', 1450, 0, 'dal, chal, tel');
    await add(TxType.debit, 'Bajar', 860, 1, 'sobji');
    await add(TxType.debit, 'Family expense', 3500, 0, 'medicine');
    await add(TxType.debit, 'Wifi', 1000, 4, '');
    await add(TxType.debit, 'Travel', 650, 2, 'CNG');
    await add(TxType.debit, 'Study', 2200, 7, 'books');
    await add(TxType.debit, 'Bajar', 2300, 35, 'month start');
    await add(TxType.debit, 'Transport › Rickshaw', 120, 1, 'office');
    await add(TxType.debit, 'Transport › Bus', 60, 3, '');
    await add(TxType.credit, 'Fiverr', 30000, 400, 'last year project');
    await add(TxType.debit, 'House rent', 11000, 380, 'last year rent');

    final server = PcServer.forTest(state, (p) => File(p).readAsBytes());
    await server.start();
    // ignore: avoid_print
    print('PC demo: ${server.url}  code ${server.code}');
    File('${Directory.systemTemp.path}/hh_pc_code.txt').writeAsStringSync(server.code);
    final minutes = int.tryParse(Platform.environment['PC_DEMO_MINUTES'] ?? '') ?? 5;
    // Touching <temp>/hh_phone_add adds an entry "on the phone", to check the page follows.
    final trigger = File('${Directory.systemTemp.path}/hh_phone_add');
    final end = DateTime.now().add(Duration(minutes: minutes));
    while (DateTime.now().isBefore(end) && server.running) {
      if (trigger.existsSync()) {
        trigger.deleteSync();
        await add(TxType.debit, 'Travel', 77, 0, 'added on phone');
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    await server.stop();
  }, timeout: const Timeout(Duration(hours: 2)));
}
