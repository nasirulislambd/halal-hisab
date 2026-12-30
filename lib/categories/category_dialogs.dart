import 'package:flutter/material.dart';

import '../data/models.dart';
import '../l10n/lang.dart';
import '../state/app_state.dart';
import '../widgets/category_avatar.dart';
import 'category_tree.dart';

/// Asks for a new category name, creates it and returns it.
/// The person can also put it inside a main category (as a sub-category).
/// With [parentId] it starts inside that main category.
Future<TxCategory?> showNewCategoryDialog(BuildContext context, {String initial = '', int? parentId}) async {
  final result = await showDialog<(String, int?)>(
    context: context,
    builder: (_) => _NewCategoryDialog(initial: initial, parentId: parentId),
  );
  if (result == null || !context.mounted) return null;
  return AppScope.read(context).addCategory(result.$1, parentId: result.$2);
}

class _NewCategoryDialog extends StatefulWidget {
  const _NewCategoryDialog({required this.initial, this.parentId});
  final String initial;
  final int? parentId;

  @override
  State<_NewCategoryDialog> createState() => _NewCategoryDialogState();
}

class _NewCategoryDialogState extends State<_NewCategoryDialog> {
  late final ctrl = TextEditingController(text: widget.initial);
  late int? parentId = widget.parentId;

  @override
  void dispose() {
    ctrl.dispose();
    super.dispose();
  }

  void _done() {
    final name = AppState.cleanName(ctrl.text);
    if (name.isNotEmpty) Navigator.pop(context, (name, parentId));
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final mains = state.mainCategoriesByUsage();
    final parent = parentId == null ? null : state.categoryById[parentId];
    return AlertDialog(
      title: Text(parent == null ? tr('নতুন ক্যাটাগরি', 'New category') : tr('নতুন সাব-ক্যাটাগরি', 'New sub-category')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: ctrl,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(hintText: tr('যেমন: বাজার', 'e.g. Groceries')),
            onSubmitted: (_) => _done(),
          ),
          if (mains.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              tr('কোন ক্যাটাগরির ভিতরে? (ঐচ্ছিক)', 'Inside which category? (optional)'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 6),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(alignment: Alignment.centerLeft),
              icon: Icon(parent == null ? Icons.folder_outlined : Icons.subdirectory_arrow_right_rounded, size: 18),
              label: Text(
                parent?.name ?? tr('কোনোটা না (মূল ক্যাটাগরি)', 'None (main category)'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onPressed: () async {
                final p = await showCategoryPicker(
                  context,
                  title: tr('কোন ক্যাটাগরির ভিতরে?', 'Inside which category?'),
                  mainsOnly: true,
                  allowCreate: false,
                  noneLabel: tr('কোনোটা না (মূল ক্যাটাগরি)', 'None (main category)'),
                );
                if (p == null || !mounted) return;
                setState(() => parentId = p.id == _noneId ? null : p.id);
              },
            ),
          ],
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('বাতিল', 'Cancel'))),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(96, 44)),
          onPressed: _done,
          child: Text(tr('যোগ করুন', 'Add')),
        ),
      ],
    );
  }
}

/// Small dialog to type a name (new / rename).
Future<String?> showNameDialog(BuildContext context, {required String title, String initial = '', String? action}) {
  final ctrl = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(hintText: tr('যেমন: বাজার', 'e.g. Groceries')),
        onSubmitted: (v) {
          final n = AppState.cleanName(v);
          if (n.isNotEmpty) Navigator.pop(ctx, n);
        },
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('বাতিল', 'Cancel'))),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(96, 44)),
          onPressed: () {
            final n = AppState.cleanName(ctrl.text);
            if (n.isNotEmpty) Navigator.pop(ctx, n);
          },
          child: Text(action ?? tr('সেভ', 'Save')),
        ),
      ],
    ),
  );
}

/// Returned by the picker when its "none" row ([noneLabel]) is tapped.
const _noneId = -1;
const noneCategory = TxCategory(id: _noneId, name: '', color: 0);

/// Category picker with a search box (one category), most used first. The arrow of a main category
/// opens its sub-categories, as in the filter; a search opens them by itself. New categories (and sub-categories) can be added here too.
Future<TxCategory?> showCategoryPicker(
  BuildContext context, {
  TxType? type,
  int? excludeId,
  Set<int> excludeIds = const {},
  String? title,
  bool allowCreate = true,
  bool mainsOnly = false,
  String? noneLabel,
}) {
  return showModalBottomSheet<TxCategory>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _CategoryPicker(
      type: type,
      exclude: {...excludeIds, ?excludeId},
      title: title ?? tr('ক্যাটাগরি বাছুন', 'Choose category'),
      allowCreate: allowCreate,
      mainsOnly: mainsOnly,
      noneLabel: noneLabel,
    ),
  );
}

class _CategoryPicker extends StatefulWidget {
  const _CategoryPicker({
    this.type,
    required this.exclude,
    required this.title,
    required this.allowCreate,
    required this.mainsOnly,
    this.noneLabel,
  });
  final TxType? type;
  final Set<int> exclude;
  final String title;
  final bool allowCreate;
  final bool mainsOnly;
  final String? noneLabel;

  @override
  State<_CategoryPicker> createState() => _CategoryPickerState();
}

class _CategoryPickerState extends State<_CategoryPicker> {
  final search = TextEditingController();
  final _open = <int>{};

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Widget _tile(AppState state, TxCategory c, {VoidCallback? onArrow, bool open = false}) => ListTile(
    contentPadding: EdgeInsets.only(left: c.isSub ? 36 : 16, right: onArrow == null ? 56 : 4),
    leading: CategoryAvatar(category: c, size: c.isSub ? 34 : 40),
    title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w600)),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          nd(c.isSub ? (state.usage[c.id] ?? 0) : state.usageWithSubs(c.id!)),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (onArrow != null)
          IconButton(
            tooltip: open
                ? tr('সাব-ক্যাটাগরি লুকান', 'Hide sub-categories')
                : tr('সাব-ক্যাটাগরি দেখুন', 'Show sub-categories'),
            onPressed: onArrow,
            icon: AnimatedRotation(
              turns: open ? 0.5 : 0,
              duration: const Duration(milliseconds: 150),
              child: const Icon(Icons.expand_more_rounded),
            ),
          ),
      ],
    ),
    onTap: () => Navigator.pop(context, c),
  );

  List<Widget> _group(AppState state, CategoryGroup g, {required bool searching}) {
    final id = g.main.id!;
    final subs = g.subs.where((c) => !widget.exclude.contains(c.id)).toList();
    final showMain = !widget.exclude.contains(id) && !g.main.archived;
    // What the search found among the sub-categories is always in sight.
    final open = !showMain || (searching && g.subHit) || _open.contains(id);
    return [
      if (showMain)
        _tile(
          state,
          g.main,
          open: open,
          onArrow: subs.isEmpty || (searching && g.subHit)
              ? null
              : () => setState(() => _open.remove(id) || _open.add(id)),
        ),
      if (open)
        for (final c in subs) _tile(state, c),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final q = search.text.trim();
    final ql = q.toLowerCase();
    final groups = widget.mainsOnly
        ? [
            for (final m in state.mainCategoriesByUsage())
              if (m.name.toLowerCase().contains(ql)) CategoryGroup(m, const []),
          ]
        : categoryGroups(state, q, widget.type);
    final exact = state.findCategoryByName(q) != null;
    final scheme = Theme.of(context).colorScheme;

    Widget addTile(String text, IconData icon, VoidCallback onTap) => ListTile(
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(color: scheme.primaryContainer, borderRadius: BorderRadius.circular(14)),
        child: Icon(icon, color: scheme.onPrimaryContainer),
      ),
      title: Text(text, style: const TextStyle(fontWeight: FontWeight.w600)),
      onTap: onTap,
    );

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.75,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 12),
                  TextField(
                    controller: search,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: widget.allowCreate
                          ? tr('খুঁজুন বা নতুন নাম লিখুন', 'Search or type a new name')
                          : tr('খুঁজুন', 'Search'),
                      prefixIcon: const Icon(Icons.search_rounded),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                children: [
                  if (widget.noneLabel != null && ql.isEmpty)
                    addTile(widget.noneLabel!, Icons.folder_outlined, () => Navigator.pop(context, noneCategory)),
                  if (widget.allowCreate && q.isNotEmpty && !exact) ...[
                    addTile(tr('নতুন ক্যাটাগরি: "$q"', 'New category: "$q"'), Icons.add_rounded, () async {
                      final nav = Navigator.of(context);
                      final c = await AppScope.read(context).addCategory(q);
                      nav.pop(c);
                    }),
                    if (state.mainCategories.isNotEmpty && AppState.splitPath(q).$2 == null)
                      addTile(
                        tr('"$q" কোনো ক্যাটাগরির ভিতরে সাব-ক্যাটাগরি হিসেবে', '"$q" as a sub-category of…'),
                        Icons.subdirectory_arrow_right_rounded,
                        () async {
                          final nav = Navigator.of(context);
                          final c = await showNewCategoryDialog(
                            context,
                            initial: q,
                            parentId: state.mainCategoriesByUsage().first.id,
                          );
                          if (c != null) nav.pop(c);
                        },
                      ),
                  ],
                  if (widget.allowCreate && q.isEmpty)
                    addTile(
                      tr('নতুন ক্যাটাগরি / সাব-ক্যাটাগরি', 'New category / sub-category'),
                      Icons.add_rounded,
                      () async {
                        final nav = Navigator.of(context);
                        final c = await showNewCategoryDialog(context);
                        if (c != null) nav.pop(c);
                      },
                    ),
                  for (final g in groups) ..._group(state, g, searching: ql.isNotEmpty),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
