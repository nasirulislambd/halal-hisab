import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../state/app_state.dart';
import '../l10n/lang.dart';
import '../theme/app_colors.dart';
import '../utils/money.dart';

/// ক্যাটাগরি অনুযায়ী ডোনাট চার্ট। আয় সবুজের শেডে, খরচ ধূসরের শেডে।
/// ২% এর ছোট টুকরোগুলো একসাথে "অন্যান্য"। মাঝখানে মোট টাকা।
class CategoryDonut extends StatelessWidget {
  const CategoryDonut({
    super.key,
    required this.slices,
    required this.centerLabel,
    required this.centerAmount,
    this.onTapCategory,
  });

  final List<CategorySlice> slices;
  final String centerLabel;
  final int centerAmount;
  final ValueChanged<int>? onTapCategory;

  static const double minPercent = 2;

  @override
  Widget build(BuildContext context) {
    final big = slices.where((s) => s.percent >= minPercent).toList();
    final small = slices.where((s) => s.percent < minPercent).toList();
    final smallPct = small.fold<double>(0, (a, s) => a + s.percent);
    final shown = <CategorySlice>[...big];
    if (small.isNotEmpty) {
      final others =
          CategorySlice(
              categoryId: null,
              name: tr('অন্যান্য', 'Others'),
              type: small.first.type,
              amount: small.fold(0, (a, s) => a + s.amount),
              count: small.fold(0, (a, s) => a + s.count),
            )
            ..percent = smallPct
            ..color = AppColors.others;
      shown.add(others);
    }
    final scheme = Theme.of(context).colorScheme;

    return AspectRatio(
      aspectRatio: 1.3,
      child: Stack(
        alignment: Alignment.center,
        children: [
          PieChart(
            PieChartData(
              sectionsSpace: 3,
              centerSpaceRadius: 78,
              startDegreeOffset: -90,
              pieTouchData: PieTouchData(
                touchCallback: (event, response) {
                  if (event is! FlTapUpEvent || onTapCategory == null) return;
                  final i = response?.touchedSection?.touchedSectionIndex ?? -1;
                  if (i < 0 || i >= shown.length) return;
                  final id = shown[i].categoryId;
                  if (id != null) onTapCategory!(id);
                },
              ),
              sections: [
                for (final s in shown)
                  PieChartSectionData(
                    value: s.amount.toDouble(),
                    color: s.color,
                    radius: 34,
                    showTitle: s.percent >= 8,
                    title: '${nd(s.percent.toStringAsFixed(0))}%',
                    titleStyle: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: _onColor(s.color)),
                  ),
              ],
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                centerLabel,
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 2),
              SizedBox(
                width: 140,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    formatMoney(centerAmount, withSymbol: true),
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                      color: centerAmount < 0 ? AppColors.negative(context) : scheme.onSurface,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static Color _onColor(Color c) => c.computeLuminance() > 0.45 ? AppColors.ink : AppColors.white;
}
