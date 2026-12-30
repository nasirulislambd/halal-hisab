import 'dart:math';

import 'package:flutter/material.dart';

import '../categories/category_tree.dart';
import '../l10n/lang.dart';
import '../state/app_state.dart';
import '../widgets/glass.dart';
import 'filter_criteria.dart';

/// On a phone the filter comes up from the bottom; on a wide window (the Windows app, a tablet)
/// it opens as a panel on the right, like desktop apps, so the list stays in view.
Future<void> showFilterSheet(BuildContext context) {
  if (MediaQuery.sizeOf(context).width >= 760) {
    return showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: tr('বন্ধ', 'Close'),
      barrierColor: Colors.black26,
      transitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (context, _, _) => Align(
        alignment: Alignment.centerRight,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Material(
              color: Theme.of(context).colorScheme.surface,
              elevation: 6,
              borderRadius: BorderRadius.circular(24),
              clipBehavior: Clip.antiAlias,
              child: const SizedBox(width: 420, child: FilterSheet(panel: true)),
            ),
          ),
        ),
      ),
      transitionBuilder: (context, anim, _, child) => SlideTransition(
        position: Tween(
          begin: const Offset(0.15, 0),
          end: Offset.zero,
        ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
        child: FadeTransition(opacity: anim, child: child),
      ),
    );
  }
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const FilterSheet(),
  );
}

/// The filter: income or expense, and categories. (Dates are the period chips, words the search box.)
class FilterSheet extends StatefulWidget {
  const FilterSheet({super.key, this.panel = false});

  /// Shown as the side panel of a wide window instead of a bottom sheet.
  final bool panel;

  @override
  State<FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<FilterSheet> {
  late FilterCriteria f = AppScope.read(context).filter;
  final catSearch = TextEditingController();

  @override
  void dispose() {
    catSearch.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;

    Widget body(ScrollController? scroll) => Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(20, widget.panel ? 14 : 0, widget.panel ? 8 : 20, 0),
          child: Row(
            children: [
              Expanded(child: Text(tr('ফিল্টার', 'Filter'), style: text.titleLarge)),
              TextButton(
                onPressed: f.isEmpty ? null : () => setState(() => f = FilterCriteria.empty),
                child: Text(tr('সব মুছুন', 'Clear all')),
              ),
              if (widget.panel)
                IconButton(
                  tooltip: tr('বন্ধ (Esc)', 'Close (Esc)'),
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            controller: scroll,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              _section(
                title: tr('আয় / খরচ', 'Income / expense'),
                child: SizedBox(
                  width: double.infinity,
                  child: PillToggle<TypeFilter>(
                    values: TypeFilter.values,
                    selected: f.type,
                    label: (t) => t.label,
                    onChanged: (t) => setState(() => f = f.copyWith(type: t)),
                  ),
                ),
              ),
              _section(
                title: tr('ক্যাটাগরি', 'Category'),
                // Nothing chosen = all of them
                info: f.categoryIds.isEmpty
                    ? tr('সব', 'All')
                    : tr('${nd(f.categoryIds.length)}টি বাছাই করা', '${f.categoryIds.length} selected'),
                onClear: f.categoryIds.isEmpty ? null : () => setState(() => f = f.copyWith(categoryIds: {})),
                child: Column(
                  children: [
                    TextField(
                      controller: catSearch,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: tr('ক্যাটাগরি খুঁজুন', 'Search categories'),
                        prefixIcon: const Icon(Icons.search_rounded),
                        isDense: true,
                      ),
                    ),
                    if (catSearch.text.trim().isEmpty)
                      const SizedBox(height: 4)
                    else
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: () => setState(() {
                            final state = AppScope.read(context);
                            f = f.copyWith(
                              categoryIds: selectGroups(state, f.categoryIds, categoryGroups(state, catSearch.text)),
                            );
                          }),
                          child: Text(tr('যা পাওয়া গেল সব বাছুন', 'Select all found')),
                        ),
                      ),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: max(280, MediaQuery.sizeOf(context).height * 0.42)),
                      child: CategoryTree(
                        query: catSearch.text,
                        dense: true,
                        shrinkWrap: true,
                        selected: f.categoryIds,
                        onChanged: (s) => setState(() => f = f.copyWith(categoryIds: s)),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
                onPressed: () {
                  AppScope.read(context).setFilter(f);
                  Navigator.pop(context);
                },
                icon: const Icon(Icons.check),
                label: Text(
                  f.isEmpty
                      ? tr('সব লেনদেন দেখুন', 'Show all transactions')
                      : () {
                          final n = AppScope.read(context).countWith(f);
                          return tr('${nd(n)}টি লেনদেন দেখুন', n == 1 ? 'Show 1 transaction' : 'Show $n transactions');
                        }(),
                ),
              ),
            ),
          ),
        ),
      ],
    );

    if (widget.panel) return body(null);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.9,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        builder: (context, scroll) => body(scroll),
      ),
    );
  }

  Widget _section({required String title, String? info, VoidCallback? onClear, required Widget child}) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SoftCard(
        padding: const EdgeInsets.fromLTRB(16, 4, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 44,
              child: Row(
                children: [
                  Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      info ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
                    ),
                  ),
                  if (onClear != null)
                    IconButton(
                      tooltip: tr('বাছাই মুছুন', 'Clear the selection'),
                      onPressed: onClear,
                      icon: const Icon(Icons.close_rounded, size: 20),
                    ),
                ],
              ),
            ),
            child,
          ],
        ),
      ),
    );
  }
}
