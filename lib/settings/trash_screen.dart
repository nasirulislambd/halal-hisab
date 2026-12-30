import 'package:flutter/material.dart';

import '../data/database.dart';
import '../data/models.dart';
import '../l10n/lang.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../utils/bn_date.dart';
import '../utils/money.dart';
import '../widgets/glass.dart';
import '../widgets/sheet_guard.dart';
import '../widgets/undo_snack.dart';

/// Settings > Trash: deleted transactions and loans, for [AppDatabase.trashDays] days, each with
/// "Restore". Many deleted in one go (and everything a "Replace all" took away) is one card.
class TrashScreen extends StatefulWidget {
  const TrashScreen({super.key});

  @override
  State<TrashScreen> createState() => _TrashScreenState();
}

/// Things deleted in one go.
class _Batch {
  _Batch(this.items);
  final List<TrashItem> items;

  String get group => items.first.group;
  DateTime get at => items.first.deletedAt;
  List<TrashItem> get entries => items.where((i) => i.kind != 'cat').toList();

  /// Shown as one card instead of row by row
  bool get together => group.isNotEmpty || items.length > 20;
}

class _TrashScreenState extends State<TrashScreen> {
  List<_Batch>? _batches;
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Also when something changes underneath (a sync, for example)
    AppScope.of(context);
    _load();
  }

  Future<void> _load() async {
    final items = await AppScope.read(context).db.trash();
    if (!mounted) return;
    final by = <String, _Batch>{};
    for (final i in items) {
      final key = i.group.isEmpty ? '${i.deletedAt.millisecondsSinceEpoch}' : i.group;
      (by[key] ??= _Batch([])).items.add(i);
    }
    setState(() => _batches = by.values.where((b) => b.entries.isNotEmpty).toList());
  }

  Future<void> _run(Future<String> Function(AppState state) job) async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final state = AppScope.read(context);
    try {
      showInfoSnack(messenger, await job(state));
    } catch (e) {
      showInfoSnack(messenger, '${tr('সমস্যা হয়েছে', 'Something went wrong')}: $e');
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        await _load();
      }
    }
  }

  static String _restored(int n) =>
      n == 1 ? tr('ফিরিয়ে আনা হয়েছে', 'Restored') : tr('${nd(n)}টি ফিরিয়ে আনা হয়েছে', '$n restored');

  void _restore(List<TrashItem> items) => _run((s) async => _restored(await s.restoreFromTrash(items)));

  Future<void> _restoreBatch(_Batch b) async {
    if (b.group.isEmpty) return _restore(b.items);
    final n = b.entries.length;
    final ok = await _ask(
      tr('আগের হিসাব ফিরিয়ে আনবেন?', 'Bring back the entries from before?'),
      tr(
        'আগের ${nd(n)}টি হিসাব ফিরবে, আর ${fmtDateLong(b.at)}-এ তাদের জায়গায় যা এসেছিল তা উঠে যাবে। এরপর নিজে যা লিখেছেন তা থাকবে।',
        'The $n from before come back, and what took their place on ${fmtDateLong(b.at)} goes. What you typed in since then stays.',
      ),
      tr('ফিরিয়ে আনুন', 'Restore'),
    );
    if (ok) await _run((s) async => _restored(await s.undoReplace(b.group)));
  }

  Future<void> _deleteForGood(List<TrashItem>? items) async {
    final n = items?.where((i) => i.kind != 'cat').length;
    final ok = await _ask(
      items == null ? tr('ট্রাশ খালি করবেন?', 'Empty the trash?') : tr('একেবারে মুছবেন?', 'Delete for good?'),
      items == null
          ? tr('এরপর এগুলো আর ফেরানো যাবে না।', 'These cannot be restored after that.')
          : n == 1
          ? '${items.first.title} · ${formatMoney(items.first.amount, withSymbol: true)}\n${tr('এরপর আর ফেরানো যাবে না।', 'It cannot be restored after that.')}'
          : tr('${nd(n!)}টি হিসাব আর ফেরানো যাবে না।', '$n entries cannot be restored after that.'),
      tr('মুছুন', 'Delete'),
      strong: true,
    );
    if (!ok) return;
    await _run((s) async {
      await s.db.emptyTrash(items);
      return tr('একেবারে মুছে গেছে', 'Deleted for good');
    });
  }

  Future<bool> _ask(String title, String body, String yes, {bool strong = false}) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(body, textAlign: TextAlign.center),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('না', 'No'))),
            FilledButton(
              style: strong ? strongDialogButton : null,
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(yes),
            ),
          ],
        ),
      ) ==
      true;

  @override
  Widget build(BuildContext context) {
    final batches = _batches;
    final scheme = Theme.of(context).colorScheme;
    // One flat list, so thousands of rows stay quick.
    final rows = <Object>[
      for (final b in batches ?? const <_Batch>[])
        if (b.together) b else ...b.items,
    ];
    return GlassPage(
      title: tr('ট্রাশ', 'Trash'),
      actions: [
        if (rows.isNotEmpty)
          TextButton(onPressed: _busy ? null : () => _deleteForGood(null), child: Text(tr('খালি করুন', 'Empty'))),
      ],
      body: batches == null
          ? const SizedBox.shrink()
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
              itemCount: rows.length + 1,
              itemBuilder: (context, i) {
                if (i == 0) {
                  return Padding(
                    padding: EdgeInsets.fromLTRB(4, rows.isEmpty ? 80 : 0, 4, 12),
                    child: Column(
                      children: [
                        if (rows.isEmpty) ...[
                          Icon(Icons.delete_outline_rounded, size: 48, color: scheme.outline),
                          const SizedBox(height: 10),
                          Text(tr('ট্রাশ খালি', 'The trash is empty'), style: Theme.of(context).textTheme.titleMedium),
                          const SizedBox(height: 6),
                        ],
                        Text(
                          tr(
                            'মোছা লেনদেন ও ধার এখানে ${nd(AppDatabase.trashDays)} দিন থাকে, তারপর নিজে থেকেই মুছে যায়।',
                            'Deleted transactions and loans stay here for ${AppDatabase.trashDays} days, then they go by themselves.',
                          ),
                          textAlign: rows.isEmpty ? TextAlign.center : TextAlign.start,
                          style: TextStyle(color: scheme.onSurfaceVariant, height: 1.4),
                        ),
                      ],
                    ),
                  );
                }
                final r = rows[i - 1];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: r is _Batch ? _batchCard(r) : _row(r as TrashItem),
                );
              },
            ),
    );
  }

  Widget _card({
    required IconData icon,
    required String title,
    required String sub,
    required String deleted,
    required String amount,
    required Color? amountColor,
    required VoidCallback onRestore,
    required VoidCallback onDelete,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 6, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(icon, size: 20, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15.5),
                    ),
                    if (sub.isNotEmpty)
                      Text(
                        sub,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Text(
                  amount,
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: amountColor),
                ),
              ),
            ],
          ),
          // Wraps on a small phone with large letters.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 32, right: 8),
                child: Text(deleted, style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant)),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: tr('একেবারে মুছুন', 'Delete for good'),
                    onPressed: _busy ? null : onDelete,
                    icon: const Icon(Icons.delete_forever_outlined, size: 21),
                  ),
                  TextButton.icon(
                    onPressed: _busy ? null : onRestore,
                    icon: const Icon(Icons.restore_rounded, size: 19),
                    label: Text(tr('ফেরান', 'Restore')),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  static String _deletedText(DateTime at) {
    final days = dayStart(DateTime.now()).difference(dayStart(at)).inHours ~/ 23;
    return switch (days) {
      <= 0 => tr('আজ মোছা', 'Deleted today'),
      1 => tr('গতকাল মোছা', 'Deleted yesterday'),
      _ => tr('${nd(days)} দিন আগে মোছা', 'Deleted $days days ago'),
    };
  }

  Widget _row(TrashItem i) => _card(
    icon: i.isLoan ? Icons.swap_horiz_rounded : Icons.receipt_long_rounded,
    title: i.isLoan ? '${i.title} · ${i.side.label}' : i.title,
    sub: [if (i.note.isNotEmpty) i.note, fmtDateLong(i.date)].join(' · '),
    deleted: _deletedText(i.deletedAt),
    amount: i.isLoan ? formatMoney(i.amount) : '${i.signedAmount > 0 ? '+' : '−'}${formatMoney(i.amount)}',
    amountColor: i.isLoan ? null : (i.signedAmount > 0 ? AppColors.credit(context) : AppColors.debit(context)),
    onRestore: () => _restore([i]),
    onDelete: () => _deleteForGood([i]),
  );

  Widget _batchCard(_Batch b) {
    final entries = b.entries;
    final loans = entries.where((i) => i.isLoan).length;
    final txns = entries.length - loans;
    return _card(
      icon: b.group.isEmpty ? Icons.layers_outlined : Icons.history_rounded,
      title: b.group.isEmpty
          ? tr('একসাথে মোছা', 'Deleted together')
          : tr('ইমপোর্টের আগের হিসাব', 'Entries from before an import'),
      sub: [if (txns > 0) txnCount(txns), if (loans > 0) tr('${nd(loans)}টি ধার', loanCount(loans))].join(', '),
      deleted: _deletedText(b.at),
      amount: '',
      amountColor: null,
      onRestore: () => _restoreBatch(b),
      onDelete: () => _deleteForGood(b.items),
    );
  }
}
