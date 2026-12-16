import 'package:flutter/material.dart';

import '../l10n/lang.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import 'period.dart';

/// Chips to change the period with one tap; below them, the date range being shown.
class PeriodBar extends StatelessWidget {
  const PeriodBar({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final overridden = state.filterOverridesPeriod;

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
                        selected: !overridden && state.period.kind == k,
                        enabled: !overridden,
                        onTap: () => _select(context, state, k),
                      ),
                    ),
                ],
              ),
            ),
          ),
          // "All time" needs no "All dates" line under it.
          if (overridden || state.period.kind != PeriodKind.all)
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 8, 16, 0),
              child: Row(
                children: [
                  Icon(Icons.date_range_rounded, size: 15, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      overridden
                          ? tr(
                              'ফিল্টারের তারিখ: ${state.window.describe()}',
                              'Filter dates: ${state.window.describe()}',
                            )
                          : state.window.describe(),
                      style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant, fontWeight: FontWeight.w500),
                    ),
                  ),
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
    final now = DateTime.now();
    final cur = state.period;
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 5),
      initialDateRange: cur.kind == PeriodKind.custom && cur.customFrom != null
          ? DateTimeRange(start: cur.customFrom!, end: cur.customTo!)
          : DateTimeRange(start: DateTime(now.year, now.month, 1), end: now),
      helpText: tr('তারিখ বাছাই করুন', 'Choose dates'),
    );
    if (picked != null) {
      state.setPeriod(PeriodSelection(PeriodKind.custom, customFrom: picked.start, customTo: picked.end));
    }
  }
}

class _PeriodChip extends StatelessWidget {
  const _PeriodChip({
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
    this.icon,
  });
  final String label;
  final bool selected;
  final bool enabled;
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
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: AnimatedContainer(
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
            onTap: enabled ? onTap : null,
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
      ),
    );
  }
}
