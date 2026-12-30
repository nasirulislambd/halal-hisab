import 'dart:convert';
import 'dart:math';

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

  static const _version = 6;

  /// Goes up with every change made on this device (not with changes that came from sync).
  int revision = 0;

  /// Called after every change made on this device (sync uses it to send changes soon).
  void Function()? onLocalChange;

  void _touched() {
    revision++;
    onLocalChange?.call();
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

  static int _now() => DateTime.now().millisecondsSinceEpoch;

  static Future<AppDatabase> open({String fileName = 'halal_hisab.db'}) async {
    final dir = await getDatabasesPath();
    final db = await openDatabase(
      p.join(dir, fileName),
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
    final id = await db.transaction((t) async {
      await t.delete('tombstones', where: 'uid = ?', whereArgs: [saved.uid]);
      return t.insert('categories', {...saved.toDb(), 'updated_at': _now()});
    });
    _touched();
    return saved.copyWith(id: id);
  }

  Future<void> updateCategory(TxCategory c) async {
    await db.update(
      'categories',
      {...c.toDb()..remove('uid'), 'updated_at': _now()},
      where: 'id = ?',
      whereArgs: [c.id],
    );
    _touched();
  }

  Future<void> deleteCategory(int id) async {
    await db.transaction((t) async {
      await _buryCategories(t, 'id = ?', [id]);
      await t.delete('categories', where: 'id = ?', whereArgs: [id]);
    });
    _touched();
  }

  /// Moves every transaction of [fromId] into [intoId], then deletes [fromId].
  /// Sub-categories of [fromId] (if any) move under [subsInto].
  Future<void> mergeCategory(int fromId, int intoId, {int? subsInto}) async {
    await db.transaction((t) async {
      final now = _now();
      await t.update(
        'transactions',
        {'category_id': intoId, 'updated_at': now},
        where: 'category_id = ?',
        whereArgs: [fromId],
      );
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

  /// Makes [id] a sub-category of [parentId] (null = main category). Its own sub-categories,
  /// if any, move under [parentId] too, so there is only ever one level.
  Future<void> setParent(int id, int? parentId) async {
    await db.transaction((t) async {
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
    await db.transaction((t) async {
      final now = _now();
      final batch = t.batch();
      txnToCategory.forEach((txnId, catId) {
        batch.update('transactions', {'category_id': catId, 'updated_at': now}, where: 'id = ?', whereArgs: [txnId]);
      });
      await batch.commit(noResult: true);
    });
    _touched();
  }

  Future<void> deleteTxns(List<int> ids) async {
    await db.transaction((t) async {
      for (var i = 0; i < ids.length; i += 500) {
        final part = ids.sublist(i, min(i + 500, ids.length));
        final where = 'id IN (${List.filled(part.length, '?').join(',')})';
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
    final id = await db.transaction((x) async {
      await x.delete('tombstones', where: 'uid = ?', whereArgs: [saved.uid]);
      return x.insert('transactions', {...saved.toDb(), 'updated_at': _now()});
    });
    _touched();
    return saved.copyWith(id: id);
  }

  Future<void> updateTxn(Txn t) async {
    await db.update(
      'transactions',
      {...t.toDb()..remove('uid'), 'updated_at': _now()},
      where: 'id = ?',
      whereArgs: [t.id],
    );
    _touched();
  }

  Future<void> deleteTxn(int id) => deleteTxns([id]);

  /// Saves many new transactions (an import, or "Undo" after a delete, which keeps the
  /// old ids and uids). Returns them with their uids.
  Future<List<Txn>> insertTxns(List<Txn> list) async {
    final withUid = [for (final t in list) t.uid == null ? t.copyWith(uid: newUid()) : t];
    await db.transaction((x) async {
      final now = _now();
      final batch = x.batch();
      for (final t in withUid) {
        batch.delete('tombstones', where: 'uid = ?', whereArgs: [t.uid]);
        batch.insert('transactions', {...t.toDb(), 'updated_at': now});
      }
      await batch.commit(noResult: true);
    });
    _touched();
    return withUid;
  }

  Future<int> deleteBySource(String source) async {
    final n = await db.transaction((t) async {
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
  Future<List<Loan>> insertLoans(List<Loan> list) async {
    final saved = <Loan>[];
    await db.transaction((x) async {
      final now = _now();
      for (final l in list) {
        final w = l.uid == null ? l.copyWith(uid: newUid()) : l;
        await x.delete('tombstones', where: 'uid = ?', whereArgs: [w.uid]);
        saved.add(w.copyWith(id: await x.insert('loans', {...w.toDb(), 'updated_at': now})));
      }
    });
    _touched();
    return saved;
  }

  Future<void> updateLoan(Loan l) async {
    await db.update(
      'loans',
      {...l.toDb()..remove('uid'), 'updated_at': _now()},
      where: 'id = ?',
      whereArgs: [l.id],
    );
    _touched();
  }

  Future<void> deleteLoan(int id) async {
    await db.transaction((t) async {
      await _buryLoans(t, 'id = ?', [id]);
      await t.delete('loans', where: 'id = ?', whereArgs: [id]);
    });
    _touched();
  }

  /// "Move to Loans": the transactions [txnIds] go and [loans] come, all in one step (if anything
  /// goes wrong nothing changes). False, without changing anything, if one of them is gone.
  Future<bool> moveTxnsToLoans(List<int> txnIds, List<Loan> loans) async {
    final done = await db.transaction((t) async {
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
        batch.delete('tombstones', where: 'uid = ?', whereArgs: [w.uid]);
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
    await db.transaction((t) async {
      for (final part in _parts(loanIds)) {
        final where = 'id IN (${List.filled(part.length, '?').join(',')})';
        await _buryLoans(t, where, part);
        await t.delete('loans', where: where, whereArgs: part);
      }
      final now = _now();
      final batch = t.batch();
      for (final x in txns) {
        batch.delete('tombstones', where: 'uid = ?', whereArgs: [x.uid]);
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
    final n = await db.transaction((t) async {
      await _buryLoans(t, 'source = ?', [source]);
      return t.delete('loans', where: 'source = ?', whereArgs: [source]);
    });
    if (n > 0) _touched();
    return n;
  }

  /// Deletes every transaction and category (before "Replace all data"), and with [loans]
  /// every loan. With sync on, the other device deletes them too.
  Future<void> deleteAll({bool loans = true}) async {
    await db.transaction((t) async {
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
      // 3. transactions
      final localTxns = {for (final r in await t.query('transactions')) r['uid'] as String?: r};
      for (final x in m.txns.values) {
        final old = localTxns[x.uid];
        if (x.del) {
          if (old != null) batch.delete('transactions', where: 'id = ?', whereArgs: [old['id']]);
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
          if (old != null) batch.delete('loans', where: 'id = ?', whereArgs: [old['id']]);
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
      return true;
    });
  }

  /// Empties this device only, leaving no tombstones ("Use the data in Drive" when sync
  /// is turned on for the first time). The other device is not affected.
  Future<void> wipeLocalOnly() async {
    await db.transaction((t) async {
      await t.delete('transactions');
      await t.delete('categories');
      await t.delete('loans');
      await t.delete('tombstones');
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
