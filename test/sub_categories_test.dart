import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:halal_hisab/data/database.dart';
import 'package:halal_hisab/data/models.dart';
import 'package:halal_hisab/filters/filter_criteria.dart';
import 'package:halal_hisab/import_export/backup_service.dart';
import 'package:halal_hisab/state/app_state.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory dir;

  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('hh_sub');
    await databaseFactory.setDatabasesPath(dir.path);
  });

  tearDown(() => dir.delete(recursive: true));

  Future<AppState> freshState() async {
    final s = AppState(await AppDatabase.open());
    await s.load();
    return s;
  }

  Future<Txn> add(AppState s, TxCategory c, int amount, {TxType type = TxType.debit, DateTime? at}) => s.addTxn(
    Txn(
      type: type,
      amount: amount,
      dateTime: at ?? DateTime(2026, 11, 1),
      categoryId: c.id!,
      createdAt: DateTime(2026),
    ),
  );

  test('upgrading from version 3 keeps every category and transaction', () async {
    final old = await databaseFactory.openDatabase(
      p.join(dir.path, 'halal_hisab.db'),
      options: OpenDatabaseOptions(
        version: 3,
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
          await db.execute('CREATE INDEX idx_tx_date ON transactions(date_time)');
          await db.execute('CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT)');
          await db.insert('categories', {'name': 'Food', 'color': 1});
          await db.insert('categories', {'name': 'Rent', 'color': 2});
          for (var i = 0; i < 5; i++) {
            await db.insert('transactions', {
              'type': 0,
              'amount': 100 + i,
              'date_time': i,
              'category_id': 1 + i % 2,
              'note': 'n$i',
              'created_at': 0,
            });
          }
        },
      ),
    );
    await old.close();

    final s = await freshState();
    expect(s.categories.map((c) => (c.name, c.parentId)), [('Food', null), ('Rent', null)]);
    expect(s.allTransactions.length, 5);
    expect(s.allTransactions.map((t) => t.amount).reduce((a, b) => a + b), 510);
    // And the new column works
    final sub = await s.addCategory('Snacks', parentId: s.findCategoryByName('Food')!.id);
    expect(s.categoryName(sub.id!), 'Food › Snacks');
    await s.db.db.close();
  });

  test('sub-categories: names, chart, filter, report selection', () async {
    final s = await freshState();
    final transport = await s.addCategory('Transport');
    final rickshaw = await s.addCategory('Rickshaw', parentId: transport.id);
    final bus = await s.addCategory('Transport › Bus'); // path form
    final food = await s.addCategory('Food');
    expect(bus.parentId, transport.id);
    expect(s.findCategoryByName('transport › rickshaw')?.id, rickshaw.id);
    expect(s.findCategoryByName('Rickshaw'), isNull); // not a main category
    expect(rickshaw.color, transport.color); // takes the main colour
    // A name never holds the separator
    final odd = await s.addCategory('A › B › C');
    expect(s.categoryName(odd.id!), 'A › B C');

    await add(s, transport, 100);
    await add(s, rickshaw, 50);
    await add(s, bus, 30);
    await add(s, food, 500);

    // The chart counts sub-categories inside their main category
    final slices = s.breakdown(ChartMode.debit);
    expect(slices.map((x) => (x.name, x.amount)), [('Food', 500), ('Transport', 180)]);

    // Filtering on the main category includes its sub-categories
    s.focusCategory(transport.id!);
    expect(s.visible.length, 3);
    s.setFilter(FilterCriteria(useCategories: true, categoryIds: {rickshaw.id!}));
    expect(s.visible.single.amount, 50);
    expect(s.filter.describe(s.categoryLabels), 'Category: Transport › Rickshaw');
    await s.db.db.close();
  });

  test('make a main category a sub-category, then a main one again', () async {
    final s = await freshState();
    final family = await s.addCategory('Family');
    final mother = await s.addCategory('Mother');
    final gifts = await s.addCategory('Gifts', parentId: mother.id);
    final familyGifts = await s.addCategory('Gifts', parentId: family.id);
    await add(s, mother, 10);
    await add(s, gifts, 20);
    await add(s, familyGifts, 40);

    await s.makeSubCategory(mother.id!, family.id!);
    expect(s.categoryById[mother.id]!.parentId, family.id);
    // Mother's "Gifts" merged into Family's "Gifts"; nothing lost
    expect(s.categoryById.containsKey(gifts.id), isFalse);
    expect(s.subsOf(family.id!).map((c) => c.name), ['Gifts', 'Mother']);
    expect(s.allTransactions.where((t) => t.categoryId == familyGifts.id).length, 2);
    expect(s.usageWithSubs(family.id!), 3);

    // Survives a restart
    await s.reload();
    expect(s.categoryName(mother.id!), 'Family › Mother');

    expect(await s.makeMainCategory(mother.id!), isTrue);
    expect(s.categoryById[mother.id]!.parentId, isNull);
    expect(s.allTransactions.where((t) => t.categoryId == mother.id).length, 1);
    await s.db.db.close();
  });

  test('merge a main category with sub-categories into another', () async {
    final s = await freshState();
    final a = await s.addCategory('Bajar');
    final aFish = await s.addCategory('Fish', parentId: a.id);
    final b = await s.addCategory('Groceries');
    await add(s, a, 1);
    await add(s, aFish, 2);
    await s.mergeCategory(a.id!, b.id!);
    expect(s.categoryById.containsKey(a.id), isFalse);
    expect(s.categoryName(aFish.id!), 'Groceries › Fish');
    expect(s.usageWithSubs(b.id!), 2);
    // Cannot merge into its own sub-category
    final c = await s.addCategory('Cat');
    final cSub = await s.addCategory('Kitten', parentId: c.id);
    await s.mergeCategory(c.id!, cSub.id!);
    expect(s.categoryById.containsKey(c.id), isTrue);
    // A category with sub-categories cannot be deleted
    expect(await s.deleteCategory(c.id!), isFalse);
    await s.db.db.close();
  });

  test('move selected transactions to another category and undo', () async {
    final s = await freshState();
    final x = await s.addCategory('X');
    final y = await s.addCategory('Y');
    final z = await s.addCategory('Z');
    final t1 = await add(s, x, 1);
    final t2 = await add(s, y, 2);
    final t3 = await add(s, z, 3);
    final before = await s.moveTxns({t1.id!, t2.id!, t3.id!}, z.id!);
    expect(before, {t1.id: x.id, t2.id: y.id}); // t3 was already there
    expect(s.allTransactions.every((t) => t.categoryId == z.id), isTrue);
    await s.reload();
    expect(s.allTransactions.every((t) => t.categoryId == z.id), isTrue);
    await s.setTxnCategories(before);
    expect(s.allTransactions.firstWhere((t) => t.id == t1.id).categoryId, x.id);
    expect(s.allTransactions.firstWhere((t) => t.id == t2.id).categoryId, y.id);

    // Bulk delete and undo
    s.selectAllVisible();
    expect(s.selection.value.length, 3);
    final removed = await s.deleteTxns(s.selection.value);
    expect(s.allTransactions, isEmpty);
    expect(s.selection.value, isEmpty);
    await s.restoreTxns(removed);
    expect(s.allTransactions.length, 3);
    await s.db.db.close();
  });

  test('most used categories come first, recent use counts more', () async {
    final s = await freshState();
    final old = await s.addCategory('Old');
    final now = await s.addCategory('Now');
    for (var i = 0; i < 6; i++) {
      await add(s, old, 1, at: DateTime(2020, 1, 1));
    }
    for (var i = 0; i < 2; i++) {
      await add(s, now, 1, at: DateTime.now());
    }
    expect(s.categoriesByUsage(type: TxType.debit).map((c) => c.name), ['Now', 'Old']);
    await s.db.db.close();
  });

  test('backup round trip keeps sub-categories', () async {
    final s = await freshState();
    final t = await s.addCategory('Transport', color: 111);
    final r = await s.addCategory('Rickshaw', parentId: t.id, color: 222);
    await add(s, r, 70);
    final json = BackupService(s).exportJson();
    final csv = BackupService(s).exportCsv();
    expect(csv, contains('Transport › Rickshaw'));

    final bundle = BackupService(s).parse('b.json', json);
    // Like a restore on a new phone (replace mode needs the phone's folders, so empty it by hand)
    await s.db.deleteAll();
    await s.reload();
    await BackupService(s).apply(bundle, ImportMode.merge);
    final t2 = s.findCategoryByName('Transport')!;
    final r2 = s.findCategoryByName('Transport › Rickshaw')!;
    expect(r2.parentId, t2.id);
    expect(t2.color, 111);
    expect(r2.color, 222);
    expect(s.allTransactions.single.categoryId, r2.id);
    await s.db.db.close();
  });
}
