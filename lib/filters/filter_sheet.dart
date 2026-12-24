import 'package:flutter/material.dart';

import '../l10n/lang.dart';
import '../state/app_state.dart';
import '../widgets/glass.dart';
import '../utils/bn_date.dart';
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

/// The 4 parts of the filter: date, type, category, note. Each can be turned on or off.
class FilterSheet extends StatefulWidget {
  const FilterSheet({super.key, this.panel = false});

  /// Shown as the side panel of a wide window instead of a bottom sheet.
  final bool panel;

  @override
  State<FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<FilterSheet> {
  late FilterCriteria f;
  late final TextEditingController noteCtrl;
  final catSearch = TextEditingController();

  @override
  void initState() {
    super.initState();
    f = AppScope.read(context).filter;
    noteCtrl = TextEditingController(text: f.note);
  }

  @override
  void dispose() {
    noteCtrl.dispose();
    catSearch.dispose();
    super.dispose();
  }

  Future<void> _pickDate(bool isFrom) async {
    final now = DateTime.now();
    final init = (isFrom ? f.from : f.to) ?? now;
    final d = await showDatePicker(
      context: context,
      initialDate: init,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 5),
    );
    if (d == null) return;
    setState(() => f = isFrom ? f.copyWith(from: d, useDate: true) : f.copyWith(to: d, useDate: true));
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final text = Theme.of(context).textTheme;
    final q = catSearch.text.trim().toLowerCase();
    final cats = state
        .categoriesByUsage()
        .where((c) => q.isEmpty || state.categoryLabel(c).toLowerCase().contains(q))
        .toList();

    Widget body(ScrollController? scroll) => Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(20, widget.panel ? 14 : 0, widget.panel ? 8 : 20, 0),
          child: Row(
            children: [
              Expanded(child: Text(tr('ফিল্টার', 'Filter'), style: text.titleLarge)),
              TextButton(
                onPressed: () => setState(() {
                  f = FilterCriteria.empty;
                  noteCtrl.clear();
                }),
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
              // 1. Date
              _section(
                title: tr('তারিখ', 'Date'),
                subtitle: tr(
                  'চালু থাকলে উপরের পিরিয়ডের বদলে এই তারিখ চলবে',
                  'When on, these dates replace the period above',
                ),
                value: f.useDate,
                onChanged: (v) => setState(() => f = f.copyWith(useDate: v)),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _pickDate(true),
                        icon: const Icon(Icons.event, size: 18),
                        label: Text(f.from == null ? tr('থেকে', 'From') : fmtDate(f.from!)),
                      ),
                    ),
                    const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Text('–')),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _pickDate(false),
                        icon: const Icon(Icons.event, size: 18),
                        label: Text(f.to == null ? tr('পর্যন্ত', 'To') : fmtDate(f.to!)),
                      ),
                    ),
                  ],
                ),
              ),
              // 2. Type
              _section(
                title: tr('আয় / খরচ', 'Income / expense'),
                value: f.useType,
                onChanged: (v) => setState(() => f = f.copyWith(useType: v)),
                child: SizedBox(
                  width: double.infinity,
                  child: PillToggle<TypeFilter>(
                    values: TypeFilter.values,
                    selected: f.type,
                    label: (t) => t.label,
                    onChanged: (t) => setState(() => f = f.copyWith(type: t, useType: true)),
                  ),
                ),
              ),
              // 3. Category
              _section(
                title: tr('ক্যাটাগরি', 'Category'),
                subtitle: f.categoryIds.isEmpty
                    ? null
                    : tr('${nd(f.categoryIds.length)}টি বাছাই করা', '${f.categoryIds.length} selected'),
                value: f.useCategories,
                onChanged: (v) => setState(() => f = f.copyWith(useCategories: v)),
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
                    Row(
                      children: [
                        TextButton(
                          onPressed: () => setState(
                            () => f = f.copyWith(
                              useCategories: true,
                              categoryIds: {...f.categoryIds, ...cats.map((c) => c.id!)},
                            ),
                          ),
                          child: Text(tr('সব বাছুন', 'Select all')),
                        ),
                        TextButton(
                          onPressed: () => setState(() => f = f.copyWith(categoryIds: {})),
                          child: Text(tr('কোনোটাই না', 'None')),
                        ),
                      ],
                    ),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 280),
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          for (final c in cats)
                            CheckboxListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              controlAffinity: ListTileControlAffinity.leading,
                              title: Text(state.categoryLabel(c)),
                              subtitle: c.isSub || state.subsOf(c.id!).isEmpty
                                  ? null
                                  : Text(tr('সাব-ক্যাটাগরি সহ', 'Includes its sub-categories')),
                              secondary: Text(nd(state.usage[c.id] ?? 0), style: Theme.of(context).textTheme.bodySmall),
                              value: f.categoryIds.contains(c.id),
                              onChanged: (v) {
                                final s = {...f.categoryIds};
                                v == true ? s.add(c.id!) : s.remove(c.id);
                                setState(() => f = f.copyWith(categoryIds: s, useCategories: true));
                              },
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              // 4. Note
              _section(
                title: tr('নোট', 'Note'),
                subtitle: tr('বড়/ছোট হাতের অক্ষর আলাদা ধরে না', 'Not case sensitive'),
                value: f.useNote,
                onChanged: (v) => setState(() => f = f.copyWith(useNote: v)),
                child: TextField(
                  controller: noteCtrl,
                  onChanged: (v) => setState(() => f = f.copyWith(note: v, useNote: true)),
                  decoration: InputDecoration(
                    hintText: tr('যেমন: medicine', 'e.g. medicine'),
                    prefixIcon: const Icon(Icons.notes_rounded),
                    isDense: true,
                  ),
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

  Widget _section({
    required String title,
    String? subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
    required Widget child,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SoftCard(
        padding: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CheckboxListTile(
                value: value,
                onChanged: (v) => onChanged(v ?? false),
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: subtitle == null ? null : Text(subtitle),
                contentPadding: EdgeInsets.zero,
              ),
              AnimatedOpacity(
                duration: const Duration(milliseconds: 150),
                // Not greyed out like a disabled control: using it switches the part on.
                opacity: value ? 1 : 0.82,
                child: Padding(padding: const EdgeInsets.only(left: 12), child: child),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
