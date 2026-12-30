import 'package:flutter/material.dart';

import '../l10n/lang.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../utils/bn_date.dart';
import '../utils/money.dart';
import '../widgets/glass.dart';
import 'period.dart';

/// Chips to change the period with one tap; below them, the date range being shown.
class PeriodBar extends StatelessWidget {
  const PeriodBar({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The right edge fades out, so it is clear that the row scrolls to more chips.
          ShaderMask(
            shaderCallback: (r) => const LinearGradient(
              colors: [Colors.black, Colors.black, Colors.transparent],
              stops: [0, 0.9, 1],
            ).createShader(r),
            blendMode: BlendMode.dstIn,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  for (final k in PeriodKind.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: _PeriodChip(
                        label: k.label,
                        icon: k == PeriodKind.custom ? Icons.calendar_month_rounded : null,
                        selected: state.period.kind == k,
                        onTap: () => _select(context, state, k),
                      ),
                    ),
                ],
              ),
            ),
          ),
          // "All time" needs no "All dates" line under it.
          if (state.period.kind != PeriodKind.all)
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 8, 16, 0),
              child: Row(
                children: [
                  Icon(Icons.date_range_rounded, size: 15, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      state.window.describe(),
                      style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant, fontWeight: FontWeight.w500),
                    ),
                  ),
                  // Other tax years, one step at a time
                  if (state.period.kind == PeriodKind.taxYear)
                    TaxYearArrows(selection: state.period, onChanged: state.setPeriod),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _select(BuildContext context, AppState state, PeriodKind k) async {
    if (k != PeriodKind.custom) {
      state.setPeriod(PeriodSelection(k));
      return;
    }
    final picked = await showDatesSheet(context, state.period);
    if (picked != null) state.setPeriod(picked);
  }
}

class _PeriodChip extends StatelessWidget {
  const _PeriodChip({required this.label, required this.selected, required this.onTap, this.icon});
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    final bg = selected
        ? (dark ? AppColors.limeGreen : AppColors.deepGreen)
        : (dark ? Colors.white.withValues(alpha: 0.07) : Colors.white.withValues(alpha: 0.75));
    final fg = selected ? (dark ? AppColors.ink : Colors.white) : scheme.onSurface;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: selected ? Colors.transparent : (dark ? Colors.white12 : Colors.white)),
        boxShadow: selected && !dark
            ? [
                BoxShadow(
                  color: AppColors.deepGreen.withValues(alpha: 0.25),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ]
            : null,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: () {
            // A chip cut off at the edge moves fully into view.
            Scrollable.ensureVisible(context, alignment: 0.5, duration: const Duration(milliseconds: 220));
            onTap();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[Icon(icon, size: 16, color: fg), const SizedBox(width: 6)],
                Text(
                  label,
                  style: TextStyle(color: fg, fontWeight: selected ? FontWeight.w700 : FontWeight.w600, fontSize: 14),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// ‹ and › beside the dates of a tax year: the one before and the one after, up to the year that
/// is running now.
class TaxYearArrows extends StatelessWidget {
  const TaxYearArrows({super.key, required this.selection, required this.onChanged});
  final PeriodSelection selection;
  final ValueChanged<PeriodSelection> onChanged;

  @override
  Widget build(BuildContext context) {
    final last = PeriodSelection.lastTaxYear(DateTime.now());
    Widget step(int by, IconData icon, String tip) {
      final y = (selection.taxYear ?? last) + by;
      return IconButton(
        tooltip: tip,
        visualDensity: VisualDensity.compact,
        onPressed: y <= last + 1 && y >= 2000 ? () => onChanged(PeriodSelection(PeriodKind.taxYear, taxYear: y)) : null,
        icon: Icon(icon, size: 24),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        step(-1, Icons.chevron_left_rounded, tr('আগের বছর', 'Year before')),
        step(1, Icons.chevron_right_rounded, tr('পরের বছর', 'Next year')),
      ],
    );
  }
}

/// Asks for the dates of [PeriodKind.custom] (null = closed without choosing).
Future<PeriodSelection?> showDatesSheet(BuildContext context, PeriodSelection initial) =>
    showModalBottomSheet<PeriodSelection>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => DatesSheet(initial: initial),
    );

/// "Custom": from a day (or from the beginning) up to a day, with the balance on that day.
class DatesSheet extends StatefulWidget {
  const DatesSheet({super.key, required this.initial});
  final PeriodSelection initial;

  @override
  State<DatesSheet> createState() => _DatesSheetState();
}

class _DatesSheetState extends State<DatesSheet> {
  late DateTime? from;
  late DateTime to;

  @override
  void initState() {
    super.initState();
    final p = widget.initial;
    final custom = p.kind == PeriodKind.custom;
    from = custom ? p.customFrom : null;
    to = (custom ? p.customTo : null) ?? dayStart(DateTime.now());
  }

  Future<DateTime?> _pick(DateTime at, {DateTime? first, DateTime? last}) => showDatePicker(
    context: context,
    initialDate: at,
    firstDate: first ?? DateTime(2000),
    lastDate: last ?? DateTime(DateTime.now().year + 5),
  );

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final selection = PeriodSelection(PeriodKind.custom, customFrom: from, customTo: to);
    Widget row(String label, String value, VoidCallback onTap, {Widget? trailing}) => InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: const Icon(Icons.event_rounded),
          suffixIcon: trailing,
        ),
        child: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    );
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(tr('তারিখ বাছুন', 'Choose dates'), style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          row(
            tr('কবে থেকে', 'From'),
            from == null ? tr('একদম শুরু থেকে', 'The very beginning') : fmtDateLong(from!),
            () async {
              final d = await _pick(from ?? to, last: to);
              if (d != null) setState(() => from = d);
            },
            trailing: from == null
                ? null
                : IconButton(
                    tooltip: tr('একদম শুরু থেকে', 'From the very beginning'),
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: () => setState(() => from = null),
                  ),
          ),
          const SizedBox(height: 12),
          row(tr('কত তারিখ পর্যন্ত', 'Up to'), fmtDateLong(to), () async {
            final d = await _pick(to, first: from);
            if (d != null) setState(() => to = d);
          }),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            decoration: BoxDecoration(
              color: AppColors.brandGreen.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    tr('${fmtDateLong(to)}-এ ব্যালেন্স', 'Balance on ${fmtDateLong(to)}'),
                    style: TextStyle(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  formatMoney(state.balanceBefore(selection.window().end), withSymbol: true),
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          BigButton(
            label: tr('দেখান', 'Show'),
            icon: Icons.check_rounded,
            onTap: () => Navigator.pop(context, selection),
          ),
        ],
      ),
    );
  }
}
