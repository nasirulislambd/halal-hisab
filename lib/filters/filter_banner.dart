import 'package:flutter/material.dart';

import '../l10n/lang.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/glass.dart';
import 'filter_sheet.dart';

/// A banner that is always visible while a filter is set, with an on/off switch,
/// so a forgotten filter never shows misleading totals.
class FilterBanner extends StatelessWidget {
  const FilterBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    if (state.filter.isEmpty) return const SizedBox.shrink();
    final on = state.filterOn;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    final fg = on ? Colors.white : scheme.onSurface;

    final content = InkWell(
      onTap: () => showFilterSheet(context),
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 4, 6),
        child: Row(
          children: [
            Icon(
              on ? Icons.filter_alt_rounded : Icons.filter_alt_off_outlined,
              color: on ? AppColors.limeGreen : fg,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    on ? tr('ফিল্টার চালু', 'Filter on') : tr('ফিল্টার বন্ধ', 'Filter off'),
                    style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                  Text(
                    state.filter.describe(state.categoryLabels),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: fg.withValues(alpha: 0.85), fontSize: 12.5),
                  ),
                ],
              ),
            ),
            Switch(
              value: on,
              onChanged: state.setFilterOn,
              thumbColor: WidgetStatePropertyAll(on ? AppColors.deepGreen : scheme.outline),
              trackColor: WidgetStatePropertyAll(on ? AppColors.limeGreen : scheme.surfaceContainerHighest),
            ),
            IconButton(
              tooltip: tr('ফিল্টার মুছুন', 'Clear filter'),
              onPressed: state.clearFilter,
              icon: Icon(Icons.close_rounded, color: fg),
            ),
          ],
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
      child: on
          ? Container(
              decoration: BoxDecoration(gradient: AppColors.greenGradient, borderRadius: BorderRadius.circular(20)),
              child: Material(type: MaterialType.transparency, child: content),
            )
          : Glass(
              radius: 20,
              opacity: dark ? 0.08 : 0.7,
              child: Material(type: MaterialType.transparency, child: content),
            ),
    );
  }
}
