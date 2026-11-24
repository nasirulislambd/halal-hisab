import 'package:flutter/material.dart';

import '../data/models.dart';
import '../entry/entry_sheet.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../utils/money.dart';
import '../widgets/category_donut.dart';
import '../widgets/summary_cards.dart';

/// ট্যাব ১: সারসংক্ষেপ — টোটাল, ডোনাট চার্ট, ক্যাটাগরি তালিকা, আয়/খরচ যোগের বাটন।
class OverviewScreen extends StatefulWidget {
  const OverviewScreen({super.key});

  @override
  State<OverviewScreen> createState() => _OverviewScreenState();
}

class _OverviewScreenState extends State<OverviewScreen> with AutomaticKeepAliveClientMixin {
  ChartMode mode = ChartMode.all;

  @override
  bool get wantKeepAlive => true;

  void _openCategory(int id) {
    AppScope.read(context).focusCategory(id);
    DefaultTabController.of(context).animateTo(1);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final state = AppScope.of(context);
    final slices = state.breakdown(mode);
    final credit = state.totalCredit;
    final debit = state.totalDebit;
    final text = Theme.of(context).textTheme;

    final (centerLabel, centerAmount) = switch (mode) {
      ChartMode.all => ('ব্যালেন্স', credit - debit),
      ChartMode.debit => ('মোট খরচ', debit),
      ChartMode.credit => ('মোট আয়', credit),
    };

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 16),
            children: [
              SummaryCards(credit: credit, debit: debit),
              const SizedBox(height: 14),
              Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(child: Text('ক্যাটাগরি অনুযায়ী', style: text.titleMedium)),
                          SegmentedButton<ChartMode>(
                            style: const ButtonStyle(visualDensity: VisualDensity.compact),
                            showSelectedIcon: false,
                            segments: [
                              for (final m in ChartMode.values) ButtonSegment(value: m, label: Text(m.label)),
                            ],
                            selected: {mode},
                            onSelectionChanged: (s) => setState(() => mode = s.first),
                          ),
                        ],
                      ),
                      if (slices.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 48),
                          child: Center(child: Text('এই সময়ে কোনো লেনদেন নেই')),
                        )
                      else ...[
                        CategoryDonut(
                          slices: slices,
                          centerLabel: centerLabel,
                          centerAmount: centerAmount,
                          onTapCategory: _openCategory,
                        ),
                        const Divider(),
                        for (final s in slices) _SliceRow(slice: s, onTap: () => _openCategory(s.categoryId!)),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const _AddButtonsBar(),
      ],
    );
  }
}

class _SliceRow extends StatelessWidget {
  const _SliceRow({required this.slice, required this.onTap});
  final CategorySlice slice;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isCredit = slice.type == TxType.credit;
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
        child: Row(
          children: [
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(color: slice.color, borderRadius: BorderRadius.circular(3)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(slice.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text('${slice.count}টি লেনদেন · ${slice.percent.toStringAsFixed(1)}%',
                      style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                ],
              ),
            ),
            Text(
              '${isCredit ? '+' : '−'}${formatMoney(slice.amount)}',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: isCredit ? AppColors.credit : scheme.onSurface,
              ),
            ),
            Icon(Icons.chevron_right, color: scheme.onSurfaceVariant, size: 20),
          ],
        ),
      ),
    );
  }
}

class _AddButtonsBar extends StatelessWidget {
  const _AddButtonsBar();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
        child: Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.debit,
                  foregroundColor: AppColors.white,
                  minimumSize: const Size.fromHeight(52),
                ),
                onPressed: () => showEntrySheet(context, type: TxType.debit),
                icon: const Icon(Icons.remove),
                label: const Text('খরচ যোগ', style: TextStyle(fontSize: 16)),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.brandGreen,
                  foregroundColor: AppColors.white,
                  minimumSize: const Size.fromHeight(52),
                ),
                onPressed: () => showEntrySheet(context, type: TxType.credit),
                icon: const Icon(Icons.add),
                label: const Text('আয় যোগ', style: TextStyle(fontSize: 16)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
