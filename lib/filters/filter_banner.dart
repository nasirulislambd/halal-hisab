import 'package:flutter/material.dart';

import '../state/app_state.dart';
import '../theme/app_colors.dart';
import 'filter_sheet.dart';

/// ফিল্টার সেট করা থাকলে সবসময় চোখে পড়ে এমন ব্যানার, সাথে অন/অফ সুইচ।
/// ফলে ভুলে ফিল্টার চালু রেখে ভুল হিসাব দেখার সুযোগ নেই।
class FilterBanner extends StatelessWidget {
  const FilterBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    if (state.filter.isEmpty) return const SizedBox.shrink();
    final on = state.filterOn;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bg = on ? AppColors.brandGreen : (dark ? Colors.white10 : const Color(0xFFE4E6E5));
    final fg = on ? AppColors.white : (dark ? Colors.white70 : AppColors.ink);

    return Material(
      color: bg,
      child: InkWell(
        onTap: () => showFilterSheet(context),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 6, 4),
          child: Row(
            children: [
              Icon(on ? Icons.filter_alt : Icons.filter_alt_off_outlined, color: fg, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(on ? 'ফিল্টার চালু' : 'ফিল্টার বন্ধ',
                        style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 13)),
                    Text(
                      state.filter.describe(state.categoryById),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: fg.withValues(alpha: 0.9), fontSize: 13),
                    ),
                  ],
                ),
              ),
              Switch(
                value: on,
                onChanged: state.setFilterOn,
                activeThumbColor: AppColors.limeGreen,
                activeTrackColor: AppColors.deepGreen,
              ),
              IconButton(
                tooltip: 'ফিল্টার মুছুন',
                onPressed: state.clearFilter,
                icon: Icon(Icons.close, color: fg),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
