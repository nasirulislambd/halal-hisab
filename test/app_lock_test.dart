import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:halal_hisab/data/database.dart';
import 'package:halal_hisab/security/app_lock.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory dir;
  late AppDatabase db;

  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('hh_lock');
    await databaseFactory.setDatabasesPath(dir.path);
    db = await AppDatabase.open();
  });

  tearDown(() async {
    // Let the lock's small background writes (not awaited by checkPin and unlock) finish
    // first: sqflite runs a database's statements one after another, so this query only
    // answers once every write queued before it is done. A fixed wait was too short on a
    // slow CI runner.
    await db.db.rawQuery('SELECT 1');
    await db.db.close();
    await dir.delete(recursive: true);
  });

  test('PIN rules', () {
    expect(AppLock.validPin('1234'), isTrue);
    expect(AppLock.validPin('12345678'), isTrue);
    expect(AppLock.validPin('123'), isFalse);
    expect(AppLock.validPin('123456789'), isFalse);
    expect(AppLock.validPin('12a4'), isFalse);
  });

  test('only a salted hash is stored, and the lock starts locked', () async {
    final lock = AppLock(db);
    await lock.load();
    expect(lock.enabled, isFalse);
    await lock.setPin('4821');
    final stored = (await db.db.query('meta')).map((r) => '${r['value']}').join(' ');
    expect(stored, isNot(contains('4821')));

    final again = AppLock(db);
    await again.load();
    expect(again.enabled, isTrue);
    expect(again.locked, isTrue);
    expect(again.pinLength, 4);
    expect(again.checkPin('0000'), isFalse);
    expect(again.checkPin('4821'), isTrue);
    again.unlock();
    expect(again.locked, isFalse);
  });

  test('five wrong PINs make you wait, even after reopening the app', () async {
    final lock = AppLock(db);
    await lock.load();
    await lock.setPin('4821');
    for (var i = 0; i < 5; i++) {
      expect(lock.checkPin('1111'), isFalse);
    }
    expect(lock.waitUntil, isNotNull);
    // Even the right PIN is refused while waiting.
    expect(lock.checkPin('4821'), isFalse);
    await Future<void>.delayed(const Duration(milliseconds: 100)); // let the meta writes finish

    final reopened = AppLock(db);
    await reopened.load();
    expect(reopened.waitUntil, isNotNull);
  });

  test('turning off removes the PIN', () async {
    final lock = AppLock(db);
    await lock.load();
    await lock.setPin('482193');
    await lock.turnOff();
    final again = AppLock(db);
    await again.load();
    expect(again.enabled, isFalse);
    expect(again.locked, isFalse);
  });

  test('locks again only after being away for a while', () async {
    final lock = AppLock(db);
    await lock.load();
    await lock.setPin('4821');
    lock.unlock();
    lock.appHidden();
    lock.appShown();
    expect(lock.locked, isFalse);
  });

  test('computer app: locks after 5 minutes without use, not while in use', () async {
    final lock = AppLock(db);
    await lock.load();
    await lock.setPin('4821');
    lock.unlock();
    final start = DateTime.now();
    lock.checkIdle(start.add(const Duration(minutes: 4)));
    expect(lock.locked, isFalse);
    lock.activity(); // a mouse move or key press
    lock.checkIdle(DateTime.now().add(const Duration(minutes: 4, seconds: 59)));
    expect(lock.locked, isFalse);
    lock.checkIdle(DateTime.now().add(AppLock.idleLockAfter));
    expect(lock.locked, isTrue);
  });

  test('computer app: Windows lock closes the app at once, only when a PIN is set', () async {
    final lock = AppLock(db);
    await lock.load();
    lock.lockNow();
    expect(lock.locked, isFalse); // no PIN: nothing to lock
    await lock.setPin('4821');
    lock.unlock();
    lock.lockNow();
    expect(lock.locked, isTrue);
  });
}
