/// Turning ordinary entries (kept in a "Lend" category, for example) into loans.
///
/// Money that came in becomes a loan "Taken", money that went out one "Given", on the same day
/// and with the same amount. A repayment (the same amount going the other way later) joins the
/// loan it belongs to as its paid day. Either way every balance, of any period, stays the same.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../data/models.dart';
import 'loan_day.dart';

class LoanDraft {
  LoanDraft(this.entry, {required this.name, required this.nameIsGuess}) : side = sideOf(entry);

  /// The entry that becomes the loan.
  final Txn entry;

  /// The later entry that paid it back, if there is one.
  Txn? back;
  String name;

  /// The entry had no note: [name] is only the category's name.
  bool nameIsGuess;
  LoanSide side;

  /// Ticked: it will be moved.
  bool on = true;

  static LoanSide sideOf(Txn t) => t.type == TxType.credit ? LoanSide.taken : LoanSide.given;

  List<Txn> get entries => [entry, ?back];

  /// What the entries did to the balance (over all time).
  int get entryBalance => entries.fold(0, (s, t) => s + t.signedAmount);

  /// The notes as they were typed, so nothing is lost when [name] is only a part of one (or
  /// was changed). Empty when the name already says it all.
  String get note {
    final notes = <String>{for (final t in entries) t.note.trim()}..remove('');
    return notes.length == 1 && notes.first == name.trim() ? '' : notes.join(' · ');
  }

  Loan toLoan() => Loan(
    uid: loanUid(entry),
    from: [for (final t in entries) ?t.uid],
    side: side,
    name: name.trim(),
    amount: entry.amount,
    date: loanDay(entry.dateTime),
    paidAt: back == null ? null : loanDay(back!.dateTime),
    note: note,
    source: entry.source,
    createdAt: entry.createdAt,
  );

  /// Always the same for the same entry: if it is moved on two devices before they sync, they
  /// make one loan, not two.
  static String? loanUid(Txn t) => t.uid == null ? null : md5.convert(utf8.encode('loan:${t.uid}')).toString();
}

/// Who the note is about: the part before the first comma, bracket, dash…, or the whole note.
String nameFromNote(String note) {
  final first = note
      .split(RegExp(r'[,;:|(\n।]|\s[-–—]\s'))
      .map((s) => s.trim())
      .firstWhere((s) => s.isNotEmpty, orElse: () => '');
  return first.length > 100 ? first.substring(0, 100) : first;
}

/// The list to check before moving [entries], newest first. An entry joins an earlier one as its
/// repayment by itself only when both the amount and the name are the same.
class LoanDrafts {
  /// [categoryName] is the name of an entry that has no note.
  LoanDrafts(Iterable<Txn> entries, {required this.categoryName}) {
    final oldestFirst = [...entries]..sort(_byDay);
    for (final t in oldestFirst) {
      final d = _draft(t);
      final loan = d.nameIsGuess
          ? null
          : list.where((o) => !o.nameIsGuess && _sameName(o, d) && _paysBack(o, d)).firstOrNull;
      if (loan != null) {
        loan.back = t;
      } else {
        list.add(d);
      }
    }
    _sort();
  }

  final String Function(Txn) categoryName;
  final List<LoanDraft> list = [];

  Iterable<LoanDraft> get chosen => list.where((d) => d.on);

  static int _byDay(Txn a, Txn b) {
    final c = a.dateTime.compareTo(b.dateTime);
    return c != 0 ? c : (a.id ?? 0).compareTo(b.id ?? 0);
  }

  void _sort() => list.sort((a, b) => _byDay(b.entry, a.entry));

  LoanDraft _draft(Txn t) {
    final name = nameFromNote(t.note);
    return LoanDraft(t, name: name.isEmpty ? categoryName(t) : name, nameIsGuess: name.isEmpty);
  }

  static bool _sameName(LoanDraft a, LoanDraft b) => a.name.trim().toLowerCase() == b.name.trim().toLowerCase();

  /// Can [o] be the repayment of [loan]? The same amount the other way, on the same day or later.
  static bool _paysBack(LoanDraft loan, LoanDraft o) =>
      !identical(loan, o) &&
      loan.back == null &&
      o.back == null &&
      loan.entry.type != o.entry.type &&
      loan.entry.amount == o.entry.amount &&
      _byDay(loan.entry, o.entry) < 0;

  /// An entry that looks like the repayment of [d] though the name is different: the person decides.
  LoanDraft? possibleRepayment(LoanDraft d) {
    LoanDraft? best;
    for (final o in list) {
      if (_paysBack(d, o) && (best == null || _byDay(o.entry, best.entry) < 0)) best = o;
    }
    return best;
  }

  /// The same name also has money going the other way, with another amount: maybe a part
  /// repayment. It becomes a loan of its own on the other side.
  bool hasOtherWay(LoanDraft d) =>
      !d.nameIsGuess &&
      d.back == null &&
      list.any((o) => o.back == null && o.entry.type != d.entry.type && !o.nameIsGuess && _sameName(o, d));

  void join(LoanDraft loan, LoanDraft repayment) {
    loan
      ..back = repayment.entry
      ..side = LoanDraft.sideOf(loan.entry);
    list.remove(repayment);
  }

  void split(LoanDraft loan) {
    final t = loan.back;
    if (t == null) return;
    loan.back = null;
    list.add(_draft(t)..on = loan.on);
    _sort();
  }
}
