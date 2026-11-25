import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:halal_hisab/data/database.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory dir;

  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('hh_db');
    await databaseFactory.setDatabasesPath(dir.path);
  });

  tearDown(() => dir.delete(recursive: true));

  test('a new install starts without categories', () async {
    final db = await AppDatabase.open();
    expect(await db.categories(), isEmpty);
    await db.db.close();
  });

  test('upgrading removes the old starting categories that were never used', () async {
    // A version 2 database: old starting categories, one of them used, plus one of the user's own.
    final old = await databaseFactory.openDatabase(
      p.join(dir.path, 'halal_hisab.db'),
      options: OpenDatabaseOptions(
        version: 2,
        onCreate: (db, _) async {
          await db.execute(
            'CREATE TABLE categories(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, '
            'color INTEGER, archived INTEGER NOT NULL DEFAULT 0)',
          );
          await db.execute(
            'CREATE TABLE transactions(id INTEGER PRIMARY KEY AUTOINCREMENT, type INTEGER NOT NULL, '
            'amount INTEGER NOT NULL, date_time INTEGER NOT NULL, category_id INTEGER NOT NULL, '
            "note TEXT NOT NULL DEFAULT '', source TEXT NOT NULL DEFAULT 'manual', created_at INTEGER NOT NULL)",
          );
          await db.execute('CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT)');
          for (final n in ['Bajar', 'Wife', 'Fiverr', 'My own']) {
            await db.insert('categories', {'name': n, 'color': 0xFF107552});
          }
          await db.insert('transactions', {
            'type': 0, 'amount': 100, 'date_time': 0, 'category_id': 1, 'created_at': 0, // Bajar is used
          });
        },
      ),
    );
    await old.close();

    final db = await AppDatabase.open();
    expect((await db.categories()).map((c) => c.name), ['Bajar', 'My own']);
    await db.db.close();
  });
}
