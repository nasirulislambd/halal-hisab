import 'package:flutter/material.dart';

import '../l10n/lang.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import 'filter_sheet.dart';

/// A banner that is always visible while a filter is set, with × to clear it,
/// so a forgotten filter never shows misleading totals.
class FilterBanner extends StatelessWidget {
  const FilterBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return ValueListenableBuilder(
      valueListenable: state.searching,
      builder: (context, searching, _) {
        // The open search bar already shows what is searched for.
        final shown = searching ? state.filter.copyWith(search: '') : state.filter;
        if (shown.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
          child: Container(
            decoration: BoxDecoration(gradient: AppColors.greenGradient, borderRadius: BorderRadius.circular(20)),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: () => showFilterSheet(context),
                borderRadius: BorderRadius.circular(20),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 2, 0),
                  child: Row(
                    children: [
                      const Icon(Icons.filter_alt_rounded, color: AppColors.limeGreen, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          shown.describe(state.categoryLabels),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13.5),
                        ),
                      ),
                      IconButton(
                        tooltip: tr('ফিল্টার মুছুন', 'Clear filter'),
                        onPressed: state.clearFilter,
                        icon: const Icon(Icons.close_rounded, color: Colors.white),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
