/// The data that Google Drive sync keeps in one file in Drive, and how two copies of it
/// (this device's and the one in Drive) are combined.
///
/// Every category, transaction and loan is a record with a [uid] that is the same on every
/// device and an `upd` time (when it was last changed). A deleted record stays as a
/// tombstone (`del`), so the other device deletes it too.
///
/// Combining (see [SyncSnapshot.merge]) keeps, for each uid, the newest version: if the
/// same entry was changed on both devices before they synced, the later change wins. Then
/// [SyncSnapshot.resolve] repairs what two devices can break together, the same way on
/// every device:
/// * a transaction whose category was deleted on the other device brings the category back;
/// * two categories with the same name (made separately on each device) become one;
/// * a category merged into another on one device takes the other device's new entries with it;
/// * entries moved into Loans on one device do not stay (or come back) as transactions too.
library;

import 'dart:convert';

class SyncCat {
  SyncCat({
    required this.uid,
    required this.name,
    required this.color,
    this.archived = false,
    this.parent,
    required this.upd,
    this.del = false,
    this.into,
  });

  final String uid;
  final String name;
  final int color;
  final bool archived;

  /// uid of the main category (null = this is a main category)
  final String? parent;
  final int upd;
  final bool del;

  /// For a deleted category: the category it was merged into.
  final String? into;

  SyncCat copyWith({
    String? parent,
    bool clearParent = false,
    int? upd,
    bool? del,
    String? into,
    bool clearInto = false,
  }) => SyncCat(
    uid: uid,
    name: name,
    color: color,
    archived: archived,
    parent: clearParent ? null : (parent ?? this.parent),
    upd: upd ?? this.upd,
    del: del ?? this.del,
    into: clearInto ? null : (into ?? this.into),
  );

  Map<String, Object?> toJson() => {
    'uid': uid,
    'name': name,
    'color': color,
    if (archived) 'archived': true,
    if (parent != null) 'parent': parent,
    'upd': upd,
    if (del) 'del': true,
    if (into != null) 'into': into,
  };

  static SyncCat? fromJson(Object? j) {
    if (j is! Map) return null;
    final uid = j['uid'], name = j['name'], color = j['color'], upd = j['upd'];
    if (uid is! String || uid.isEmpty || uid.length > 64 || name is! String || upd is! int) return null;
    return SyncCat(
      uid: uid,
      name: name.length > 200 ? name.substring(0, 200) : name,
      color: color is int ? color : 0xFF107552,
      archived: j['archived'] == true,
      parent: j['parent'] is String ? j['parent'] as String : null,
      upd: upd,
      del: j['del'] == true,
      into: j['into'] is String ? j['into'] as String : null,
    );
  }
}

class SyncTxn {
  SyncTxn({
    required this.uid,
    required this.type,
    required this.amount,
    required this.date,
    required this.cat,
    this.note = '',
    this.source = 'manual',
    required this.created,
    required this.upd,
    this.del = false,
  });

  SyncTxn.deleted(this.uid, this.upd)
    : type = 0,
      amount = 0,
      date = 0,
      cat = '',
      note = '',
      source = '',
      created = 0,
      del = true;

  final String uid;

  /// 0 = expense, 1 = income (same as the database)
  final int type;

  /// paisa, always positive
  final int amount;

  /// milliseconds since 1970
  final int date;

  /// category uid
  final String cat;
  final String note;
  final String source;
  final int created;
  final int upd;
  final bool del;

  SyncTxn copyWith({String? cat, int? upd}) => SyncTxn(
    uid: uid,
    type: type,
    amount: amount,
    date: date,
    cat: cat ?? this.cat,
    note: note,
    source: source,
    created: created,
    upd: upd ?? this.upd,
    del: del,
  );

  Map<String, Object?> toJson() => del
      ? {'uid': uid, 'upd': upd, 'del': true}
      : {
          'uid': uid,
          'type': type,
          'amount': amount,
          'date': date,
          'cat': cat,
          if (note.isNotEmpty) 'note': note,
          if (source != 'manual') 'source': source,
          'created': created,
          'upd': upd,
        };

  static SyncTxn? fromJson(Object? j) {
    if (j is! Map) return null;
    final uid = j['uid'], upd = j['upd'];
    if (uid is! String || uid.isEmpty || uid.length > 64 || upd is! int) return null;
    if (j['del'] == true) return SyncTxn.deleted(uid, upd);
    final type = j['type'], amount = j['amount'], date = j['date'], cat = j['cat'], created = j['created'];
    if (type is! int || amount is! int || date is! int || cat is! String) return null;
    if (amount < 0 || (type != 0 && type != 1)) return null;
    final note = j['note'] is String ? j['note'] as String : '';
    return SyncTxn(
      uid: uid,
      type: type,
      amount: amount,
      date: date,
      cat: cat,
      note: note.length > 2000 ? note.substring(0, 2000) : note,
      source: j['source'] is String ? j['source'] as String : 'manual',
      created: created is int ? created : date,
      upd: upd,
    );
  }
}

class SyncLoan {
  SyncLoan({
    required this.uid,
    required this.side,
    required this.name,
    required this.amount,
    required this.date,
    this.note = '',
    this.paid,
    this.from = const [],
    this.source = 'manual',
    required this.created,
    required this.upd,
    this.del = false,
  });

  SyncLoan.deleted(this.uid, this.upd)
    : side = 0,
      name = '',
      amount = 0,
      date = 0,
      note = '',
      paid = null,
      from = const [],
      source = '',
      created = 0,
      del = true;

  final String uid;

  /// 0 = taken, 1 = given (same as the database)
  final int side;
  final String name;

  /// paisa, always positive
  final int amount;

  /// milliseconds since 1970
  final int date;
  final String note;

  /// When it was paid back (null = not yet)
  final int? paid;

  /// uids of the transactions it was made from ("Move to Loans")
  final List<String> from;
  final String source;
  final int created;
  final int upd;
  final bool del;

  Map<String, Object?> toJson() => del
      ? {'uid': uid, 'upd': upd, 'del': true}
      : {
          'uid': uid,
          'side': side,
          'name': name,
          'amount': amount,
          'date': date,
          if (note.isNotEmpty) 'note': note,
          if (paid != null) 'paid': paid,
          if (from.isNotEmpty) 'from': from,
          if (source != 'manual') 'source': source,
          'created': created,
          'upd': upd,
        };

  static SyncLoan? fromJson(Object? j) {
    if (j is! Map) return null;
    final uid = j['uid'], upd = j['upd'];
    if (uid is! String || uid.isEmpty || uid.length > 64 || upd is! int) return null;
    if (j['del'] == true) return SyncLoan.deleted(uid, upd);
    final side = j['side'], name = j['name'], amount = j['amount'], date = j['date'], created = j['created'];
    if (side is! int || name is! String || amount is! int || date is! int) return null;
    if (amount < 0 || (side != 0 && side != 1)) return null;
    final note = j['note'] is String ? j['note'] as String : '';
    return SyncLoan(
      uid: uid,
      side: side,
      name: name.length > 200 ? name.substring(0, 200) : name,
      amount: amount,
      date: date,
      note: note.length > 2000 ? note.substring(0, 2000) : note,
      paid: j['paid'] is int ? j['paid'] as int : null,
      from: [
        for (final u in j['from'] is List ? j['from'] as List : const [])
          if (u is String && RegExp(r'^\S{1,64}$').hasMatch(u)) u,
      ],
      source: j['source'] is String ? j['source'] as String : 'manual',
      created: created is int ? created : date,
      upd: upd,
    );
  }
}

class SyncFormatException implements Exception {
  SyncFormatException(this.message, {this.tooNew = false, this.damaged = false});
  final String message;

  /// Cannot be read at all: empty, or cut off.
  final bool damaged;

  /// Made by a newer version of the app.
  final bool tooNew;
  @override
  String toString() => message;
}

class SyncSnapshot {
  SyncSnapshot({Map<String, SyncCat>? cats, Map<String, SyncTxn>? txns, Map<String, SyncLoan>? loans})
    : cats = cats ?? {},
      txns = txns ?? {},
      loans = loans ?? {};

  final Map<String, SyncCat> cats;
  final Map<String, SyncTxn> txns;
  final Map<String, SyncLoan> loans;

  static const format = 'halal-hisab-sync';

  /// The newest file this app can read. 2 = has loans.
  static const version = 2;

  /// A file is marked 2 only once there is a loan in it. An app from before loans would
  /// read the file, leave the loans out and write it back without them, so it has to stop
  /// and ask for an update instead. Without loans nothing changes for it.
  int get _fileVersion => loans.isEmpty ? 1 : 2;

  /// Used if a transaction points to a category that exists nowhere (should never happen).
  static const uncategorizedUid = 'uncategorized';

  int get liveTxnCount => txns.values.where((t) => !t.del).length;

  /// The time of the last change in it.
  int get newest => [
    for (final c in cats.values) c.upd,
    for (final t in txns.values) t.upd,
    for (final l in loans.values) l.upd,
  ].fold(0, (a, b) => a > b ? a : b);

  int get liveCatCount => cats.values.where((c) => !c.del).length;
  int get liveLoanCount => loans.values.where((l) => !l.del).length;

  /// How many entries it has: transactions and loans.
  int get entryCount => liveTxnCount + liveLoanCount;

  /// The same data always gives the same text (records sorted by uid), so two copies
  /// can be compared and hashed.
  String encode({String? by}) {
    final c = cats.keys.toList()..sort();
    final t = txns.keys.toList()..sort();
    final l = loans.keys.toList()..sort();
    return jsonEncode({
      'format': format,
      'version': _fileVersion,
      'by': ?by,
      'categories': [for (final k in c) cats[k]!.toJson()],
      'transactions': [for (final k in t) txns[k]!.toJson()],
      if (l.isNotEmpty) 'loans': [for (final k in l) loans[k]!.toJson()],
    });
  }

  /// Only the data (not who wrote it), to see whether two copies are the same.
  String get canonical => encode();

  static SyncSnapshot decode(String text) {
    Object? j;
    try {
      j = jsonDecode(text);
    } catch (_) {
      throw SyncFormatException('The sync file in Drive is damaged', damaged: true);
    }
    if (j is! Map || j['format'] != format) throw SyncFormatException('Not a Halal Hisab sync file');
    final v = j['version'];
    if (v is int && v > version) {
      throw SyncFormatException('The sync file was made by a newer version of the app', tooNew: true);
    }
    final s = SyncSnapshot();
    for (final x in (j['categories'] as List?) ?? const []) {
      final c = SyncCat.fromJson(x);
      if (c != null) s.cats[c.uid] = c;
    }
    for (final x in (j['transactions'] as List?) ?? const []) {
      final t = SyncTxn.fromJson(x);
      if (t != null) s.txns[t.uid] = t;
    }
    for (final x in (j['loans'] as List?) ?? const []) {
      final l = SyncLoan.fromJson(x);
      if (l != null) s.loans[l.uid] = l;
    }
    return s;
  }

  // ------------------------------------------------------------ combining

  /// For each uid, the newer version. On the same time a delete wins, then the larger
  /// text, so every device picks the same one.
  static SyncSnapshot merge(SyncSnapshot a, SyncSnapshot b) {
    T pick<T>(T? x, T? y, int Function(T) upd, bool Function(T) del, Object? Function(T) json) {
      if (x == null) return y as T;
      if (y == null) return x;
      final ux = upd(x), uy = upd(y);
      if (ux != uy) return ux > uy ? x : y;
      if (del(x) != del(y)) return del(x) ? x : y;
      return jsonEncode(json(x)).compareTo(jsonEncode(json(y))) >= 0 ? x : y;
    }

    final out = SyncSnapshot();
    for (final k in {...a.cats.keys, ...b.cats.keys}) {
      out.cats[k] = pick<SyncCat>(a.cats[k], b.cats[k], (c) => c.upd, (c) => c.del, (c) => c.toJson());
    }
    for (final k in {...a.txns.keys, ...b.txns.keys}) {
      out.txns[k] = pick<SyncTxn>(a.txns[k], b.txns[k], (t) => t.upd, (t) => t.del, (t) => t.toJson());
    }
    for (final k in {...a.loans.keys, ...b.loans.keys}) {
      out.loans[k] = pick<SyncLoan>(a.loans[k], b.loans[k], (l) => l.upd, (l) => l.del, (l) => l.toJson());
    }
    return out;
  }

  /// Repairs links between records (see the top of this file). Changes this snapshot
  /// and returns it. Each repair raises the record's time by 1 ms, so the repaired
  /// version wins over the old one on every device.
  SyncSnapshot resolve() {
    for (var round = 0; round < 8; round++) {
      if (!_resolveOnce()) break;
    }
    return this;
  }

  /// What this device ([here]) and Drive ([there]) both have, but as separate records: typed,
  /// imported or restored on each before sync was turned on. Only an entry that the other side has
  /// never seen counts, and each one pairs with one at most: two equal entries on one side and one
  /// on the other are one pair and one more.
  static SyncTwins twins(SyncSnapshot here, SyncSnapshot there) {
    final out = SyncTwins();
    final hereTxns = [
      for (final t in here.txns.values)
        if (!t.del && !there.txns.containsKey(t.uid)) t,
    ];
    final thereTxns = [
      for (final t in there.txns.values)
        if (!t.del && !here.txns.containsKey(t.uid)) t,
    ];
    final hereLoans = [
      for (final l in here.loans.values)
        if (!l.del && !there.loans.containsKey(l.uid)) l,
    ];
    final thereLoans = [
      for (final l in there.loans.values)
        if (!l.del && !here.loans.containsKey(l.uid)) l,
    ];
    _pairs(hereTxns, thereTxns, here._txnKey, there._txnKey, (a, b) => out.here.add(a.uid));
    _pairs(hereLoans, thereLoans, _loanKey, _loanKey, (a, b) => out.here.add(a.uid));

    // Moved into Loans on one side, still transactions on the other: the loan stays.
    final hereLeft = hereTxns.where((t) => !out.here.contains(t.uid)).toList();
    for (final l in thereLoans) {
      if (l.from.isEmpty || l.from.any(here.txns.containsKey)) continue;
      out.here.addAll(_takeMoved(l, hereLeft).map((t) => t.uid));
    }
    final thereLeft = [...thereTxns];
    _pairs(hereTxns, thereTxns, here._txnKey, there._txnKey, (a, b) => thereLeft.remove(b));
    for (final l in hereLoans) {
      if (out.here.contains(l.uid) || l.from.isEmpty || l.from.any(there.txns.containsKey)) continue;
      out.there.addAll(_takeMoved(l, thereLeft).map((t) => t.uid));
    }
    return out;
  }

  static void _pairs<T>(
    List<T> a,
    List<T> b,
    String Function(T) keyA,
    String Function(T) keyB,
    void Function(T, T) on,
  ) {
    final left = <String, List<T>>{};
    for (final y in b) {
      (left[keyB(y)] ??= []).add(y);
    }
    for (final x in a) {
      final l = left[keyA(x)];
      if (l != null && l.isNotEmpty) on(x, l.removeAt(0));
    }
  }

  static String _day(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${d.year}-${d.month}-${d.day}';
  }

  static String _norm(String s) => s.trim().toLowerCase();

  String _txnKey(SyncTxn t) {
    final c = cats[t.cat], p = cats[c?.parent];
    return jsonEncode([t.type, t.amount, t.date ~/ 60000, _norm(p?.name ?? ''), _norm(c?.name ?? ''), _norm(t.note)]);
  }

  static String _loanKey(SyncLoan l) =>
      jsonEncode([l.side, l.amount, _day(l.date), l.paid == null ? '' : _day(l.paid!), _norm(l.name), _norm(l.note)]);

  /// The transactions in [left] that became [l], taken out of [left]. All of them or none: a loan
  /// joined with its repayment stands for two.
  static List<SyncTxn> _takeMoved(SyncLoan l, List<SyncTxn> left) {
    final name = _norm(l.name), text = l.note.toLowerCase();
    SyncTxn? find(int type, int day) => left
        .where(
          (t) =>
              t.type == type &&
              t.amount == l.amount &&
              _day(t.date) == _day(day) &&
              (t.note.trim().isEmpty || _norm(t.note) == name || text.contains(_norm(t.note))),
        )
        .firstOrNull;
    final first = find(l.side == 0 ? 1 : 0, l.date);
    if (first == null) return const [];
    if (l.from.length < 2 || l.paid == null) {
      left.remove(first);
      return [first];
    }
    final back = find(l.side == 0 ? 0 : 1, l.paid!);
    if (back == null) return const [];
    left
      ..remove(first)
      ..remove(back);
    return [first, back];
  }

  /// Follows "merged into" links to the category that is left.
  String _target(String uid) {
    var u = uid;
    for (var i = 0; i < 16; i++) {
      final c = cats[u];
      if (c == null || !c.del || c.into == null || c.into == u) return u;
      u = c.into!;
    }
    return u;
  }

  void _revive(String uid) {
    final c = cats[uid];
    if (c != null && c.del) cats[uid] = c.copyWith(del: false, clearInto: true, upd: c.upd + 1);
  }

  /// The same money is never both a transaction and a loan. That can happen when a transaction is
  /// moved into Loans on one device and edited on the other, or moved on both (once joined with
  /// its repayment, once not), before they sync. The loan stays; undoing the move deletes the loan,
  /// so then the transactions stay.
  bool _resolveMoved() {
    var changed = false;
    final moved = loans.values.where((l) => !l.del && l.from.isNotEmpty).toList()
      ..sort((a, b) {
        final c = b.from.length.compareTo(a.from.length);
        return c != 0 ? c : a.uid.compareTo(b.uid);
      });
    final taken = <String>{};
    for (final l in moved) {
      if (l.from.every(taken.contains)) {
        loans[l.uid] = SyncLoan.deleted(l.uid, l.upd + 1);
        changed = true;
        continue;
      }
      taken.addAll(l.from);
      for (final u in l.from) {
        final t = txns[u];
        if (t != null && !t.del) {
          txns[u] = SyncTxn.deleted(u, t.upd + 1);
          changed = true;
        }
      }
    }
    return changed;
  }

  bool _resolveOnce() {
    var changed = _resolveMoved();

    // 1. Transactions point to a live category.
    for (final t in txns.values.toList()) {
      if (t.del) continue;
      var target = _target(t.cat);
      if (!cats.containsKey(target)) {
        target = uncategorizedUid;
        cats[target] ??= SyncCat(uid: target, name: 'Uncategorized', color: 0xFF7C8B84, upd: 0);
      }
      if (cats[target]!.del) {
        _revive(target);
        changed = true;
      }
      if (target != t.cat) {
        txns[t.uid] = t.copyWith(cat: target, upd: t.upd + 1);
        changed = true;
      }
    }

    // 2. A live sub-category points to a live main category (one level only).
    for (final c in cats.values.toList()) {
      if (c.del || c.parent == null) continue;
      var p = _target(c.parent!);
      final pc = cats[p];
      String? want = p;
      if (pc == null || p == c.uid) {
        want = null;
      } else if (pc.parent != null) {
        // its parent became a sub-category on the other device: go one level up
        final up = _target(pc.parent!);
        want = (up == c.uid || !cats.containsKey(up)) ? null : up;
        p = up;
      }
      if (want != null && cats[want]!.del) {
        _revive(want);
        changed = true;
      }
      if (want != c.parent) {
        cats[c.uid] = c.copyWith(parent: want, clearParent: want == null, upd: c.upd + 1);
        changed = true;
      }
    }

    // 3. Two live categories with the same name in the same place become one
    //    (the one with the smaller uid stays, on every device).
    final groups = <String, List<SyncCat>>{};
    for (final c in cats.values) {
      if (c.del) continue;
      (groups['${c.parent ?? ''}\u0000${c.name.trim().toLowerCase()}'] ??= []).add(c);
    }
    for (final g in groups.values) {
      if (g.length < 2) continue;
      g.sort((a, b) => a.uid.compareTo(b.uid));
      for (final dup in g.skip(1)) {
        cats[dup.uid] = dup.copyWith(del: true, into: g.first.uid, upd: dup.upd + 1);
        changed = true;
      }
    }
    return changed;
  }
}

/// The same money as separate records on both sides (see [SyncSnapshot.twins]).
class SyncTwins {
  /// Records of this device that Drive has too
  final here = <String>{};

  /// Transactions in Drive that are loans on this device
  final there = <String>{};

  int get count => here.length + there.length;
}
