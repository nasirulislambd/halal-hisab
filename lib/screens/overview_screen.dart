import 'package:flutter/material.dart';

import '../backup/drive_screen.dart';
import '../data/models.dart';
import '../entry/entry_sheet.dart';
import '../filters/period.dart';
import '../import_export/files_screen.dart';
import '../l10n/lang.dart';
import '../report/report_renderer.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../utils/bn_date.dart';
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
  ChartMode mode = ChartMode.debit;

  @override
  bool get wantKeepAlive => true;

  void _openCategory(CategorySlice c) {
    AppScope.read(context).focusCategory(c.categoryId!, c.type);
    DefaultTabController.of(context).animateTo(1);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final state = AppScope.of(context);
    final credit = state.totalCredit;
    final debit = state.totalDebit;
    final text = Theme.of(context).textTheme;
    final slices = state.breakdown(mode);
    // "All": the circle shows income against expense; the lists below keep the two apart.
    final ring = mode == ChartMode.all
        ? [
            if (credit > 0)
              CategorySlice(categoryId: null, name: tr('আয়', 'Income'), type: TxType.credit, amount: credit, count: 0)
                ..percent = credit * 100 / (credit + debit)
                ..color = AppColors.brandGreen,
            if (debit > 0)
              CategorySlice(categoryId: null, name: tr('খরচ', 'Expense'), type: TxType.debit, amount: debit, count: 0)
                ..percent = debit * 100 / (credit + debit)
                ..color = AppColors.brandGold,
          ]
        : slices;
    final (centerLabel, centerAmount) = switch (mode) {
      ChartMode.all => (
        state.window.start == null && state.window.end == null
            ? tr('ব্যালেন্স', 'Balance')
            : tr('এই সময়ে', 'In this period'),
        state.balance,
      ),
      ChartMode.debit => (tr('মোট খরচ', 'Total expense'), debit),
      ChartMode.credit => (tr('মোট আয়', 'Total income'), credit),
    };
    final expenses = slices.where((s) => s.type == TxType.debit).toList();
    final incomes = slices.where((s) => s.type == TxType.credit).toList();
    final firstRun = state.loaded && state.allTransactions.isEmpty && state.loans.isEmpty;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
      children: [
        BalanceHero(
          credit: credit,
          debit: debit,
          loans: state.loanBalance,
          count: state.visible.length,
          opening: state.opening,
          window: state.window,
        ),
        const SizedBox(height: 16),
        if (firstRun)
          const FirstRunCard()
        else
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
                if (ring.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 52),
                    child: Center(
                      child: Column(
                        children: [
                          Icon(Icons.pie_chart_outline_rounded, size: 48, color: Theme.of(context).colorScheme.outline),
                          const SizedBox(height: 10),
                          Text(switch (mode) {
                            ChartMode.debit => tr('এই সময়ে কোনো খরচ নেই', 'No expenses in this period'),
                            ChartMode.credit => tr('এই সময়ে কোনো আয় নেই', 'No income in this period'),
                            ChartMode.all => tr('এই সময়ে কোনো লেনদেন নেই', 'No transactions in this period'),
                          }, textAlign: TextAlign.center),
                        ],
                      ),
                    ),
                  )
                else ...[
                  const SizedBox(height: 8),
                  CategoryDonut(
                    slices: ring,
                    centerLabel: centerLabel,
                    centerAmount: centerAmount,
                    signed: mode == ChartMode.all,
                    onTapCategory: _openCategory,
                  ),
                  const SizedBox(height: 4),
                  if (mode == ChartMode.all) ...[
                    if (expenses.isNotEmpty) _GroupLabel(tr('খরচ', 'Expense'), debit),
                    for (final s in expenses) _SliceRow(slice: s, onTap: () => _openCategory(s)),
                    if (incomes.isNotEmpty) _GroupLabel(tr('আয়', 'Income'), credit),
                    for (final s in incomes) _SliceRow(slice: s, onTap: () => _openCategory(s)),
                  ] else
                    for (final s in slices) _SliceRow(slice: s, onTap: () => _openCategory(s)),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

/// "Expense · 29,170 ৳" above that part of the list in the "All" view.
class _GroupLabel extends StatelessWidget {
  const _GroupLabel(this.label, this.amount);
  final String label;
  final int amount;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 14, 4, 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: scheme.onSurfaceVariant),
            ),
          ),
          Text(
            formatMoney(amount, withSymbol: true),
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// Shown instead of the chart before the first transaction: what to do first.
class FirstRunCard extends StatelessWidget {
  const FirstRunCard({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Glass(
      radius: 26,
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('হালাল হিসাবে স্বাগতম', 'Welcome to Halal Hisab'), style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 6),
          Text(
            tr(
              'প্রথম লেনদেনটা যোগ করুন। ক্যাটাগরি যোগ করার সময়ই বানিয়ে নিতে পারবেন। আগে অন্য ফোন বা কম্পিউটারে ব্যবহার করে থাকলে সব Drive থেকে আসবে।',
              'Add your first transaction; you can make categories while adding it. Used it on another phone or computer? Bring everything from Drive.',
            ),
            style: TextStyle(color: scheme.onSurfaceVariant, height: 1.45),
          ),
          const SizedBox(height: 16),
          BigButton(
            label: tr('প্রথম লেনদেন যোগ করুন', 'Add your first transaction'),
            icon: Icons.add_rounded,
            onTap: () => showEntrySheet(context, type: TxType.debit),
          ),
          const SizedBox(height: 10),
          for (final (icon, label, page) in [
            (
              Icons.cloud_download_outlined,
              tr('Drive থেকে সব আনুন', 'Bring everything from Drive'),
              const DriveScreen() as Widget,
            ),
            (Icons.file_upload_outlined, tr('ফাইল থেকে ইমপোর্ট', 'Import a file'), const FilesScreen()),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => page)),
                  icon: Icon(icon),
                  label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The big green balance card: balance, income, expense, and the two add buttons.
class BalanceHero extends StatelessWidget {
  const BalanceHero({
    super.key,
    required this.credit,
    required this.debit,
    required this.count,
    this.loans = 0,
    this.opening,
    this.window = const DateWindow(null, null),
  });

  /// The balance before the period shown (null = all time, or a filter shows only some entries).
  /// With it the card shows the balance at the end of the period, and how it got there.
  final int? opening;
  final DateWindow window;
  final int credit;
  final int debit;

  /// The loans' part of the balance (neither income nor expense)
  final int loans;
  final int count;

  @override
  Widget build(BuildContext context) {
    final change = credit - debit + loans;
    final balance = (opening ?? 0) + change;
    // Small phones (under 700 points tall) get a shorter card, so the chart is still in view.
    final compact = MediaQuery.sizeOf(context).height < 700;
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
              padding: compact ? const EdgeInsets.fromLTRB(18, 14, 18, 14) : const EdgeInsets.fromLTRB(22, 20, 22, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          opening == null ? tr('ব্যালেন্স', 'Balance') : ReportData.balanceLabel(window),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.9),
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 170),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            txnCount(count),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                          ),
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
                        fontSize: compact ? 31 : 38,
                        height: 1.15,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  // Why the balance is not simply income minus expense
                  if (loans != 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        tr(
                          'দেনা-পাওনা সহ ${formatMoney(loans, withSymbol: true, showPlus: true)}',
                          'With loans ${formatMoney(loans, withSymbol: true, showPlus: true)}',
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.9),
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  if (opening != null && window.start != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Column(
                        children: [
                          _line(
                            tr(
                              'শুরুতে ছিল (${fmtDateLong(window.start!)})',
                              'At the start (${fmtDateLong(window.start!)})',
                            ),
                            formatMoney(opening!, withSymbol: true),
                          ),
                          const SizedBox(height: 3),
                          _line(
                            tr('এই সময়ে', 'In this period'),
                            formatMoney(change, withSymbol: true, showPlus: true),
                          ),
                        ],
                      ),
                    ),
                  SizedBox(height: compact ? 10 : 16),
                  Row(
                    children: [
                      Expanded(
                        child: _Stat(
                          compact: compact,
                          label: tr('আয়', 'Income'),
                          amount: credit,
                          icon: Icons.south_west_rounded,
                          accent: AppColors.limeGreen,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _Stat(
                          compact: compact,
                          label: tr('খরচ', 'Expense'),
                          amount: debit,
                          icon: Icons.north_east_rounded,
                          accent: AppColors.brandGold,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: compact ? 10 : 14),
                  Row(
                    children: [
                      Expanded(
                        child: BigButton(
                          label: tr('খরচ যোগ', 'Add expense'),
                          icon: Icons.remove_rounded,
                          color: AppColors.brandGold,
                          textColor: AppColors.ink,
                          height: compact ? 44 : 50,
                          tooltip: usesMouse ? 'Ctrl+E' : null,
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
                          height: compact ? 44 : 50,
                          tooltip: usesMouse ? 'Ctrl+I' : null,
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

  Widget _line(String label, String amount) {
    final style = TextStyle(color: Colors.white.withValues(alpha: 0.92), fontSize: 13.5, fontWeight: FontWeight.w600);
    return Row(
      children: [
        Expanded(
          child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
        ),
        const SizedBox(width: 8),
        Text(amount, style: style.copyWith(fontWeight: FontWeight.w700)),
      ],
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
  const _Stat({
    required this.label,
    required this.amount,
    required this.icon,
    required this.accent,
    this.compact = false,
  });
  final bool compact;
  final String label;
  final int amount;
  final IconData icon;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: compact ? const EdgeInsets.fromLTRB(10, 7, 10, 7) : const EdgeInsets.fromLTRB(12, 10, 12, 10),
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
                    color: Colors.white.withValues(alpha: 0.9),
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
                  decoration: BoxDecoration(
                    color: slice.color,
                    shape: BoxShape.circle,
                    border: Border.all(color: scheme.onSurface.withValues(alpha: 0.12)),
                  ),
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
