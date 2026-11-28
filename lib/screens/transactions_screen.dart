import 'package:flutter/material.dart';

import '../categories/category_dialogs.dart';
import '../data/models.dart';
import '../entry/entry_sheet.dart';
import '../l10n/lang.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../utils/bn_date.dart';
import '../utils/money.dart';
import '../widgets/category_avatar.dart';
import '../widgets/glass.dart';
import '../widgets/undo_snack.dart';

/// Tab 2: transactions grouped by day.
/// Tap = edit (with a delete button there too). Long press = select; then tap more
/// to select them too, and move them all to a category or delete them from the bar below.
/// There is no swipe-to-delete, so nothing is deleted by accident,
/// and deleting always asks for confirmation first.
class TransactionsScreen extends StatefulWidget {
  const TransactionsScreen({super.key});

  @override
  State<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _DayGroup {
  _DayGroup(this.day);
  final DateTime day;
  final List<Txn> items = [];
  int credit = 0;
  int debit = 0;
}

class _TransactionsScreenState extends State<TransactionsScreen> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final state = AppScope.of(context);
    final txns = state.visible;

    final groups = <_DayGroup>[];
    for (final t in txns) {
      final d = dayStart(t.dateTime);
      if (groups.isEmpty || groups.last.day != d) groups.add(_DayGroup(d));
      final g = groups.last;
      g.items.add(t);
      if (t.type == TxType.credit) {
        g.credit += t.amount;
      } else {
        g.debit += t.amount;
      }
    }

    if (txns.isEmpty) return const _Empty();
    return ValueListenableBuilder<Set<int>>(
      valueListenable: state.selection,
      builder: (context, selected, _) => _list(state, groups, selected),
    );
  }

  Widget _list(AppState state, List<_DayGroup> groups, Set<int> selected) {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
      itemCount: groups.length,
      itemBuilder: (context, i) {
        final g = groups[i];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _DayHeader(group: g),
            SoftCard(
              child: Column(
                children: [
                  for (var j = 0; j < g.items.length; j++) ...[
                    if (j > 0) const Divider(indent: 70, endIndent: 16),
                    _TxnTile(
                      key: ValueKey(g.items[j].id),
                      txn: g.items[j],
                      category: state.categoryById[g.items[j].categoryId],
                      label: state.categoryName(g.items[j].categoryId),
                      selecting: selected.isNotEmpty,
                      selected: selected.contains(g.items[j].id),
                      first: j == 0,
                      last: j == g.items.length - 1,
                    ),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _DayHeader extends StatelessWidget {
  const _DayHeader({required this.group});
  final _DayGroup group;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final net = group.credit - group.debit;
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 14, 6, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              fmtDayHeader(group.day),
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: scheme.onSurfaceVariant),
            ),
          ),
          Text(
            formatMoney(net, showPlus: true),
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: net < 0 ? AppColors.negative(context) : AppColors.credit(context),
            ),
          ),
        ],
      ),
    );
  }
}

class _TxnTile extends StatelessWidget {
  const _TxnTile({
    super.key,
    required this.txn,
    required this.category,
    required this.label,
    required this.selecting,
    required this.selected,
    required this.first,
    required this.last,
  });
  final Txn txn;
  final TxCategory? category;
  final String label;
  final bool selecting;
  final bool selected;
  final bool first;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isCredit = txn.type == TxType.credit;
    final radius = BorderRadius.vertical(top: Radius.circular(first ? 22 : 0), bottom: Radius.circular(last ? 22 : 0));

    final state = AppScope.read(context);
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: radius,
        onTap: () => selecting ? state.toggleSelected(txn.id!) : showEntrySheet(context, existing: txn),
        onLongPress: () => state.toggleSelected(txn.id!),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          decoration: BoxDecoration(
            borderRadius: radius,
            color: selected ? AppColors.limeGreen.withValues(alpha: 0.22) : Colors.transparent,
          ),
          padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
          child: Row(
            children: [
              selected
                  ? Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: AppColors.brandGreen,
                        borderRadius: BorderRadius.circular(42 * 0.34),
                      ),
                      child: const Icon(Icons.check_rounded, color: Colors.white),
                    )
                  : CategoryAvatar(category: category, size: 42),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15.5),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [if (txn.note.isNotEmpty) txn.note, fmtTime(txn.dateTime)].join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '${isCredit ? '+' : '−'}${formatMoney(txn.amount)}',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: isCredit ? AppColors.credit(context) : AppColors.debit(context),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(32, 32, 32, 120),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(color: AppColors.brandGreen.withValues(alpha: 0.1), shape: BoxShape.circle),
              child: const Icon(Icons.receipt_long_rounded, size: 40, color: AppColors.brandGreen),
            ),
            const SizedBox(height: 16),
            Text(
              state.filterActive
                  ? tr('ফিল্টারের সাথে মেলে এমন কোনো লেনদেন নেই', 'No transactions match the filter')
                  : tr('এই সময়ে কোনো লেনদেন নেই', 'No transactions in this period'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
            ),
            const SizedBox(height: 4),
            Text(
              tr('নিচের + বাটন চেপে যোগ করুন', 'Tap + below to add one'),
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

/// Moves the selected transactions to a category the person picks (or makes new), with Undo.
Future<void> moveSelectedTxns(BuildContext context) async {
  final state = AppScope.read(context);
  final messenger = ScaffoldMessenger.of(context);
  final ids = state.selection.value;
  if (ids.isEmpty) return;
  final into = await showCategoryPicker(
    context,
    title: tr('${nd(ids.length)}টি লেনদেন কোন ক্যাটাগরিতে যাবে?', 'Move ${ids.length} transactions to…'),
  );
  if (into == null) return;
  final before = await state.moveTxns(ids, into.id!);
  state.clearSelection();
  final name = state.categoryLabel(into);
  showUndoSnack(
    messenger,
    tr('${nd(before.length)}টি লেনদেন "$name"-এ সরানো হয়েছে', '${before.length} moved to "$name"'),
    () => state.setTxnCategories(before),
    seconds: 5,
  );
}

/// Deletes the selected transactions after asking, with Undo.
Future<void> deleteSelectedTxns(BuildContext context) async {
  final state = AppScope.read(context);
  final messenger = ScaffoldMessenger.of(context);
  final ids = state.selection.value;
  if (ids.isEmpty) return;
  final sum = state.allTransactions.where((t) => ids.contains(t.id)).fold(0, (s, t) => s + t.signedAmount);
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.delete_outline_rounded, size: 32),
      title: Text(tr('${nd(ids.length)}টি লেনদেন মুছবেন?', 'Delete ${ids.length} transactions?')),
      content: Text(
        '${tr('মোট', 'Total')}: ${formatMoney(sum, withSymbol: true, showPlus: true)}',
        textAlign: TextAlign.center,
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('না', 'No'))),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.ink,
            foregroundColor: Colors.white,
            minimumSize: const Size(96, 44),
          ),
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(tr('মুছুন', 'Delete')),
        ),
      ],
    ),
  );
  if (ok != true) return;
  final removed = await state.deleteTxns(ids);
  state.clearSelection();
  showUndoSnack(
    messenger,
    tr('${nd(removed.length)}টি লেনদেন মুছে ফেলা হয়েছে', '${removed.length} deleted'),
    () => state.restoreTxns(removed),
    seconds: 5,
  );
}
