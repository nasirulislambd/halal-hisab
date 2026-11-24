import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../theme/app_colors.dart';
import 'models.dart';

/// ফোনের ভেতরে SQLite ডাটাবেস (halal_hisab.db)। ইন্টারনেট লাগে না।
/// টেবিল বদলাতে হলে [_version] বাড়িয়ে [_onUpgrade]-এ মাইগ্রেশন লিখুন।
class AppDatabase {
  AppDatabase._(this.db);
  final Database db;

  static const _version = 2;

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
        archived INTEGER NOT NULL DEFAULT 0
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
    await db.execute('CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT)');

    // শুরুর ক্যাটাগরি (পুরনো অ্যাপে সবচেয়ে বেশি ব্যবহৃত গুলো)। পরে যত খুশি যোগ করা যাবে।
    const seed = [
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
    final batch = db.batch();
    for (var i = 0; i < seed.length; i++) {
      batch.insert('categories', {
        'name': seed[i],
        'color': AppColors.categoryPalette[i % AppColors.categoryPalette.length].toARGB32(),
        'archived': 0,
      });
    }
    await batch.commit(noResult: true);
  }

  static Future<void> _onUpgrade(Database db, int oldV, int newV) async {
    if (oldV < 2) {
      // নতুন প্যালেট: পুরনো লাল/নীল/বেগুনি রঙ বদলে সবুজ-লাইম-হলুদ পরিবারের রঙ।
      for (var i = 0; i < AppColors.legacyPalette.length; i++) {
        await db.update(
          'categories',
          {'color': AppColors.categoryPalette[i].toARGB32()},
          where: 'color = ?',
          whereArgs: [AppColors.legacyPalette[i]],
        );
      }
    }
  }

  // ---------- ক্যাটাগরি ----------
  Future<List<TxCategory>> categories() async =>
      (await db.query('categories', orderBy: 'name COLLATE NOCASE')).map(TxCategory.fromDb).toList();

  Future<int> insertCategory(TxCategory c) => db.insert('categories', c.toDb());

  Future<void> updateCategory(TxCategory c) => db.update('categories', c.toDb(), where: 'id = ?', whereArgs: [c.id]);

  Future<void> deleteCategory(int id) => db.delete('categories', where: 'id = ?', whereArgs: [id]);

  /// [fromId]-এর সব লেনদেন [intoId]-তে সরিয়ে [fromId] মুছে ফেলে।
  Future<void> mergeCategory(int fromId, int intoId) => db.transaction((t) async {
    await t.update('transactions', {'category_id': intoId}, where: 'category_id = ?', whereArgs: [fromId]);
    await t.delete('categories', where: 'id = ?', whereArgs: [fromId]);
  });

  // ---------- লেনদেন ----------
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

  // ---------- ছোট সেটিংস ----------
  Future<String?> getMeta(String key) async {
    final r = await db.query('meta', where: 'key = ?', whereArgs: [key]);
    return r.isEmpty ? null : r.first['value'] as String?;
  }

  Future<void> setMeta(String key, String value) =>
      db.insert('meta', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);
}
