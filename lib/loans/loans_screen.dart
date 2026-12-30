import 'package:flutter/material.dart';

import '../data/models.dart';
import '../l10n/lang.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../utils/bn_date.dart';
import '../utils/money.dart';
import '../widgets/glass.dart';
import 'loan_sheet.dart';
import 'move_to_loans_screen.dart';

enum LoanFilter {
  all('সব', 'All'),
  unpaid('বাকি', 'Unpaid'),
  paid('শোধ', 'Paid');

  const LoanFilter(this._bn, this._en);
  final String _bn;
  final String _en;
  String get label => tr(_bn, _en);

  bool matches(Loan l) => switch (this) {
    LoanFilter.all => true,
    LoanFilter.unpaid => !l.paid,
    LoanFilter.paid => l.paid,
  };
}

/// Tab 3: loans. What is still to pay and to receive at the top, then the two sides
/// (Taken / Given) with All / Unpaid / Paid. The round tick marks a loan as paid back;
/// it stays in the list. Tap a loan to edit it.
class LoansScreen extends StatefulWidget {
  const LoansScreen({super.key, this.addButton = false});

  /// The side-by-side layout (computer) has no + at the bottom, so it gets its own button.
  final bool addButton;

  @override
  State<LoansScreen> createState() => _LoansScreenState();
}

class _LoansScreenState extends State<LoansScreen> with AutomaticKeepAliveClientMixin {
  LoanFilter filter = LoanFilter.unpaid;

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final state = AppScope.of(context);
    return ValueListenableBuilder<LoanSide>(
      valueListenable: state.loanSide,
      builder: (context, side, _) {
        final list = state.loans.where((l) => l.side == side && filter.matches(l)).toList();
        final top = [
          _Totals(toPay: state.unpaidTotal(LoanSide.taken), toReceive: state.unpaidTotal(LoanSide.given)),
          const SizedBox(height: 12),
          LoanSideToggle(selected: side, onChanged: (s) => state.loanSide.value = s),
          const SizedBox(height: 10),
          Row(
            children: [
              for (final f in LoanFilter.values) ...[
                if (f.index > 0) const SizedBox(width: 8),
                Expanded(
                  child: _FilterChip(label: f.label, selected: f == filter, onTap: () => setState(() => filter = f)),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          if (widget.addButton) ...[
            BigButton(
              label: tr('নতুন ধার', 'New loan'),
              icon: Icons.add_rounded,
              height: 46,
              onTap: () => showLoanSheet(context, side: side),
            ),
            const SizedBox(height: 12),
          ],
        ];
        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
          itemCount: top.length + (list.isEmpty ? 1 : list.length),
          itemBuilder: (context, i) {
            if (i < top.length) return top[i];
            if (list.isEmpty) {
              return _Empty(
                any: state.loans.any((l) => l.side == side),
                filter: filter,
                side: side,
                plusBelow: !widget.addButton,
              );
            }
            final l = list[i - top.length];
            return Padding(
              key: ValueKey(l.id),
              padding: const EdgeInsets.only(bottom: 8),
              child: _LoanTile(loan: l),
            );
          },
        );
      },
    );
  }
}

/// The green card: money still to pay back, and money still to come back.
class _Totals extends StatelessWidget {
  const _Totals({required this.toPay, required this.toReceive});
  final int toPay;
  final int toReceive;

  @override
  Widget build(BuildContext context) {
    Widget box(String label, int amount, Color color) => Expanded(
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 11),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.11),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: Colors.white.withValues(alpha: 0.9), fontSize: 13, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                formatMoney(amount, withSymbol: true),
                style: TextStyle(
                  color: color,
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: AppColors.greenGradient,
        boxShadow: [
          BoxShadow(color: AppColors.deepGreen.withValues(alpha: 0.16), blurRadius: 24, offset: const Offset(0, 8)),
        ],
      ),
      child: Row(
        children: [
          box(tr('দিতে হবে', 'To pay'), toPay, AppColors.brandGold),
          const SizedBox(width: 10),
          box(tr('পাওনা আছে', 'To receive'), toReceive, AppColors.logoLime),
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    final color = AppColors.credit(context);
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: Material(
        color: selected
            ? (dark ? AppColors.brandGreen.withValues(alpha: 0.45) : AppColors.mint)
            : (dark ? Colors.white.withValues(alpha: 0.06) : Colors.white.withValues(alpha: 0.82)),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: selected ? color : scheme.outlineVariant),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onTap,
          child: SizedBox(
            height: 42,
            child: Center(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  color: selected ? (dark ? Colors.white : AppColors.deepGreen) : scheme.onSurface,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LoanTile extends StatelessWidget {
  const _LoanTile({required this.loan});
  final Loan loan;

  static String _day(DateTime d) =>
      d.year == DateTime.now().year ? fmtDateShort(d) : '${fmtDateShort(d)} ${nd(d.year)}';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final paid = loan.paid;
    final muted = scheme.onSurfaceVariant;
    final strike = paid ? TextDecoration.lineThrough : null;
    final days = paid ? '${_day(loan.date)} · ${tr('শোধ', 'paid')} ${_day(loan.paidAt!)}' : _day(loan.date);
    return SoftCard(
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: () => showLoanSheet(context, existing: loan),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 6, 10),
          child: LayoutBuilder(
            builder: (context, box) => Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        loan.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 15.5,
                          color: paid ? muted : null,
                          decoration: strike,
                        ),
                      ),
                      if (loan.note.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          loan.note,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, color: muted),
                        ),
                      ],
                      const SizedBox(height: 2),
                      Text(days, style: TextStyle(fontSize: 13, color: muted)),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                // A very long amount (or a large phone font) shrinks instead of pushing the name out.
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: box.maxWidth * 0.4),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      formatMoney(loan.amount, withSymbol: true),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: paid ? muted : scheme.onSurface,
                        decoration: strike,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
                _Tick(loan: loan),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The round tick box, in the app's green.
class _Tick extends StatelessWidget {
  const _Tick({required this.loan});
  final Loan loan;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final green = AppColors.credit(context);
    return Semantics(
      checked: loan.paid,
      label: '${loan.name}, ${tr('শোধ', 'paid')}',
      child: Tooltip(
        message: loan.paid ? tr('আবার বাকি দেখান', 'Mark as unpaid') : tr('শোধ হয়েছে', 'Mark as paid'),
        excludeFromSemantics: true,
        child: InkResponse(
          key: ValueKey('loan-tick-${loan.id}'),
          radius: 26,
          onTap: () => toggleLoanPaid(context, loan),
          child: SizedBox.square(
            dimension: 48,
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: loan.paid ? green : green.withValues(alpha: dark ? 0.12 : 0.06),
                  border: Border.all(color: green, width: 2.2),
                ),
                child: loan.paid
                    ? Icon(Icons.check_rounded, size: 19, color: dark ? AppColors.ink : Colors.white)
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.any, required this.filter, required this.side, required this.plusBelow});

  /// This side has loans, only none that match the filter.
  final bool any;
  final LoanFilter filter;
  final LoanSide side;
  final bool plusBelow;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final title = !any
        ? (side == LoanSide.taken
              ? tr('কারও কাছ থেকে ধার নেওয়া নেই', 'No loans taken')
              : tr('কাউকে ধার দেওয়া নেই', 'No loans given'))
        : filter == LoanFilter.unpaid
        ? tr('কোনো ধার বাকি নেই', 'Nothing unpaid')
        : tr('এখনো কোনো ধার শোধ হয়নি', 'Nothing paid back yet');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Column(
        children: [
          Container(
            width: 76,
            height: 76,
            decoration: BoxDecoration(color: AppColors.brandGreen.withValues(alpha: 0.1), shape: BoxShape.circle),
            child: Icon(Icons.swap_horiz_rounded, size: 38, color: AppColors.credit(context)),
          ),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
          ),
          if (!any && plusBelow) ...[
            const SizedBox(height: 4),
            Text(
              tapTr(
                'নিচের + বাটন চেপে যোগ করুন',
                'Tap + below to add one',
                'নিচের + বাটনে ক্লিক করে যোগ করুন',
                'Click + below to add one',
              ),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
          ],
          if (!any && AppScope.of(context).allTransactions.isNotEmpty) ...[
            const SizedBox(height: 10),
            TextButton.icon(
              onPressed: () async {
                final nav = Navigator.of(context);
                final c = await pickCategoryForLoans(context);
                if (c != null) nav.push(MaterialPageRoute(builder: (_) => MoveToLoansScreen(category: c)));
              },
              icon: const Icon(Icons.drive_file_move_outline, size: 19),
              label: Text(tr('পুরনো ক্যাটাগরি থেকে আনুন', 'Bring entries from a category')),
            ),
          ],
        ],
      ),
    );
  }
}
