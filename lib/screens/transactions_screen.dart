import 'package:flutter/material.dart';

import '../data/models.dart';
import '../entry/entry_sheet.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../utils/bn_date.dart';
import '../utils/money.dart';
import '../widgets/category_avatar.dart';

/// ট্যাব ২: দিন অনুযায়ী লেনদেনের তালিকা। ট্যাপ = এডিট, বামে সোয়াইপ = ডিলিট (আনডু সহ)।
class TransactionsScreen extends StatefulWidget {
  const TransactionsScreen({super.key});

  @override
  State<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _DayGroup {
  _DayGroup(this.day);
  final DateTime day;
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

    // তালিকা: দিনের হেডার, তারপর সেদিনের লেনদেন
    final items = <Object>[];
    _DayGroup? cur;
    for (final t in txns) {
      final d = dayStart(t.dateTime);
      if (cur == null || cur.day != d) {
        cur = _DayGroup(d);
        items.add(cur);
      }
      if (t.type == TxType.credit) {
        cur.credit += t.amount;
      } else {
        cur.debit += t.amount;
      }
      items.add(t);
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton(
        tooltip: 'নতুন লেনদেন',
        onPressed: () => _chooseType(context),
        child: const Icon(Icons.add, size: 30),
      ),
      body: txns.isEmpty
          ? const _Empty()
          : ListView.builder(
              padding: const EdgeInsets.only(bottom: 96),
              itemCount: items.length,
              itemBuilder: (context, i) {
                final it = items[i];
                if (it is _DayGroup) return _DayHeader(group: it);
                final t = it as Txn;
                return _TxnTile(key: ValueKey(t.id), txn: t, category: state.categoryById[t.categoryId]);
              },
            ),
    );
  }

  void _chooseType(BuildContext context) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Row(
            children: [
              Expanded(
                child: _BigChoice(
                  label: 'খরচ',
                  icon: Icons.remove_circle_outline,
                  color: AppColors.debit,
                  onTap: () {
                    Navigator.pop(ctx);
                    showEntrySheet(context, type: TxType.debit);
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _BigChoice(
                  label: 'আয়',
                  icon: Icons.add_circle_outline,
                  color: AppColors.brandGreen,
                  onTap: () {
                    Navigator.pop(ctx);
                    showEntrySheet(context, type: TxType.credit);
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BigChoice extends StatelessWidget {
  const _BigChoice({required this.label, required this.icon, required this.color, required this.onTap});
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 22),
          child: Column(
            children: [
              Icon(icon, color: Colors.white, size: 34),
              const SizedBox(height: 6),
              Text(label, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700)),
            ],
          ),
        ),
      ),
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
    return Container(
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(fmtDayHeader(group.day),
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
          ),
          Text.rich(
            TextSpan(
              style: const TextStyle(fontSize: 12.5),
              children: [
                if (group.credit > 0)
                  TextSpan(text: '+${formatMoney(group.credit)}  ', style: const TextStyle(color: AppColors.credit)),
                if (group.debit > 0)
                  TextSpan(text: '−${formatMoney(group.debit)}  ', style: TextStyle(color: scheme.onSurfaceVariant)),
                TextSpan(
                  text: '= ${formatMoney(net, showPlus: true)}',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: net < 0 ? AppColors.negative : AppColors.credit,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TxnTile extends StatelessWidget {
  const _TxnTile({super.key, required this.txn, required this.category});
  final Txn txn;
  final TxCategory? category;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isCredit = txn.type == TxType.credit;
    final sub = [if (txn.note.isNotEmpty) txn.note, fmtTime(txn.dateTime)].join(' · ');

    return Dismissible(
      key: ValueKey('d${txn.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        color: AppColors.negative,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('ডিলিট', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
            SizedBox(width: 8),
            Icon(Icons.delete_outline, color: Colors.white),
          ],
        ),
      ),
      onDismissed: (_) async {
        final state = AppScope.read(context);
        final messenger = ScaffoldMessenger.of(context);
        final removed = await state.deleteTxn(txn.id!);
        if (removed == null) return;
        messenger.clearSnackBars();
        messenger.showSnackBar(SnackBar(
          content: Text('মুছে ফেলা হয়েছে: ${category?.name ?? ''} ${formatMoney(removed.amount)}'),
          duration: const Duration(seconds: 5),
          action: SnackBarAction(label: 'আনডু', onPressed: () => state.restoreTxn(removed)),
        ));
      },
      child: ListTile(
        onTap: () => showEntrySheet(context, existing: txn),
        leading: CategoryAvatar(category: category),
        title: Text(category?.name ?? 'অজানা', style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis),
        trailing: Text(
          '${isCredit ? '+' : '−'}${formatMoney(txn.amount)}',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: isCredit ? AppColors.credit : scheme.onSurface,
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
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.receipt_long_outlined, size: 56, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 12),
            Text(
              state.filterActive ? 'ফিল্টারের সাথে মেলে এমন কোনো লেনদেন নেই' : 'এই সময়ে কোনো লেনদেন নেই',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 4),
            const Text('নিচের + বাটন চেপে যোগ করুন', style: TextStyle(fontSize: 13)),
          ],
        ),
      ),
    );
  }
}
