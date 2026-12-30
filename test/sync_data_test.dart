import 'package:flutter_test/flutter_test.dart';
import 'package:halal_hisab/sync/sync_data.dart';

SyncCat cat(String uid, String name, int upd, {String? parent, bool del = false, String? into}) =>
    SyncCat(uid: uid, name: name, color: 1, parent: parent, upd: upd, del: del, into: into);

SyncTxn txn(String uid, String cat, int upd, {int amount = 100, String note = ''}) =>
    SyncTxn(uid: uid, type: 0, amount: amount, date: 1000, cat: cat, note: note, created: 1000, upd: upd);

void main() {
  test('the later change of the same entry wins, whichever side it is on', () {
    final a = SyncSnapshot(cats: {'c': cat('c', 'Food', 1)}, txns: {'t': txn('t', 'c', 10, amount: 100)});
    final b = SyncSnapshot(cats: {'c': cat('c', 'Food', 1)}, txns: {'t': txn('t', 'c', 20, amount: 250)});
    expect(SyncSnapshot.merge(a, b).txns['t']!.amount, 250);
    expect(SyncSnapshot.merge(b, a).txns['t']!.amount, 250);
  });

  test('different entries from both sides are all kept', () {
    final a = SyncSnapshot(cats: {'c': cat('c', 'Food', 1)}, txns: {'t1': txn('t1', 'c', 10)});
    final b = SyncSnapshot(cats: {'c': cat('c', 'Food', 1)}, txns: {'t2': txn('t2', 'c', 10)});
    final m = SyncSnapshot.merge(a, b).resolve();
    expect(m.txns.keys, unorderedEquals(['t1', 't2']));
  });

  test('a delete wins over an older edit, an edit after the delete brings it back', () {
    final deleted = SyncSnapshot(txns: {'t': SyncTxn.deleted('t', 50)});
    final older = SyncSnapshot(cats: {'c': cat('c', 'Food', 1)}, txns: {'t': txn('t', 'c', 40)});
    final newer = SyncSnapshot(cats: {'c': cat('c', 'Food', 1)}, txns: {'t': txn('t', 'c', 60)});
    expect(SyncSnapshot.merge(deleted, older).txns['t']!.del, isTrue);
    expect(SyncSnapshot.merge(deleted, newer).txns['t']!.del, isFalse);
    // same time: the delete wins on both sides
    final same = SyncSnapshot(cats: {'c': cat('c', 'Food', 1)}, txns: {'t': txn('t', 'c', 50)});
    expect(SyncSnapshot.merge(deleted, same).txns['t']!.del, isTrue);
    expect(SyncSnapshot.merge(same, deleted).txns['t']!.del, isTrue);
  });

  test('a category deleted on one side comes back if the other side still uses it', () {
    final phone = SyncSnapshot(cats: {'c': cat('c', 'Gifts', 30, del: true)});
    final pc = SyncSnapshot(cats: {'c': cat('c', 'Gifts', 10)}, txns: {'t': txn('t', 'c', 40)});
    final m = SyncSnapshot.merge(phone, pc).resolve();
    expect(m.cats['c']!.del, isFalse);
    expect(m.cats['c']!.name, 'Gifts');
    expect(m.txns['t']!.cat, 'c');
  });

  test('two categories with the same name made on each device become one', () {
    final phone = SyncSnapshot(cats: {'aaa': cat('aaa', 'Food', 1)}, txns: {'t1': txn('t1', 'aaa', 5)});
    final pc = SyncSnapshot(cats: {'bbb': cat('bbb', 'food ', 2)}, txns: {'t2': txn('t2', 'bbb', 5)});
    final m1 = SyncSnapshot.merge(phone, pc).resolve();
    final m2 = SyncSnapshot.merge(pc, phone).resolve();
    expect(m1.canonical, m2.canonical, reason: 'both devices must get the same result');
    expect(m1.cats['aaa']!.del, isFalse);
    expect(m1.cats['bbb']!.del, isTrue);
    expect(m1.cats['bbb']!.into, 'aaa');
    expect(m1.txns['t2']!.cat, 'aaa');
  });

  test('an entry added on one device into a category merged away on the other follows the merge', () {
    final phone = SyncSnapshot(
      cats: {
        'old': cat('old', 'Bajar', 20, del: true, into: 'new'),
        'new': cat('new', 'Groceries', 1),
      },
    );
    final pc = SyncSnapshot(
      cats: {'old': cat('old', 'Bajar', 1), 'new': cat('new', 'Groceries', 1)},
      txns: {'t': txn('t', 'old', 30)},
    );
    final m = SyncSnapshot.merge(phone, pc).resolve();
    expect(m.cats['old']!.del, isTrue);
    expect(m.txns['t']!.cat, 'new');
  });

  test('sub-categories: same-name subs under merged mains become one, one level only', () {
    final s = SyncSnapshot(
      cats: {
        'm1': cat('m1', 'Transport', 1),
        'm2': cat('m2', 'transport', 1),
        's1': cat('s1', 'Rickshaw', 1, parent: 'm1'),
        's2': cat('s2', 'Rickshaw', 1, parent: 'm2'),
        // made a sub-category on one device while getting its own sub on the other
        'x': cat('x', 'Bus', 1, parent: 's1'),
      },
      txns: {'t': txn('t', 's2', 1)},
    ).resolve();
    final live = s.cats.values.where((c) => !c.del).toList();
    expect(live.map((c) => c.uid), unorderedEquals(['m1', 's1', 'x']));
    expect(s.cats['x']!.parent, 'm1');
    expect(s.txns['t']!.cat, 's1');
  });

  test('a missing category becomes "Uncategorized" instead of losing the entry', () {
    final s = SyncSnapshot(txns: {'t': txn('t', 'nowhere', 1)}).resolve();
    expect(s.txns['t']!.cat, SyncSnapshot.uncategorizedUid);
    expect(s.cats[SyncSnapshot.uncategorizedUid]!.name, 'Uncategorized');
  });

  test('encode / decode round trip, and bad records are skipped', () {
    final s = SyncSnapshot(
      cats: {'c': cat('c', 'Food', 3, parent: null)},
      txns: {
        't': txn('t', 'c', 4, note: 'rice'),
        'd': SyncTxn.deleted('d', 9),
      },
    );
    final back = SyncSnapshot.decode(s.encode(by: 'phone'));
    expect(back.canonical, s.canonical);

    final bad = SyncSnapshot.decode(
      '{"format":"halal-hisab-sync","version":1,"categories":[{"uid":5}],'
      '"transactions":[{"uid":"x","upd":1,"type":7,"amount":1,"date":1,"cat":"c"}]}',
    );
    expect(bad.cats, isEmpty);
    expect(bad.txns, isEmpty);
    expect(
      () => SyncSnapshot.decode('{"format":"halal-hisab-sync","version":99}'),
      throwsA(isA<SyncFormatException>()),
    );
    expect(() => SyncSnapshot.decode('not json'), throwsA(isA<SyncFormatException>()));
  });

  group('loans', () {
    SyncLoan loan(String uid, int upd, {int? paid}) =>
        SyncLoan(uid: uid, side: 0, name: 'Karim', amount: 500, date: 1000, paid: paid, created: 1000, upd: upd);

    test('the later change wins, a delete stays deleted, and nothing is lost', () {
      final a = SyncSnapshot(loans: {'l': loan('l', 10), 'x': SyncLoan.deleted('x', 50), 'only a': loan('only a', 1)});
      final b = SyncSnapshot(loans: {'l': loan('l', 20, paid: 9000), 'x': loan('x', 40)});
      for (final m in [SyncSnapshot.merge(a, b).resolve(), SyncSnapshot.merge(b, a).resolve()]) {
        expect(m.loans['l']!.paid, 9000);
        expect(m.loans['x']!.del, isTrue);
        expect(m.liveLoanCount, 2);
      }
      expect(SyncSnapshot(loans: {'l': loan('l', 1)}).entryCount, 1);
    });

    test('a file without loans is the same as before; with loans, older apps are told to update', () {
      final s = SyncSnapshot(cats: {'c': cat('c', 'Food', 1)}, txns: {'t': txn('t', 'c', 10)});
      // Exactly what the version before loans wrote (so nothing is sent again after an update).
      expect(
        s.encode(by: 'phone'),
        '{"format":"halal-hisab-sync","version":1,"by":"phone",'
        '"categories":[{"uid":"c","name":"Food","color":1,"upd":1}],'
        '"transactions":[{"uid":"t","type":0,"amount":100,"date":1000,"cat":"c","created":1000,"upd":10}]}',
      );
      // That version stops at anything above 1, instead of writing the file back without the loans.
      s.loans['l'] = loan('l', 5, paid: 7);
      expect(s.encode(), contains('"version":2'));
      expect(SyncSnapshot.decode(s.encode()).canonical, s.canonical);
      // Also when the only loan was deleted (the other devices still need to hear about it).
      s.loans['l'] = SyncLoan.deleted('l', 6);
      expect(s.encode(), contains('"version":2'));
      expect(SyncSnapshot.decode(s.encode()).loans['l']!.del, isTrue);
    });

    test('bad loan records are skipped', () {
      final s = SyncSnapshot.decode(
        '{"format":"halal-hisab-sync","version":2,"loans":[{"uid":"a","upd":1,"side":5,"name":"x","amount":1,"date":1},'
        '{"uid":"b","upd":1,"side":1,"name":"ok","amount":1,"date":1},7]}',
      );
      expect(s.loans.keys, ['b']);
    });
  });
}
