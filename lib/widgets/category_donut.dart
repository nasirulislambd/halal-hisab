import 'dart:async';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../state/app_state.dart';
import '../l10n/lang.dart';
import '../theme/app_colors.dart';
import '../utils/money.dart';

/// Donut chart by category. Income in green shades, expenses in grey/yellow shades.
/// Slices under 2% are grouped as "Others". The total is in the middle.
/// Tapping a slice shows a small popup with its amount; tapping the popup opens
/// that category's entries.
class CategoryDonut extends StatefulWidget {
  const CategoryDonut({
    super.key,
    required this.slices,
    required this.centerLabel,
    required this.centerAmount,
    this.signed = false,
    this.onTapCategory,
  });

  final List<CategorySlice> slices;
  final String centerLabel;
  final int centerAmount;

  /// Show + or − before the middle amount (the balance), like the balance card does.
  final bool signed;
  final ValueChanged<CategorySlice>? onTapCategory;

  static const double minPercent = 2;

  @override
  State<CategoryDonut> createState() => _CategoryDonutState();
}

class _CategoryDonutState extends State<CategoryDonut> {
  int? _selected;
  Offset _at = Offset.zero;
  Timer? _hide;

  @override
  void didUpdateWidget(CategoryDonut old) {
    super.didUpdateWidget(old);
    if (old.slices != widget.slices) _selected = null;
  }

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  void _select(int? i, Offset at) {
    _hide?.cancel();
    setState(() {
      _selected = i;
      _at = at;
    });
    if (i != null) {
      _hide = Timer(const Duration(seconds: 6), () {
        if (mounted) setState(() => _selected = null);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final slices = widget.slices;
    final minPercent = CategoryDonut.minPercent;
    final onTapCategory = widget.onTapCategory;
    final centerLabel = widget.centerLabel;
    final centerAmount = widget.centerAmount;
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

    final sel = _selected != null && _selected! < shown.length ? shown[_selected!] : null;

    // With a very large phone font the % labels and the middle amount would run into each
    // other, so the chart's own small texts grow only a little; the lists below grow fully.
    // A screen reader reads the chart as one sentence; the list below it has the details.
    final spoken = [
      '$centerLabel ${formatMoney(centerAmount, withSymbol: true)}',
      for (final s in shown) '${s.name} ${nd(s.percent.toStringAsFixed(0))}%',
    ].join(', ');
    return Semantics(
      label: spoken,
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.15,
        // The ring has a fixed size, so a wide card (the Windows app) gets no tall empty box.
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: AspectRatio(
              aspectRatio: 1.3,
              child: LayoutBuilder(
                builder: (context, box) => Stack(
                  alignment: Alignment.center,
                  clipBehavior: Clip.none,
                  children: [
                    PieChart(
                      PieChartData(
                        sectionsSpace: 3,
                        centerSpaceRadius: 78,
                        startDegreeOffset: -90,
                        pieTouchData: PieTouchData(
                          // A hand over a slice shows it can be clicked (the Windows app, a mouse).
                          mouseCursorResolver: (_, r) => (r?.touchedSection?.touchedSectionIndex ?? -1) >= 0
                              ? SystemMouseCursors.click
                              : MouseCursor.defer,
                          touchCallback: (event, response) {
                            if (event is! FlTapUpEvent) return;
                            final i = response?.touchedSection?.touchedSectionIndex ?? -1;
                            if (i < 0 || i >= shown.length) {
                              _select(null, Offset.zero);
                              return;
                            }
                            _select(i == _selected ? null : i, event.localPosition);
                          },
                        ),
                        sections: [
                          for (var k = 0; k < shown.length; k++)
                            PieChartSectionData(
                              value: shown[k].amount.toDouble(),
                              color: shown[k].color.withValues(alpha: sel == null || _selected == k ? 1 : 0.45),
                              radius: _selected == k ? 42 : 34,
                              showTitle: shown[k].percent >= 8,
                              title: '${nd(shown[k].percent.toStringAsFixed(0))}%',
                              titleStyle: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: _onColor(shown[k].color),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 130,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              centerLabel,
                              style: TextStyle(
                                color: scheme.onSurfaceVariant,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        SizedBox(
                          width: 130,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              formatMoney(centerAmount, withSymbol: true, showPlus: widget.signed),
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
                    if (sel != null) _bubble(context, sel, box, onTapCategory),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _bubble(BuildContext context, CategorySlice s, BoxConstraints box, ValueChanged<CategorySlice>? onTap) {
    const w = 200.0, h = 104.0;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final left = (_at.dx - w / 2).clamp(0.0, box.maxWidth - w);
    var top = _at.dy - h - 14;
    if (top < 0) top = _at.dy + 14;
    top = top.clamp(0.0, box.maxHeight - h);
    final canOpen = s.categoryId != null && onTap != null;
    return Positioned(
      left: left,
      top: top,
      width: w,
      child: MouseRegion(
        cursor: canOpen ? SystemMouseCursors.click : MouseCursor.defer,
        child: GestureDetector(
          onTap: () {
            if (canOpen) onTap(s);
            _select(null, Offset.zero);
          },
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0.85, end: 1),
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutBack,
            builder: (context, v, child) => Transform.scale(scale: v, child: child),
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(
                color: dark ? const Color(0xFF222E28) : Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: s.color, width: 1.5),
                boxShadow: [
                  BoxShadow(color: Colors.black.withValues(alpha: 0.14), blurRadius: 16, offset: const Offset(0, 4)),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(color: s.color, shape: BoxShape.circle),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          s.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      formatMoney(s.amount, withSymbol: true),
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                  ),
                  Text(
                    '${nd(s.percent.toStringAsFixed(1))}% · ${txnCount(s.count)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                  if (canOpen)
                    Text(
                      tapTr(
                        'চাপ দিয়ে এন্ট্রিগুলো দেখুন ›',
                        'Tap to see the entries ›',
                        'ক্লিক করে এন্ট্রিগুলো দেখুন ›',
                        'Click to see the entries ›',
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.brandGreen),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static Color _onColor(Color c) => c.computeLuminance() > 0.45 ? AppColors.ink : AppColors.white;
}
