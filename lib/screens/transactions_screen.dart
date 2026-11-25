import 'package:flutter/material.dart';

import '../data/models.dart';
import '../entry/entry_sheet.dart';
import '../l10n/lang.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../utils/bn_date.dart';
import '../utils/money.dart';
import '../widgets/category_avatar.dart';
import '../widgets/glass.dart';

/// Tab 2: transactions grouped by day.
/// Tap = edit (with a delete button there too), long press = edit/delete menu.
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
  const _TxnTile({super.key, required this.txn, required this.category, required this.first, required this.last});
  final Txn txn;
  final TxCategory? category;
  final bool first;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isCredit = txn.type == TxType.credit;
    final radius = BorderRadius.vertical(top: Radius.circular(first ? 22 : 0), bottom: Radius.circular(last ? 22 : 0));

    return InkWell(
      borderRadius: radius,
      onTap: () => showEntrySheet(context, existing: txn),
      onLongPress: () => _actions(context),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
        child: Row(
          children: [
            CategoryAvatar(category: category, size: 42),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    category?.name ?? tr('অজানা', 'Unknown'),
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
    );
  }

  void _actions(BuildContext context) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: CategoryAvatar(category: category),
                title: Text(category?.name ?? ''),
                subtitle: Text('${formatMoney(txn.amount, withSymbol: true)} · ${fmtDateLong(txn.dateTime)}'),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: Text(tr('এডিট করুন', 'Edit')),
                onTap: () {
                  Navigator.pop(ctx);
                  showEntrySheet(context, existing: txn);
                },
              ),
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded),
                title: Text(tr('মুছে ফেলুন', 'Delete')),
                onTap: () async {
                  Navigator.pop(ctx);
                  await confirmAndDeleteTxn(context, txn);
                },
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
