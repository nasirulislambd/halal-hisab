import 'package:flutter/material.dart';

import '../data/models.dart';
import '../entry/entry_sheet.dart';
import '../l10n/lang.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../utils/money.dart';
import '../widgets/category_donut.dart';
import '../widgets/glass.dart';

/// Tab 1: overview: balance card (income, expense, add buttons), donut chart, category list.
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
      ChartMode.all => (tr('ব্যালেন্স', 'Balance'), credit - debit),
      ChartMode.debit => (tr('মোট খরচ', 'Total expense'), debit),
      ChartMode.credit => (tr('মোট আয়', 'Total income'), credit),
    };

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
      children: [
        BalanceHero(credit: credit, debit: debit, count: state.visible.length),
        const SizedBox(height: 16),
        Glass(
          radius: 26,
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('ক্যাটাগরি অনুযায়ী', 'By category'), style: text.titleMedium),
              const SizedBox(height: 12),
              PillToggle<ChartMode>(
                values: ChartMode.values,
                selected: mode,
                label: (m) => m.label,
                onChanged: (m) => setState(() => mode = m),
                dense: true,
              ),
              if (slices.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 52),
                  child: Center(
                    child: Column(
                      children: [
                        Icon(Icons.pie_chart_outline_rounded, size: 48, color: Theme.of(context).colorScheme.outline),
                        const SizedBox(height: 10),
                        Text(tr('এই সময়ে কোনো লেনদেন নেই', 'No transactions in this period')),
                      ],
                    ),
                  ),
                )
              else ...[
                const SizedBox(height: 8),
                CategoryDonut(
                  slices: slices,
                  centerLabel: centerLabel,
                  centerAmount: centerAmount,
                  onTapCategory: _openCategory,
                ),
                const SizedBox(height: 4),
                for (final s in slices) _SliceRow(slice: s, onTap: () => _openCategory(s.categoryId!)),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// The big green balance card: balance, income, expense, and the two add buttons.
class BalanceHero extends StatelessWidget {
  const BalanceHero({super.key, required this.credit, required this.debit, required this.count});
  final int credit;
  final int debit;
  final int count;

  @override
  Widget build(BuildContext context) {
    final balance = credit - debit;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30),
        gradient: AppColors.greenGradient,
        boxShadow: [
          BoxShadow(color: AppColors.deepGreen.withValues(alpha: 0.16), blurRadius: 24, offset: const Offset(0, 8)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(30),
        child: Stack(
          children: [
            // Soft light circles (decoration)
            Positioned(right: -60, top: -70, child: _glow(220, AppColors.limeGreen.withValues(alpha: 0.35))),
            Positioned(left: -40, bottom: -90, child: _glow(200, AppColors.brandGold.withValues(alpha: 0.22))),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        tr('ব্যালেন্স', 'Balance'),
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.8),
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          txnCount(count),
                          style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      formatMoney(balance, withSymbol: true, showPlus: true),
                      style: TextStyle(
                        color: balance < 0 ? AppColors.brandGold : Colors.white,
                        fontSize: 38,
                        height: 1.15,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: _Stat(
                          label: tr('আয়', 'Income'),
                          amount: credit,
                          icon: Icons.south_west_rounded,
                          accent: AppColors.limeGreen,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _Stat(
                          label: tr('খরচ', 'Expense'),
                          amount: debit,
                          icon: Icons.north_east_rounded,
                          accent: AppColors.brandGold,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: BigButton(
                          label: tr('খরচ যোগ', 'Add expense'),
                          icon: Icons.remove_rounded,
                          color: AppColors.brandGold,
                          textColor: AppColors.ink,
                          height: 50,
                          onTap: () => showEntrySheet(context, type: TxType.debit),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: BigButton(
                          label: tr('আয় যোগ', 'Add income'),
                          icon: Icons.add_rounded,
                          color: AppColors.limeGreen,
                          textColor: AppColors.forest,
                          height: 50,
                          onTap: () => showEntrySheet(context, type: TxType.credit),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _glow(double size, Color c) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: RadialGradient(colors: [c, c.withValues(alpha: 0)]),
    ),
  );
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.amount, required this.icon, required this.accent});
  final String label;
  final int amount;
  final IconData icon;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
      ),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
            child: Icon(icon, size: 18, color: AppColors.forest),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.75),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    formatMoney(amount, withSymbol: true),
                    style: const TextStyle(color: Colors.white, fontSize: 16.5, fontWeight: FontWeight.w700),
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
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Column(
          children: [
            Row(
              children: [
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(color: slice.color, shape: BoxShape.circle),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(slice.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                      Text(
                        '${txnCount(slice.count)} · ${nd(slice.percent.toStringAsFixed(1))}%',
                        style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                Text(
                  '${isCredit ? '+' : '−'}${formatMoney(slice.amount)}',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                    color: isCredit ? AppColors.credit(context) : AppColors.debit(context),
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant, size: 20),
              ],
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(left: 24, right: 20),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: (slice.percent / 100).clamp(0, 1),
                  minHeight: 5,
                  color: slice.color,
                  backgroundColor: scheme.outlineVariant.withValues(alpha: 0.5),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
