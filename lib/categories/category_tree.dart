import 'package:flutter/material.dart';

import '../data/models.dart';
import '../l10n/lang.dart';
import '../state/app_state.dart';

/// One main category of the checklist with the sub-categories shown under it.
class CategoryGroup {
  const CategoryGroup(this.main, this.subs, {this.mainHit = true, this.subHit = false});
  final TxCategory main;
  final List<TxCategory> subs;

  /// The search found the main category itself (always true without a search).
  final bool mainHit;

  /// The search found one of [subs] by its own name, so the group opens to show it.
  final bool subHit;
}

/// Main categories, most used first, each with its own sub-categories. With a [query], only
/// what it finds: a main category brings all its sub-categories, a sub-category its main one.
/// With [type], what is used most for that type comes first.
List<CategoryGroup> categoryGroups(AppState state, [String query = '', TxType? type]) {
  final q = query.trim().toLowerCase();
  bool hit(String s) => s.toLowerCase().contains(q);
  final groups = <CategoryGroup>[];
  for (final m in state.mainCategoriesByUsage(type)) {
    final subs = state.subsByUsage(m.id!, type).where((c) => !c.archived).toList();
    if (m.archived && subs.isEmpty) continue;
    if (q.isEmpty) {
      groups.add(CategoryGroup(m, subs));
      continue;
    }
    final mainHit = hit(m.name);
    final hits = subs.where((c) => hit(c.name) || (!mainHit && hit(state.categoryLabel(c)))).toList();
    if (!mainHit && hits.isEmpty) continue;
    groups.add(CategoryGroup(m, mainHit ? subs : hits, mainHit: mainHit, subHit: hits.isNotEmpty));
  }
  return groups;
}

/// [selected] after a tap on [c]. A chosen main category stands for all its sub-categories, so
/// they are not kept next to it; taking one of them out leaves the others chosen one by one.
Set<int> toggleCategory(AppState state, Set<int> selected, TxCategory c) {
  final s = {...selected};
  final id = c.id!;
  if (!c.isSub) {
    final wasOn = s.contains(id);
    s.removeAll(state.withSubs([id]));
    if (!wasOn) s.add(id);
  } else if (s.remove(c.parentId)) {
    s
      ..addAll(state.subsOf(c.parentId!).map((x) => x.id!))
      ..remove(id);
  } else if (!s.remove(id)) {
    s.add(id);
  }
  return s;
}

/// [selected] with everything in [groups] added ("Select all", also after a search).
Set<int> selectGroups(AppState state, Set<int> selected, List<CategoryGroup> groups) {
  final s = {...selected};
  for (final g in groups) {
    if (g.mainHit) {
      s
        ..removeAll(state.withSubs([g.main.id!]))
        ..add(g.main.id!);
    } else if (!s.contains(g.main.id)) {
      s.addAll(g.subs.map((c) => c.id!));
    }
  }
  return s;
}

/// Checklist of categories for the filter and the report: only main categories at first; the
/// arrow of one opens its sub-categories. The box of a main category shows a dash when only
/// some of its sub-categories are chosen.
class CategoryTree extends StatefulWidget {
  const CategoryTree({
    super.key,
    required this.selected,
    required this.onChanged,
    this.query = '',
    this.dense = false,
    this.shrinkWrap = false,
    this.padding = EdgeInsets.zero,
  });

  final Set<int> selected;
  final ValueChanged<Set<int>> onChanged;
  final String query;
  final bool dense;
  final bool shrinkWrap;
  final EdgeInsets padding;

  @override
  State<CategoryTree> createState() => _CategoryTreeState();
}

class _CategoryTreeState extends State<CategoryTree> {
  /// Main categories that are open. A search has its own, so the list is as it was after it.
  Set<int>? _open;
  Set<int>? _openInSearch;

  bool get _searching => widget.query.trim().isNotEmpty;

  @override
  void didUpdateWidget(CategoryTree old) {
    super.didUpdateWidget(old);
    if (old.query.trim() == widget.query.trim()) return;
    _openInSearch = null;
    // What was ticked during the search must not be hidden after it.
    if (!_searching) _open = {...?_open, ..._partlyChosen(AppScope.read(context))};
  }

  /// Main categories with only some sub-categories chosen.
  Set<int> _partlyChosen(AppState state) => {
    for (final id in widget.selected)
      if (state.categoryById[id]?.parentId case final parent? when !widget.selected.contains(parent)) parent,
  };

  void _toggleOpen(Set<int> open, int id, BuildContext group) {
    setState(() => open.remove(id) || open.add(id));
    if (open.contains(id)) WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(group));
  }

  /// Scrolls so that the sub-categories that were opened can be seen: first this list, then the
  /// page around it (the filter sheet), each only as far as needed.
  void _reveal(BuildContext group) {
    if (!group.mounted) return;
    const duration = Duration(milliseconds: 200);
    const curve = Curves.easeOutCubic;
    final box = group.findRenderObject()! as RenderBox;
    final list = Scrollable.of(group).position;
    final fits = box.size.height <= list.viewportDimension;
    list.ensureVisible(
      box,
      duration: duration,
      curve: curve,
      alignmentPolicy: fits
          ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
          : ScrollPositionAlignmentPolicy.explicit, // too tall: the main category goes to the top
    );
    Scrollable.maybeOf(context)?.position.ensureVisible(
      context.findRenderObject()!,
      duration: duration,
      curve: curve,
      alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final groups = categoryGroups(state, widget.query);
    final open = _searching
        ? _openInSearch ??= {
            for (final g in groups)
              if (g.subHit) g.main.id!,
          }
        : _open ??= _partlyChosen(state);
    return ListView(
      shrinkWrap: widget.shrinkWrap,
      padding: widget.padding,
      children: [
        for (final g in groups)
          Builder(
            key: ValueKey(g.main.id),
            builder: (group) => Column(
              children: [
                _mainTile(state, g, open.contains(g.main.id), () => _toggleOpen(open, g.main.id!, group)),
                if (open.contains(g.main.id))
                  for (final c in g.subs) _subTile(state, c),
              ],
            ),
          ),
      ],
    );
  }

  Widget _mainTile(AppState state, CategoryGroup g, bool isOpen, VoidCallback onArrow) {
    final c = g.main;
    final all = state.subsOf(c.id!);
    final chosen = widget.selected.contains(c.id);
    final some = chosen ? 0 : all.where((x) => widget.selected.contains(x.id)).length;
    return CheckboxListTile(
      dense: widget.dense,
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: all.isEmpty
          ? null
          : some > 0
          ? Text(
              tr(
                '${nd(all.length)}টির মধ্যে ${nd(some)}টি সাব-ক্যাটাগরি',
                '$some of ${all.length} sub-categor${all.length == 1 ? 'y' : 'ies'}',
              ),
            )
          : Text(tr('${nd(all.length)}টি সাব-ক্যাটাগরি', '${all.length} sub-categor${all.length == 1 ? 'y' : 'ies'}')),
      secondary: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(nd(state.usageWithSubs(c.id!)), style: Theme.of(context).textTheme.bodySmall),
          if (g.subs.isEmpty)
            const SizedBox(width: 48)
          else
            IconButton(
              tooltip: isOpen
                  ? tr('সাব-ক্যাটাগরি লুকান', 'Hide sub-categories')
                  : tr('সাব-ক্যাটাগরি দেখুন', 'Show sub-categories'),
              onPressed: onArrow,
              icon: AnimatedRotation(
                turns: isOpen ? 0.5 : 0,
                duration: const Duration(milliseconds: 150),
                child: const Icon(Icons.expand_more_rounded),
              ),
            ),
        ],
      ),
      tristate: true,
      value: chosen ? true : (some > 0 ? null : false),
      onChanged: (_) => widget.onChanged(toggleCategory(state, widget.selected, c)),
    );
  }

  Widget _subTile(AppState state, TxCategory c) => CheckboxListTile(
    dense: widget.dense,
    contentPadding: const EdgeInsets.only(left: 32, right: 48),
    controlAffinity: ListTileControlAffinity.leading,
    title: Text(c.name),
    secondary: Text(nd(state.usage[c.id] ?? 0), style: Theme.of(context).textTheme.bodySmall),
    value: widget.selected.contains(c.id) || widget.selected.contains(c.parentId),
    onChanged: (_) => widget.onChanged(toggleCategory(state, widget.selected, c)),
  );
}
