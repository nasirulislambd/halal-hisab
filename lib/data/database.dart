import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../sync/sync_data.dart';
import '../theme/app_colors.dart';
import 'models.dart';

/// SQLite database inside the phone or computer (halal_hisab.db). No internet needed.
/// To change tables, raise [_version] and write the migration in [_onUpgrade].
///
/// For Google Drive sync every category, transaction and loan has a [uid] (the same on every
/// device) and an `updated_at` time, and every delete leaves a small "tombstone" row, so
/// the other device learns about the delete too. All writes go through this class, which
/// keeps those up to date.
class AppDatabase {
  AppDatabase._(this.db);
  final Database db;

  static const _version = 7;

  /// Goes up before and after every change made on this device (not with changes that came from
  /// sync), so whoever reads the data and compares it knows that a write was on its way.
  int revision = 0;

  /// Called after every change made on this device (sync uses it to send changes soon).
  void Function()? onLocalChange;

  void _touched() {
    revision++;
    onLocalChange?.call();
  }

  Future<T> _write<T>(Future<T> Function(Transaction t) job) {
    revision++;
    return db.transaction(job);
  }

  static final _rnd = Random.secure();

  /// A new random id (128 bits, hex) for a category, transaction or loan.
  static String newUid() {
    final b = StringBuffer();
    for (var i = 0; i < 16; i++) {
      b.write(_rnd.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return b.toString();
  }

  static int _wall() => DateTime.now().millisecondsSinceEpoch;

  /// The clock of this device. Only tests change it.
  @visibleForTesting
  int Function() clock = _wall;

  /// The newest change time this device has seen, its own or another device's.
  int _newest = 0;

  /// The time of a change made now: always later than every change this device already knows.
  /// Sync keeps the later change of an entry, and a device whose clock is behind would otherwise
  /// lose what it does to an entry that came from another device.
  int _now() => _newest = max(clock(), _newest + 1);

  Future<void> _readNewest() async {
    final r = await db.rawQuery(
      'SELECT MAX(m) AS m FROM (SELECT MAX(updated_at) AS m FROM categories UNION ALL '
      'SELECT MAX(updated_at) FROM transactions UNION ALL SELECT MAX(updated_at) FROM loans UNION ALL '
      'SELECT MAX(deleted_at) FROM tombstones)',
    );
    _newest = (r.first['m'] as int?) ?? 0;
  }

  static Future<AppDatabase> open({String fileName = 'halal_hisab.db'}) async {
    final dir = await getDatabasesPath();
    final db = await openDatabase(p.join(dir, fileName), version: _version, onCreate: _onCreate, onUpgrade: _onUpgrade);
    final app = AppDatabase._(db);
    await app._readNewest();
    await app.purgeTrash();
    return app;
  }

  static Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE categories(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        color INTEGER,
        archived INTEGER NOT NULL DEFAULT 0,
        parent_id INTEGER,
        uid TEXT,
        updated_at INTEGER NOT NULL DEFAULT 0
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
        created_at INTEGER NOT NULL,
        uid TEXT,
        updated_at INTEGER NOT NULL DEFAULT 0
      )''');
    await db.execute('CREATE INDEX idx_tx_date ON transactions(date_time)');
    await db.execute('CREATE INDEX idx_tx_cat ON transactions(category_id)');
    await db.execute('CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT)');
    await _createSyncParts(db);
    await _createLoans(db);
    await _createTrash(db);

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
    if (oldV < 5) {
      // Google Drive sync: a uid and a change time for every row, and the tombstones table.
      // Existing rows get a random uid; their change time is when they were made.
      for (final t in ['categories', 'transactions']) {
        await db.execute('ALTER TABLE $t ADD COLUMN uid TEXT');
        await db.execute('ALTER TABLE $t ADD COLUMN updated_at INTEGER NOT NULL DEFAULT 0');
        final batch = db.batch();
        for (final r in await db.query(t, columns: ['id'])) {
          batch.update(t, {'uid': newUid()}, where: 'id = ?', whereArgs: [r['id']]);
        }
        await batch.commit(noResult: true);
      }
      await db.execute('UPDATE transactions SET updated_at = created_at');
      await _createSyncParts(db);
    }
    if (oldV < 6) {
      // Loans: a new, empty table. Transactions and categories stay exactly as they are.
      await _createLoans(db);
    }
    if (oldV < 7) {
      // Trash: a new, empty table. Nothing else changes.
      await _createTrash(db);
    }
  }

  static Future<void> _createTrash(Database db) async {
    // Deleted transactions and loans, for "Restore" (Settings > Trash). Only on this device: the
    // sync file never carries it, so an older version of the app on another device is not
    // affected. A restored entry comes back with its old uid, so it comes back on every device.
    // kind: 'txn', 'loan' or 'cat' (only in a group). data: the row as JSON.
    // grp: '' = deleted one by one; 'import:<time>' = what "Replace all" with that file took away.
    await db.execute('''
      CREATE TABLE IF NOT EXISTS trash(
        grp TEXT NOT NULL DEFAULT '',
        uid TEXT NOT NULL,
        kind TEXT NOT NULL,
        deleted_at INTEGER NOT NULL,
        data TEXT NOT NULL,
        PRIMARY KEY(grp, uid)
      )''');
  }

  static Future<void> _createLoans(Database db) async {
    // side: 0 = taken, 1 = given. paid_at: null = not paid back yet.
    // moved_from: uids of the transactions it was made from.
    await db.execute('''
      CREATE TABLE IF NOT EXISTS loans(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        side INTEGER NOT NULL,
        name TEXT NOT NULL,
        amount INTEGER NOT NULL,
        date_time INTEGER NOT NULL,
        note TEXT NOT NULL DEFAULT '',
        paid_at INTEGER,
        moved_from TEXT NOT NULL DEFAULT '',
        source TEXT NOT NULL DEFAULT 'manual',
        created_at INTEGER NOT NULL,
        uid TEXT,
        updated_at INTEGER NOT NULL DEFAULT 0
      )''');
    await db.execute('CREATE UNIQUE INDEX IF NOT EXISTS idx_loan_uid ON loans(uid)');
  }

  static Future<void> _createSyncParts(Database db) async {
    await db.execute('CREATE UNIQUE INDEX IF NOT EXISTS idx_cat_uid ON categories(uid)');
    await db.execute('CREATE UNIQUE INDEX IF NOT EXISTS idx_tx_uid ON transactions(uid)');
    // kind: 'cat', 'txn' or 'loan'. merged_into: the category it was merged into (uid).
    // data: a deleted category's last name / colour / parent, so it can come back
    // if the other device still uses it.
    await db.execute('''
      CREATE TABLE IF NOT EXISTS tombstones(
        uid TEXT PRIMARY KEY,
        kind TEXT NOT NULL,
        deleted_at INTEGER NOT NULL,
        merged_into TEXT,
        data TEXT
      )''');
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

  /// Saves a new category; returns it with its id and uid.
  Future<TxCategory> insertCategory(TxCategory c) async {
    final saved = c.uid == null ? c.copyWith(uid: newUid()) : c;
    final id = await _write((t) async {
      await t.delete('tombstones', where: 'uid = ?', whereArgs: [saved.uid]);
      return t.insert('categories', {...saved.toDb(), 'updated_at': _now()});
    });
    _touched();
    return saved.copyWith(id: id);
  }

  Future<void> updateCategory(TxCategory c) async {
    await _write(
      (t) => t.update(
        'categories',
        {...c.toDb()..remove('uid'), 'updated_at': _now()},
        where: 'id = ?',
        whereArgs: [c.id],
      ),
    );
    _touched();
  }

  Future<void> deleteCategory(int id) async {
    await _write((t) async {
      await _buryCategories(t, 'id = ?', [id]);
      await t.delete('categories', where: 'id = ?', whereArgs: [id]);
    });
    _touched();
  }

  /// Moves every transaction of [fromId] into [intoId], then deletes [fromId].
  /// Sub-categories of [fromId] (if any) move under [subsInto].
  Future<void> mergeCategory(int fromId, int intoId, {int? subsInto}) async {
    await _write((t) async {
      final now = _now();
      // The entries keep the time of their own last change: everywhere else they follow the merge
      // through its tombstone, and an edit or a delete made meanwhile on another device stays.
      await t.update('transactions', {'category_id': intoId}, where: 'category_id = ?', whereArgs: [fromId]);
      if (subsInto != null) {
        await t.update(
          'categories',
          {'parent_id': subsInto, 'updated_at': now},
          where: 'parent_id = ?',
          whereArgs: [fromId],
        );
      }
      final into = await t.query('categories', columns: ['uid'], where: 'id = ?', whereArgs: [intoId]);
      await _buryCategories(t, 'id = ?', [fromId], mergedInto: into.isEmpty ? null : into.first['uid'] as String?);
      await t.delete('categories', where: 'id = ?', whereArgs: [fromId]);
    });
    _touched();
  }

  /// "Undo" for a merge: [cats] (main ones first) come back with their old ids and uids, and the
  /// transactions in [txnToCategory] go back into them.
  Future<void> undoMerge(List<TxCategory> cats, Map<int, int> txnToCategory) async {
    await _write((t) async {
      final now = _now();
      for (final c in cats) {
        final row = {...c.toDb(), 'updated_at': now};
        final n = await t.update('categories', {...row}..remove('uid'), where: 'id = ?', whereArgs: [c.id]);
        if (n > 0) continue;
        await _notDeleted(t, c.uid);
        await t.insert('categories', {...row, 'id': c.id});
      }
      final batch = t.batch();
      txnToCategory.forEach((txnId, catId) {
        batch.update('transactions', {'category_id': catId, 'updated_at': now}, where: 'id = ?', whereArgs: [txnId]);
      });
      await batch.commit(noResult: true);
    });
    _touched();
  }

  /// Makes [id] a sub-category of [parentId] (null = main category). Its own sub-categories,
  /// if any, move under [parentId] too, so there is only ever one level.
  Future<void> setParent(int id, int? parentId) async {
    await _write((t) async {
      final now = _now();
      if (parentId != null) {
        await t.update(
          'categories',
          {'parent_id': parentId, 'updated_at': now},
          where: 'parent_id = ?',
          whereArgs: [id],
        );
      }
      await t.update('categories', {'parent_id': parentId, 'updated_at': now}, where: 'id = ?', whereArgs: [id]);
    });
    _touched();
  }

  /// Sets the category of each transaction (txn id -> category id) in one go.
  Future<void> moveTxns(Map<int, int> txnToCategory) async {
    await _write((t) async {
      final now = _now();
      final batch = t.batch();
      txnToCategory.forEach((txnId, catId) {
        batch.update('transactions', {'category_id': catId, 'updated_at': now}, where: 'id = ?', whereArgs: [txnId]);
      });
      await batch.commit(noResult: true);
    });
    _touched();
  }

  /// The deleted ones go to the trash (see [trash]).
  /// [group]: they made way for the import of that name (see [undoReplace]).
  Future<void> deleteTxns(List<int> ids, {String group = ''}) async {
    await _write((t) async {
      for (var i = 0; i < ids.length; i += 500) {
        final part = ids.sublist(i, min(i + 500, ids.length));
        final where = 'id IN (${List.filled(part.length, '?').join(',')})';
        await _trashTxns(t, clock(), group: group, where: 't.$where', args: part);
        await _buryTxns(t, where, part);
        await t.delete('transactions', where: where, whereArgs: part);
      }
    });
    _touched();
  }

  // ---------- transactions ----------
  Future<List<Txn>> transactions() async =>
      (await db.query('transactions', orderBy: 'date_time DESC, id DESC')).map(Txn.fromDb).toList();

  /// Saves a new transaction; returns it with its id and uid.
  Future<Txn> insertTxn(Txn t) async {
    final saved = t.uid == null ? t.copyWith(uid: newUid()) : t;
    final id = await _write((x) async {
      await _notDeleted(x, saved.uid);
      return x.insert('transactions', {...saved.toDb(), 'updated_at': _now()});
    });
    _touched();
    return saved.copyWith(id: id);
  }

  /// If the entry was deleted by another device while it was open here, what was saved here is
  /// the later change: it comes back.
  Future<void> updateTxn(Txn t) async {
    await _write((x) => _update(x, 'transactions', t.toDb(), t.id, t.uid));
    _touched();
  }

  Future<void> _update(Transaction t, String table, Map<String, Object?> row, int? id, String? uid) async {
    final data = {...row, 'updated_at': _now()}
      ..remove('uid')
      ..remove('id');
    if (await t.update(table, data, where: 'id = ?', whereArgs: [id]) > 0 || uid == null) return;
    // It left and came back through sync, with another id here
    if (await t.update(table, data, where: 'uid = ?', whereArgs: [uid]) > 0) return;
    await _notDeleted(t, uid);
    await t.insert(table, {...data, 'id': id, 'uid': uid});
  }

  Future<void> deleteTxn(int id) => deleteTxns([id]);

  /// Saves many new transactions (an import, or "Undo" after a delete, which keeps the
  /// old ids and uids). Returns them with their uids.
  /// [at]: when they were like this, if that is not now (see [importTime]).
  Future<List<Txn>> insertTxns(List<Txn> list, {DateTime? at}) async {
    final withUid = [for (final t in list) t.uid == null ? t.copyWith(uid: newUid()) : t];
    await _write((x) async {
      final now = at?.millisecondsSinceEpoch ?? _now();
      final batch = x.batch();
      for (final t in withUid) {
        _notDeletedIn(batch, t.uid);
        batch.insert('transactions', {...t.toDb(), 'updated_at': now});
      }
      await batch.commit(noResult: true);
    });
    _touched();
    return withUid;
  }

  /// The change time for entries of a backup made at [made]. With sync off it is the time of the
  /// backup: when sync is turned on later, what was edited or deleted on another device since then
  /// is newer and stays. With sync on, restoring is a change made now.
  Future<DateTime?> importTime(DateTime? made) async =>
      made == null || made.isAfter(DateTime.now()) || await getMeta('sync_on') == '1' ? null : made;

  Future<int> deleteBySource(String source) async {
    final n = await _write((t) async {
      await _buryTxns(t, 'source = ?', [source]);
      return t.delete('transactions', where: 'source = ?', whereArgs: [source]);
    });
    _touched();
    return n;
  }

  // ---------- loans ----------
  Future<List<Loan>> loans() async =>
      (await db.query('loans', orderBy: 'date_time DESC, id DESC')).map(Loan.fromDb).toList();

  /// Saves new loans (one typed in, a restored backup, or "Undo" after a delete, which keeps
  /// the old id and uid). Returns them with their ids and uids.
  /// [at]: as in [insertTxns].
  Future<List<Loan>> insertLoans(List<Loan> list, {DateTime? at}) async {
    final saved = <Loan>[];
    await _write((x) async {
      final now = at?.millisecondsSinceEpoch ?? _now();
      for (final l in list) {
        final w = l.uid == null ? l.copyWith(uid: newUid()) : l;
        await _notDeleted(x, w.uid);
        saved.add(w.copyWith(id: await x.insert('loans', {...w.toDb(), 'updated_at': now})));
      }
    });
    _touched();
    return saved;
  }

  Future<void> updateLoan(Loan l) async {
    await _write((t) => _update(t, 'loans', l.toDb(), l.id, l.uid));
    _touched();
  }

  /// Goes to the trash (see [trash]).
  Future<void> deleteLoan(int id) async {
    await _write((t) async {
      await _trashLoans(t, clock(), where: 'id = ?', args: [id]);
      await _buryLoans(t, 'id = ?', [id]);
      await t.delete('loans', where: 'id = ?', whereArgs: [id]);
    });
    _touched();
  }

  /// "Move to Loans": the transactions [txnIds] go and [loans] come, all in one step (if anything
  /// goes wrong nothing changes). False, without changing anything, if one of them is gone.
  Future<bool> moveTxnsToLoans(List<int> txnIds, List<Loan> loans) async {
    final done = await _write((t) async {
      for (final part in _parts(txnIds)) {
        final where = 'id IN (${List.filled(part.length, '?').join(',')})';
        await _buryTxns(t, where, part);
        // Leaving the transaction with an error undoes the parts before this one too.
        if (await t.delete('transactions', where: where, whereArgs: part) != part.length) throw const _EntryGone();
      }
      final now = _now();
      final batch = t.batch();
      for (final l in loans) {
        final w = l.uid == null ? l.copyWith(uid: newUid()) : l;
        _notDeletedIn(batch, w.uid);
        batch.insert('loans', {...w.toDb(), 'updated_at': now});
      }
      await batch.commit(noResult: true);
      return true;
    }).onError<_EntryGone>((_, _) => false);
    if (done) _touched();
    return done;
  }

  /// "Undo" for [moveTxnsToLoans]: the loans go, and the transactions come back with their old
  /// ids and uids.
  Future<void> undoMoveToLoans(List<int> loanIds, List<Txn> txns) async {
    await _write((t) async {
      for (final part in _parts(loanIds)) {
        final where = 'id IN (${List.filled(part.length, '?').join(',')})';
        await _buryLoans(t, where, part);
        await t.delete('loans', where: where, whereArgs: part);
      }
      final now = _now();
      final batch = t.batch();
      for (final x in txns) {
        _notDeletedIn(batch, x.uid);
        batch.insert('transactions', {...x.toDb(), 'updated_at': now});
      }
      await batch.commit(noResult: true);
    });
    _touched();
  }

  static Iterable<List<int>> _parts(List<int> ids) sync* {
    for (var i = 0; i < ids.length; i += 500) {
      yield ids.sublist(i, min(i + 500, ids.length));
    }
  }

  Future<int> deleteLoansBySource(String source) async {
    final n = await _write((t) async {
      await _buryLoans(t, 'source = ?', [source]);
      return t.delete('loans', where: 'source = ?', whereArgs: [source]);
    });
    if (n > 0) _touched();
    return n;
  }

  /// Deletes every transaction and category (before "Replace all data"), and with [loans]
  /// every loan. With sync on, the other device deletes them too. With [keepAs] they all go to
  /// the trash under that name, and [undoReplace] brings them back.
  Future<void> deleteAll({bool loans = true, String? keepAs}) async {
    await _write((t) async {
      if (keepAs != null) {
        final now = clock();
        await _trashCats(t, now, group: keepAs);
        await _trashTxns(t, now, group: keepAs);
        if (loans) await _trashLoans(t, now, group: keepAs);
      }
      await _buryTxns(t, '1 = 1', const []);
      await _buryCategories(t, '1 = 1', const []);
      await t.delete('transactions');
      await t.delete('categories');
      if (loans) {
        await _buryLoans(t, '1 = 1', const []);
        await t.delete('loans');
      }
    });
    _touched();
  }

  // ---------- trash ----------
  /// How long a deleted entry can be restored.
  static const trashDays = 30;

  Future<void> purgeTrash() => db.delete(
    'trash',
    where: 'deleted_at < ?',
    whereArgs: [clock() - const Duration(days: trashDays).inMilliseconds],
  );

  /// Everything that can be restored, the last deleted first.
  Future<List<TrashItem>> trash() async => [
    for (final r in await db.query('trash', orderBy: 'deleted_at DESC, rowid')) TrashItem.fromDb(r),
  ];

  Future<bool> hasReplaced(String group) async =>
      (await db.query('trash', columns: ['uid'], where: 'grp = ?', whereArgs: [group], limit: 1)).isNotEmpty;

  /// "Delete for good". Without [items]: everything in the trash.
  Future<void> emptyTrash([List<TrashItem>? items]) async {
    final batch = db.batch();
    if (items == null) batch.delete('trash');
    for (final i in items ?? const <TrashItem>[]) {
      batch.delete('trash', where: 'grp = ? AND uid = ?', whereArgs: [i.group, i.uid]);
    }
    await batch.commit(noResult: true);
  }

  /// [uid] is there (again): it is not a deleted record any more.
  static Future<void> _notDeleted(Transaction t, String? uid) async {
    final b = t.batch();
    _notDeletedIn(b, uid);
    await b.commit(noResult: true);
  }

  static void _notDeletedIn(Batch b, String? uid) {
    b.delete('tombstones', where: 'uid = ?', whereArgs: [uid]);
    b.delete('trash', where: "grp = '' AND uid = ?", whereArgs: [uid]);
  }

  static void _toTrash(Batch b, String uid, String kind, int now, String group, Map<String, Object?> data) => b.insert(
    'trash',
    {'grp': group, 'uid': uid, 'kind': kind, 'deleted_at': now, 'data': jsonEncode(data)},
    conflictAlgorithm: ConflictAlgorithm.replace,
  );

  /// A copy of the transactions, with the names of their categories (which may be deleted later).
  Future<void> _trashTxns(
    Transaction t,
    int now, {
    String group = '',
    String where = '1 = 1',
    List<Object?> args = const [],
  }) async {
    final rows = await t.rawQuery(
      'SELECT t.uid, t.type, t.amount, t.date_time, t.note, t.source, t.created_at, '
      'c.uid AS cat, c.name AS cat_name, c.color AS cat_color, '
      'p.uid AS parent, p.name AS parent_name, p.color AS parent_color '
      'FROM transactions t LEFT JOIN categories c ON c.id = t.category_id '
      'LEFT JOIN categories p ON p.id = c.parent_id WHERE $where AND t.uid IS NOT NULL ORDER BY t.date_time DESC, t.id DESC',
      args,
    );
    final batch = t.batch();
    for (final r in rows) {
      _toTrash(batch, r['uid'] as String, 'txn', now, group, {...r}..remove('uid'));
    }
    await batch.commit(noResult: true);
  }

  Future<void> _trashLoans(
    Transaction t,
    int now, {
    String group = '',
    String where = '1 = 1',
    List<Object?> args = const [],
  }) async {
    final batch = t.batch();
    for (final r in await t.query('loans', where: '$where AND uid IS NOT NULL', whereArgs: args)) {
      _toTrash(batch, r['uid'] as String, 'loan', now, group, _loanData(r));
    }
    await batch.commit(noResult: true);
  }

  static Map<String, Object?> _loanData(Map<String, Object?> row) => {...row}
    ..remove('id')
    ..remove('uid')
    ..remove('updated_at');

  Future<void> _trashCats(Transaction t, int now, {required String group}) async {
    final rows = await t.rawQuery(
      'SELECT c.uid, c.name, c.color, c.archived, p.uid AS parent FROM categories c '
      'LEFT JOIN categories p ON p.id = c.parent_id WHERE c.uid IS NOT NULL',
    );
    final batch = t.batch();
    for (final r in rows) {
      _toTrash(batch, r['uid'] as String, 'cat', now, group, {...r}..remove('uid'));
    }
    await batch.commit(noResult: true);
  }

  /// "Restore": puts deleted entries back with their old uids, so with sync on they come back on
  /// the other devices too. A category that was deleted meanwhile is made again.
  /// Returns how many came back.
  Future<int> restoreFromTrash(List<TrashItem> items) async {
    final n = await _write((t) async => _restore(t, items, _now()));
    _touched();
    return n;
  }

  Future<int> _restore(Transaction t, List<TrashItem> items, int now) async {
    final cats = await _CatFinder.load(t, now);
    final liveTxns = {
      for (final r in await t.query('transactions', columns: ['uid'])) r['uid'],
    };
    final loans = await t.query('loans', columns: ['uid', 'moved_from']);
    final liveLoans = {for (final r in loans) r['uid']};
    final asLoan = {for (final r in loans) ...splitUids(r['moved_from'])};
    final batch = t.batch();
    var n = 0;
    for (final i in items) {
      _notDeletedIn(batch, i.uid);
      batch.delete('trash', where: 'grp = ? AND uid = ?', whereArgs: [i.group, i.uid]);
      final d = i.data;
      if (i.kind == 'txn') {
        // There already (it came back through sync), or it lives on as a loan
        if (asLoan.contains(i.uid) || !liveTxns.add(i.uid)) continue;
        final cat = await cats.find(d);
        batch.insert('transactions', {
          for (final k in const ['type', 'amount', 'date_time', 'note', 'source', 'created_at']) k: d[k],
          'category_id': cat,
          'uid': i.uid,
          'updated_at': now,
        });
        n++;
      } else if (i.kind == 'loan') {
        if (!liveLoans.add(i.uid)) continue;
        batch.insert('loans', {...d, 'uid': i.uid, 'updated_at': now});
        n++;
      }
    }
    await batch.commit(noResult: true);
    return n;
  }

  /// "Undo" for "Replace all" (or a merge that turned entries into the loans of the file): what
  /// came with the import [group] goes, and everything it had taken away comes back. Entries added by hand since then stay. Returns how many came back.
  Future<int> undoReplace(String group) async {
    final n = await _write((t) async {
      await _buryTxns(t, 'source = ?', [group]);
      await t.delete('transactions', where: 'source = ?', whereArgs: [group]);
      await _buryLoans(t, 'source = ?', [group]);
      await t.delete('loans', where: 'source = ?', whereArgs: [group]);

      final kept = [
        for (final r in await t.query('trash', where: 'grp = ?', whereArgs: [group])) TrashItem.fromDb(r),
      ];
      final now = _now();
      final cats = kept.where((i) => i.kind == 'cat').toList();
      if (cats.isNotEmpty) await _restoreCats(t, cats, now);
      final back = await _restore(t, kept.where((i) => i.kind != 'cat').toList(), now);
      await t.delete('trash', where: 'grp = ?', whereArgs: [group]);
      return back;
    });
    _touched();
    return n;
  }

  /// The categories of before "Replace all" come back. Those made since then join the old one of
  /// the same name, and the ones nothing uses any more go.
  Future<void> _restoreCats(Transaction t, List<TrashItem> kept, int now) async {
    final before = await t.query('categories');
    final have = {for (final r in before) r['uid'] as String?: r['id'] as int};
    final id = <String, int>{};
    for (final c in kept) {
      await _notDeleted(t, c.uid);
      final row = {'name': c.data['name'], 'color': c.data['color'], 'archived': c.data['archived'], 'updated_at': now};
      final old = have[c.uid];
      if (old == null) {
        id[c.uid] = await t.insert('categories', {...row, 'uid': c.uid});
      } else {
        await t.update('categories', row, where: 'id = ?', whereArgs: [old]);
        id[c.uid] = old;
      }
    }
    for (final c in kept) {
      await t.update('categories', {'parent_id': id[c.data['parent']]}, where: 'id = ?', whereArgs: [id[c.uid]]);
    }
    // Main categories first, so their sub-categories already have the old parent.
    final since = before.where((r) => !id.containsKey(r['uid'])).toList()
      ..sort((a, b) => (a['parent_id'] == null ? 0 : 1).compareTo(b['parent_id'] == null ? 0 : 1));
    for (final r in since) {
      final now2 = (await t.query('categories', where: 'id = ?', whereArgs: [r['id']])).first;
      final parent = now2['parent_id'] as int?;
      final name = (r['name'] as String).trim().toLowerCase();
      int? same;
      for (final k in kept) {
        final kid = id[k.uid]!;
        if ((k.data['name'] as String).trim().toLowerCase() == name && id[k.data['parent']] == parent) same = kid;
      }
      if (same != null) {
        await t.update(
          'transactions',
          {'category_id': same, 'updated_at': now},
          where: 'category_id = ?',
          whereArgs: [r['id']],
        );
        await t.update(
          'categories',
          {'parent_id': same, 'updated_at': now},
          where: 'parent_id = ?',
          whereArgs: [r['id']],
        );
      }
    }
    for (final r in since.reversed) {
      final used = await t.rawQuery(
        'SELECT 1 FROM transactions WHERE category_id = ? UNION SELECT 1 FROM categories WHERE parent_id = ?',
        [r['id'], r['id']],
      );
      if (used.isNotEmpty) continue;
      await _buryCategories(t, 'id = ?', [r['id']]);
      await t.delete('categories', where: 'id = ?', whereArgs: [r['id']]);
    }
  }

  // ---------- tombstones ----------
  Future<void> _buryTxns(Transaction t, String where, List<Object?> args) =>
      _bury(t, 'transactions', 'txn', where, args);

  Future<void> _buryLoans(Transaction t, String where, List<Object?> args) => _bury(t, 'loans', 'loan', where, args);

  Future<void> _bury(Transaction t, String table, String kind, String where, List<Object?> args) async {
    final now = _now();
    final rows = await t.query(table, columns: ['uid'], where: '$where AND uid IS NOT NULL', whereArgs: args);
    final batch = t.batch();
    for (final r in rows) {
      batch.insert('tombstones', {
        'uid': r['uid'],
        'kind': kind,
        'deleted_at': now,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
  }

  Future<void> _buryCategories(Transaction t, String where, List<Object?> args, {String? mergedInto}) async {
    final now = _now();
    final rows = await t.rawQuery(
      'SELECT c.uid, c.name, c.color, c.archived, p.uid AS parent_uid FROM categories c '
      'LEFT JOIN categories p ON p.id = c.parent_id WHERE ${where.replaceAll('id', 'c.id')} AND c.uid IS NOT NULL',
      args,
    );
    final batch = t.batch();
    for (final r in rows) {
      batch.insert('tombstones', {
        'uid': r['uid'],
        'kind': 'cat',
        'deleted_at': now,
        'merged_into': mergedInto,
        'data': jsonEncode({
          'name': r['name'],
          'color': r['color'],
          'archived': r['archived'],
          'parent': r['parent_uid'],
        }),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
  }

  // ---------- sync ----------
  /// Everything on this device, as sync records (live rows and tombstones).
  Future<SyncSnapshot> exportSnapshot() async {
    final snap = SyncSnapshot();
    final cats = await db.rawQuery(
      'SELECT c.uid, c.name, c.color, c.archived, c.updated_at, p.uid AS parent_uid '
      'FROM categories c LEFT JOIN categories p ON p.id = c.parent_id',
    );
    for (final r in cats) {
      final uid = r['uid'] as String?;
      if (uid == null) continue;
      snap.cats[uid] = SyncCat(
        uid: uid,
        name: r['name'] as String,
        color: (r['color'] as int?) ?? 0xFF107552,
        archived: (r['archived'] as int? ?? 0) == 1,
        parent: r['parent_uid'] as String?,
        upd: r['updated_at'] as int? ?? 0,
      );
    }
    final txns = await db.rawQuery(
      'SELECT t.uid, t.type, t.amount, t.date_time, t.note, t.source, t.created_at, t.updated_at, '
      'c.uid AS cat_uid FROM transactions t LEFT JOIN categories c ON c.id = t.category_id',
    );
    for (final r in txns) {
      final uid = r['uid'] as String?;
      if (uid == null) continue;
      snap.txns[uid] = SyncTxn(
        uid: uid,
        type: r['type'] as int,
        amount: r['amount'] as int,
        date: r['date_time'] as int,
        cat: (r['cat_uid'] as String?) ?? SyncSnapshot.uncategorizedUid,
        note: (r['note'] as String?) ?? '',
        source: (r['source'] as String?) ?? 'manual',
        created: r['created_at'] as int,
        upd: r['updated_at'] as int? ?? 0,
      );
    }
    for (final r in await db.query('loans')) {
      final uid = r['uid'] as String?;
      if (uid == null) continue;
      snap.loans[uid] = SyncLoan(
        uid: uid,
        side: r['side'] as int,
        name: r['name'] as String,
        amount: r['amount'] as int,
        date: r['date_time'] as int,
        note: (r['note'] as String?) ?? '',
        paid: r['paid_at'] as int?,
        from: splitUids(r['moved_from']),
        source: (r['source'] as String?) ?? 'manual',
        created: r['created_at'] as int,
        upd: r['updated_at'] as int? ?? 0,
      );
    }
    for (final r in await db.query('tombstones')) {
      final uid = r['uid'] as String;
      final at = r['deleted_at'] as int;
      if (r['kind'] == 'cat') {
        if (snap.cats.containsKey(uid)) continue; // came back (should not happen)
        Map<String, Object?> d = const {};
        try {
          d = (jsonDecode((r['data'] as String?) ?? '{}') as Map).cast<String, Object?>();
        } catch (_) {}
        snap.cats[uid] = SyncCat(
          uid: uid,
          name: (d['name'] as String?) ?? '',
          color: (d['color'] as int?) ?? 0xFF107552,
          archived: d['archived'] == 1 || d['archived'] == true,
          parent: d['parent'] as String?,
          upd: at,
          del: true,
          into: r['merged_into'] as String?,
        );
      } else if (r['kind'] == 'loan') {
        if (snap.loans.containsKey(uid)) continue;
        snap.loans[uid] = SyncLoan.deleted(uid, at);
      } else {
        if (snap.txns.containsKey(uid)) continue;
        snap.txns[uid] = SyncTxn.deleted(uid, at);
      }
    }
    return snap;
  }

  /// Makes this device's data exactly [m] (the merged result of this device and Drive).
  /// Returns false, without changing anything, if something was changed on this device
  /// since [expectRevision] (the sync then starts again, so that change is not lost).
  Future<bool> applySnapshot(SyncSnapshot m, {required int expectRevision}) async {
    return db.transaction((t) async {
      if (revision != expectRevision) return false;
      final batch = t.batch();
      // categories: uid -> local id
      final localCats = {for (final r in await t.query('categories')) r['uid'] as String?: r};
      final catId = <String, int>{
        for (final e in localCats.entries)
          if (e.key != null) e.key!: e.value['id'] as int,
      };
      // 1. live categories (parents are set in step 2, once every category has an id)
      for (final c in m.cats.values.where((c) => !c.del)) {
        final row = {'name': c.name, 'color': c.color, 'archived': c.archived ? 1 : 0, 'updated_at': c.upd};
        final old = localCats[c.uid];
        if (old == null) {
          catId[c.uid] = await t.insert('categories', {...row, 'uid': c.uid});
        } else if (old['name'] != c.name ||
            old['color'] != c.color ||
            old['archived'] != row['archived'] ||
            old['updated_at'] != c.upd) {
          batch.update('categories', row, where: 'id = ?', whereArgs: [old['id']]);
        }
      }
      // 2. parents
      for (final c in m.cats.values.where((c) => !c.del)) {
        final parentId = c.parent == null ? null : catId[c.parent];
        final old = localCats[c.uid];
        if (old == null || old['parent_id'] != parentId) {
          batch.update('categories', {'parent_id': parentId}, where: 'id = ?', whereArgs: [catId[c.uid]]);
        }
      }
      // 3. transactions. What another device deleted goes to the trash here too, but not what
      // became a loan there (or stopped being one): that money is still in the books.
      final now = clock();
      final catByLocalId = {for (final r in localCats.values) r['id'] as int: r};
      final asLoan = {
        for (final l in m.loans.values)
          if (!l.del) ...l.from,
      };
      final localTxns = {for (final r in await t.query('transactions')) r['uid'] as String?: r};
      for (final x in m.txns.values) {
        final old = localTxns[x.uid];
        if (x.del) {
          if (old == null) continue;
          if (!asLoan.contains(x.uid)) {
            final c = catByLocalId[old['category_id']], p = catByLocalId[c?['parent_id']];
            _toTrash(batch, x.uid, 'txn', now, '', {
              for (final k in const ['type', 'amount', 'date_time', 'note', 'source', 'created_at']) k: old[k],
              'cat': c?['uid'],
              'cat_name': c?['name'],
              'cat_color': c?['color'],
              'parent': p?['uid'],
              'parent_name': p?['name'],
              'parent_color': p?['color'],
            });
          }
          batch.delete('transactions', where: 'id = ?', whereArgs: [old['id']]);
          continue;
        }
        final cid = catId[x.cat];
        if (cid == null) continue; // cannot happen after resolve()
        final row = {
          'type': x.type,
          'amount': x.amount,
          'date_time': x.date,
          'category_id': cid,
          'note': x.note,
          'source': x.source,
          'created_at': x.created,
          'updated_at': x.upd,
        };
        if (old == null) {
          _notDeletedIn(batch, x.uid);
          batch.insert('transactions', {...row, 'uid': x.uid});
        } else if (row.entries.any((e) => old[e.key] != e.value)) {
          batch.update('transactions', row, where: 'id = ?', whereArgs: [old['id']]);
        }
      }
      // Rows without a uid (cannot happen after the upgrade) are left alone.
      final localLoans = {for (final r in await t.query('loans')) r['uid'] as String?: r};
      for (final x in m.loans.values) {
        final old = localLoans[x.uid];
        if (x.del) {
          if (old == null) continue;
          final from = splitUids(old['moved_from']);
          if (!from.any((u) => asLoan.contains(u) || !(m.txns[u]?.del ?? true))) {
            _toTrash(batch, x.uid, 'loan', now, '', _loanData(old));
          }
          batch.delete('loans', where: 'id = ?', whereArgs: [old['id']]);
          continue;
        }
        final row = {
          'side': x.side,
          'name': x.name,
          'amount': x.amount,
          'date_time': x.date,
          'note': x.note,
          'paid_at': x.paid,
          'moved_from': x.from.join(' '),
          'source': x.source,
          'created_at': x.created,
          'updated_at': x.upd,
        };
        if (old == null) {
          _notDeletedIn(batch, x.uid);
          batch.insert('loans', {...row, 'uid': x.uid});
        } else if (row.entries.any((e) => old[e.key] != e.value)) {
          batch.update('loans', row, where: 'id = ?', whereArgs: [old['id']]);
        }
      }
      // 4. deleted categories (after their transactions moved away)
      for (final c in m.cats.values.where((c) => c.del)) {
        final old = localCats[c.uid];
        if (old != null) batch.delete('categories', where: 'id = ?', whereArgs: [old['id']]);
      }
      // 5. tombstones = the deleted records of [m]
      batch.delete('tombstones');
      for (final c in m.cats.values.where((c) => c.del)) {
        batch.insert('tombstones', {
          'uid': c.uid,
          'kind': 'cat',
          'deleted_at': c.upd,
          'merged_into': c.into,
          'data': jsonEncode({'name': c.name, 'color': c.color, 'archived': c.archived ? 1 : 0, 'parent': c.parent}),
        });
      }
      for (final x in m.txns.values.where((x) => x.del)) {
        batch.insert('tombstones', {'uid': x.uid, 'kind': 'txn', 'deleted_at': x.upd});
      }
      for (final x in m.loans.values.where((x) => x.del)) {
        batch.insert('tombstones', {'uid': x.uid, 'kind': 'loan', 'deleted_at': x.upd});
      }
      await batch.commit(noResult: true);
      _newest = max(_newest, m.newest);
      return true;
    });
  }

  /// "Use Drive's data" when sync is turned on: this device gets exactly [m], and what it had
  /// goes to the trash here. Nothing is deleted on the other devices.
  Future<void> replaceWithSnapshot(SyncSnapshot m) async {
    await _write((t) async {
      final now = clock();
      await _trashTxns(t, now);
      await _trashLoans(t, now);
      for (final table in const ['transactions', 'categories', 'loans', 'tombstones']) {
        await t.delete(table);
      }
    });
    await applySnapshot(m, expectRevision: revision);
    _touched();
  }

  /// Before the first sync. On this device only, leaving nothing behind for sync: tombstones that
  /// must not count ([deletes]) and copies of what is in Drive under another uid ([copies]) go.
  /// [bury]: transactions in Drive that are loans here; these go there too.
  Future<void> forgetRecords({
    Iterable<String> deletes = const [],
    Iterable<String> copies = const [],
    Iterable<String> bury = const [],
  }) async {
    await _write((t) async {
      final batch = t.batch();
      for (final u in bury) {
        batch.insert('tombstones', {
          'uid': u,
          'kind': 'txn',
          'deleted_at': _now(),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      for (final u in deletes) {
        batch.delete('tombstones', where: 'uid = ?', whereArgs: [u]);
      }
      for (final u in copies) {
        batch.delete('transactions', where: 'uid = ?', whereArgs: [u]);
        batch.delete('loans', where: 'uid = ?', whereArgs: [u]);
      }
      await batch.commit(noResult: true);
    });
    _touched();
  }

  // ---------- small settings ----------
  Future<String?> getMeta(String key) async {
    final r = await db.query('meta', where: 'key = ?', whereArgs: [key]);
    return r.isEmpty ? null : r.first['value'] as String?;
  }

  Future<void> setMeta(String key, String value) =>
      db.insert('meta', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);
}

/// A transaction to move into Loans is not there any more.
class _EntryGone implements Exception {
  const _EntryGone();
}

/// Finds (or makes again) the category of an entry that comes back from the trash.
class _CatFinder {
  _CatFinder._(this._t, this._now, this._live, this._into);

  static Future<_CatFinder> load(Transaction t, int now) async => _CatFinder._(
    t,
    now,
    [
      for (final r in await t.query('categories'))
        (
          id: r['id'] as int,
          uid: r['uid'] as String?,
          name: _norm(r['name'] as String),
          parent: r['parent_id'] as int?,
        ),
    ],
    {
      for (final r in await t.query('tombstones', where: 'merged_into IS NOT NULL'))
        r['uid'] as String: r['merged_into'] as String,
    },
  );

  final Transaction _t;
  final int _now;
  final List<({int id, String? uid, String name, int? parent})> _live;

  /// A category that was merged away -> the one it went into
  final Map<String, String> _into;

  static String _norm(String s) => s.trim().toLowerCase();

  Future<int> find(Map<String, Object?> d) async {
    final uid = d['cat'] as String?;
    final there = _byUid(uid);
    if (there != null) return there;
    final parentName = d['parent_name'] as String?;
    final parent = parentName == null
        ? null
        : _byUid(d['parent'] as String?) ??
              await _byNameOrNew(d['parent'] as String?, parentName, d['parent_color'], null);
    return _byNameOrNew(uid, (d['cat_name'] as String?) ?? 'Uncategorized', d['cat_color'], _mainOf(parent));
  }

  int? _byUid(String? uid) {
    var u = uid;
    for (var i = 0; i < 16 && u != null; i++) {
      for (final c in _live) {
        if (c.uid == u) return c.id;
      }
      u = _into[u];
    }
    return null;
  }

  /// Only one level: a parent that became a sub-category itself gives its own main category.
  int? _mainOf(int? id) {
    if (id == null) return null;
    return _live.firstWhere((c) => c.id == id).parent ?? id;
  }

  Future<int> _byNameOrNew(String? uid, String name, Object? color, int? parent) async {
    for (final c in _live) {
      if (c.parent == parent && c.name == _norm(name)) return c.id;
    }
    final u = uid ?? AppDatabase.newUid();
    await _t.delete('tombstones', where: 'uid = ?', whereArgs: [u]);
    final id = await _t.insert('categories', {
      'name': name,
      'color': color,
      'archived': 0,
      'parent_id': parent,
      'uid': u,
      'updated_at': _now,
    });
    _live.add((id: id, uid: u, name: _norm(name), parent: parent));
    return id;
  }
}
