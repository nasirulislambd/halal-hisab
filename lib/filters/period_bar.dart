import 'package:flutter/material.dart';

import '../state/app_state.dart';
import 'period.dart';

/// এক ট্যাপে পিরিয়ড বদলানোর চিপ, নিচে কোন তারিখ থেকে কোন তারিখ দেখাচ্ছে।
class PeriodBar extends StatelessWidget {
  const PeriodBar({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final overridden = state.filterOverridesPeriod;

    return Material(
      color: scheme.surface,
      child: Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  for (final k in PeriodKind.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(k.label),
                        selected: !overridden && state.period.kind == k,
                        onSelected: overridden ? null : (_) => _select(context, state, k),
                        avatar: k == PeriodKind.custom ? const Icon(Icons.edit_calendar, size: 18) : null,
                        showCheckmark: false,
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
              child: Text(
                overridden
                    ? 'ফিল্টারের তারিখ চলছে: ${state.window.describe()}'
                    : state.window.describe(),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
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
      helpText: 'তারিখ বাছাই করুন',
    );
    if (picked != null) {
      state.setPeriod(PeriodSelection(PeriodKind.custom, customFrom: picked.start, customTo: picked.end));
    }
  }
}
