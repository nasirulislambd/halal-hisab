import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../theme/app_colors.dart';
import 'models.dart';

/// SQLite database inside the phone (halal_hisab.db). No internet needed.
/// To change tables, raise [_version] and write the migration in [_onUpgrade].
class AppDatabase {
  AppDatabase._(this.db);
  final Database db;

  static const _version = 4;

  static Future<AppDatabase> open() async {
    final dir = await getDatabasesPath();
    final db = await openDatabase(
      p.join(dir, 'halal_hisab.db'),
      version: _version,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
    return AppDatabase._(db);
  }

  static Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE categories(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        color INTEGER,
        archived INTEGER NOT NULL DEFAULT 0,
        parent_id INTEGER
      )''');
    await db.execute('''
      CREATE TABLE transactions(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        type INTEGER NOT NULL,
        amount INTEGER NOT NULL,
        date_time INTEGER NOT NULL,
        category_id INTEGER NOT NULL,
        note TEXT NOT NULL DEFAULT '',
        source TEXT NOT NULL DEFAULT 'manual',
        created_at INTEGER NOT NULL
      )''');
    await db.execute('CREATE INDEX idx_tx_date ON transactions(date_time)');
    await db.execute('CREATE INDEX idx_tx_cat ON transactions(category_id)');
    await db.execute('CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT)');

    // No starting categories: everyone creates their own (or they come from an import).
  }

  static Future<void> _onUpgrade(Database db, int oldV, int newV) async {
    if (oldV < 2) {
      // New palette: old red/blue/purple colours become colours from the green-lime-yellow family.
      for (var i = 0; i < AppColors.legacyPalette.length; i++) {
        await db.update(
          'categories',
          {'color': AppColors.categoryPalette[i].toARGB32()},
          where: 'color = ?',
          whereArgs: [AppColors.legacyPalette[i]],
        );
      }
    }
    if (oldV < 3) {
      // The app no longer starts with ready-made categories. Remove the old ones
      // that were never used; any category with entries stays as it is.
      for (final name in _oldStartingCategories) {
        await db.delete(
          'categories',
          where: 'name = ? AND id NOT IN (SELECT DISTINCT category_id FROM transactions)',
          whereArgs: [name],
        );
      }
    }
    if (oldV < 4) {
      // Sub-categories: a nullable parent column. Every existing category stays a main
      // category and every transaction keeps its category, so nothing changes for old data.
      await db.execute('ALTER TABLE categories ADD COLUMN parent_id INTEGER');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_tx_cat ON transactions(category_id)');
    }
  }

  /// The categories that versions before 0.3.1 created on first start.
  static const _oldStartingCategories = [
    'Bajar',
    'Pocket money',
    'Wife',
    'Family expense',
    'House rent',
    'Mother',
    'Father',
    'Brother',
    'Donate',
    'Study',
    'Travel',
    'Wifi',
    'Savings for bike',
    'Work Investment',
    'Cashout & Bank fee',
    'Lend',
    'Extra income',
    'Fiverr',
  ];

  // ---------- categories ----------
  Future<List<TxCategory>> categories() async =>
      (await db.query('categories', orderBy: 'name COLLATE NOCASE')).map(TxCategory.fromDb).toList();

  Future<int> insertCategory(TxCategory c) => db.insert('categories', c.toDb());

  Future<void> updateCategory(TxCategory c) => db.update('categories', c.toDb(), where: 'id = ?', whereArgs: [c.id]);

  Future<void> deleteCategory(int id) => db.delete('categories', where: 'id = ?', whereArgs: [id]);

  /// Moves every transaction of [fromId] into [intoId], then deletes [fromId].
  /// Sub-categories of [fromId] (if any) move under [subsInto].
  Future<void> mergeCategory(int fromId, int intoId, {int? subsInto}) => db.transaction((t) async {
    await t.update('transactions', {'category_id': intoId}, where: 'category_id = ?', whereArgs: [fromId]);
    if (subsInto != null) {
      await t.update('categories', {'parent_id': subsInto}, where: 'parent_id = ?', whereArgs: [fromId]);
    }
    await t.delete('categories', where: 'id = ?', whereArgs: [fromId]);
  });

  /// Makes [id] a sub-category of [parentId] (null = main category). Its own sub-categories,
  /// if any, move under [parentId] too, so there is only ever one level.
  Future<void> setParent(int id, int? parentId) => db.transaction((t) async {
    if (parentId != null) {
      await t.update('categories', {'parent_id': parentId}, where: 'parent_id = ?', whereArgs: [id]);
    }
    await t.update('categories', {'parent_id': parentId}, where: 'id = ?', whereArgs: [id]);
  });

  /// Sets the category of each transaction (txn id -> category id) in one go.
  Future<void> moveTxns(Map<int, int> txnToCategory) => db.transaction((t) async {
    final batch = t.batch();
    txnToCategory.forEach((txnId, catId) {
      batch.update('transactions', {'category_id': catId}, where: 'id = ?', whereArgs: [txnId]);
    });
    await batch.commit(noResult: true);
  });

  Future<void> deleteTxns(List<int> ids) => db.transaction((t) async {
    final batch = t.batch();
    for (final id in ids) {
      batch.delete('transactions', where: 'id = ?', whereArgs: [id]);
    }
    await batch.commit(noResult: true);
  });

  // ---------- transactions ----------
  Future<List<Txn>> transactions() async =>
      (await db.query('transactions', orderBy: 'date_time DESC, id DESC')).map(Txn.fromDb).toList();

  Future<int> insertTxn(Txn t) => db.insert('transactions', t.toDb());

  Future<void> updateTxn(Txn t) => db.update('transactions', t.toDb(), where: 'id = ?', whereArgs: [t.id]);

  Future<void> deleteTxn(int id) => db.delete('transactions', where: 'id = ?', whereArgs: [id]);

  Future<void> insertTxns(List<Txn> list) async {
    final batch = db.batch();
    for (final t in list) {
      batch.insert('transactions', t.toDb());
    }
    await batch.commit(noResult: true);
  }

  Future<int> deleteBySource(String source) => db.delete('transactions', where: 'source = ?', whereArgs: [source]);

  Future<void> deleteAll() => db.transaction((t) async {
    await t.delete('transactions');
    await t.delete('categories');
  });

  // ---------- small settings ----------
  Future<String?> getMeta(String key) async {
    final r = await db.query('meta', where: 'key = ?', whereArgs: [key]);
    return r.isEmpty ? null : r.first['value'] as String?;
  }

  Future<void> setMeta(String key, String value) =>
      db.insert('meta', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);
}
