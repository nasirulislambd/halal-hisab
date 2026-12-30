import 'package:flutter/material.dart';

import '../data/models.dart';
import '../l10n/lang.dart';
import '../loans/move_to_loans_screen.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/category_avatar.dart';
import '../widgets/glass.dart';
import '../widgets/undo_snack.dart';
import 'category_dialogs.dart';

/// Manage categories: add, rename, recolour, merge into another, delete.
class CategoriesScreen extends StatefulWidget {
  const CategoriesScreen({super.key});

  @override
  State<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends State<CategoriesScreen> {
  final search = TextEditingController();

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final q = search.text.trim().toLowerCase();

    // Main categories, most used first; each one's sub-categories right under it.
    final rows = <TxCategory>[];
    for (final m in state.mainCategoriesByUsage()) {
      final subs = state.subsByUsage(m.id!);
      final mainHit = q.isEmpty || m.name.toLowerCase().contains(q);
      final subHits = subs.where((c) => mainHit || c.name.toLowerCase().contains(q)).toList();
      if (!mainHit && subHits.isEmpty) continue;
      rows
        ..add(m)
        ..addAll(subHits);
    }

    return GlassPage(
      title: tr('ক্যাটাগরি (${nd(state.categories.length)})', 'Categories (${state.categories.length})'),
      floating: FloatingActionButton.extended(
        onPressed: () => showNewCategoryDialog(context),
        icon: const Icon(Icons.add_rounded),
        label: Text(tr('নতুন ক্যাটাগরি', 'New category'), style: const TextStyle(fontWeight: FontWeight.w700)),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              controller: search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: tr('খুঁজুন', 'Search'),
                prefixIcon: const Icon(Icons.search_rounded),
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
              children: [
                if (state.categories.isEmpty)
                  SoftCard(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Text(
                        tr(
                          'এখনো কোনো ক্যাটাগরি নেই। "নতুন ক্যাটাগরি" চেপে নিজের মতো তৈরি করুন, অথবা লেনদেন যোগ করার সময় "নতুন" চাপুন। ফাইল থেকে ইমপোর্ট করলে ফাইলের ক্যাটাগরিগুলো নিজে থেকেই তৈরি হবে।',
                          'No categories yet. Tap "New category" to make your own, or "New" while adding an entry. Importing a file creates its categories for you.',
                        ),
                        style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, height: 1.4),
                      ),
                    ),
                  )
                else ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 0, 6, 10),
                    child: Text(
                      tapTr(
                        'বেশি ব্যবহৃত আগে। কোনো ক্যাটাগরিতে চাপ দিয়ে সাব-ক্যাটাগরি যোগ, অন্য ক্যাটাগরিতে সরানো বা মার্জ করুন।',
                        'Most used first. Tap a category to add a sub-category, move it or merge it.',
                        'বেশি ব্যবহৃত আগে। কোনো ক্যাটাগরিতে ক্লিক করে সাব-ক্যাটাগরি যোগ, অন্য ক্যাটাগরিতে সরানো বা মার্জ করুন।',
                        'Most used first. Click a category to add a sub-category, move it or merge it.',
                      ),
                      style: TextStyle(fontSize: 12.5, color: Theme.of(context).colorScheme.onSurfaceVariant),
                    ),
                  ),
                  SoftCard(
                    child: Column(
                      children: [
                        for (var i = 0; i < rows.length; i++) ...[
                          if (i > 0) Divider(indent: rows[i].isSub ? 98 : 70, endIndent: 16),
                          _CategoryRow(category: rows[i], onTap: () => _actions(rows[i])),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _actions(TxCategory c) {
    final state = AppScope.read(context);
    final uses = state.usage[c.id] ?? 0;
    final subs = state.subsOf(c.id!);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: CategoryAvatar(category: c),
                title: Text(c.name, style: Theme.of(ctx).textTheme.titleLarge),
                subtitle: c.isSub ? Text('${tr('ভিতরে', 'in')} ${state.categoryById[c.parentId]?.name ?? ''}') : null,
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: Text(tr('নাম বদলান', 'Rename')),
                onTap: () async {
                  Navigator.pop(ctx);
                  await _rename(c);
                },
              ),
              ListTile(
                leading: const Icon(Icons.palette_outlined),
                title: Text(tr('রঙ বদলান', 'Change colour')),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickColor(c);
                },
              ),
              if (!c.isSub)
                ListTile(
                  leading: const Icon(Icons.create_new_folder_outlined),
                  title: Text(tr('সাব-ক্যাটাগরি যোগ করুন', 'Add sub-category')),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await showNewCategoryDialog(context, parentId: c.id);
                  },
                ),
              ListTile(
                leading: const Icon(Icons.subdirectory_arrow_right_rounded),
                title: Text(
                  c.isSub
                      ? tr('অন্য ক্যাটাগরির ভিতরে সরান', 'Move into another category')
                      : tr('অন্য ক্যাটাগরির সাব-ক্যাটাগরি বানান', 'Make it a sub-category of…'),
                ),
                subtitle: Text(tr('সব লেনদেন সাথে যাবে', 'All its transactions go with it')),
                onTap: () async {
                  Navigator.pop(ctx);
                  await _makeSub(c);
                },
              ),
              if (c.isSub)
                ListTile(
                  leading: const Icon(Icons.drive_folder_upload_outlined),
                  title: Text(tr('মূল ক্যাটাগরি বানান', 'Make it a main category')),
                  onTap: () async {
                    Navigator.pop(ctx);
                    final ok = await AppScope.read(context).makeMainCategory(c.id!);
                    _snack(
                      ok
                          ? tr('"${c.name}" এখন মূল ক্যাটাগরি', '"${c.name}" is now a main category')
                          : tr(
                              '"${c.name}" নামে মূল ক্যাটাগরি আগেই আছে। চাইলে মার্জ করুন।',
                              'A main category "${c.name}" already exists. You can merge instead.',
                            ),
                    );
                  },
                ),
              ListTile(
                leading: const Icon(Icons.merge_type_rounded),
                title: Text(tr('অন্য ক্যাটাগরির সাথে মার্জ করুন', 'Merge into another category')),
                subtitle: Text(tr('এর সব লেনদেন অন্যটায় চলে যাবে', 'All its transactions move to the other one')),
                onTap: () async {
                  Navigator.pop(ctx);
                  await _merge(c, uses);
                },
              ),
              ListTile(
                leading: const Icon(Icons.swap_horiz_rounded),
                title: Text(tr('দেনা-পাওনায় নিন', 'Move to Loans')),
                subtitle: Text(
                  tr('কোনগুলো যাবে বেছে নিন, ব্যালেন্স একই থাকবে', 'Choose which entries; the balance stays the same'),
                ),
                enabled: state.usageWithSubs(c.id!) > 0,
                onTap: () {
                  Navigator.pop(ctx);
                  Navigator.of(context).push(MaterialPageRoute(builder: (_) => MoveToLoansScreen(category: c)));
                },
              ),
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded),
                title: Text(tr('মুছে ফেলুন', 'Delete')),
                subtitle: uses > 0
                    ? Text(tr('লেনদেন আছে, আগে মার্জ করুন', 'Has transactions, merge it first'))
                    : subs.isNotEmpty
                    ? Text(tr('ভিতরে সাব-ক্যাটাগরি আছে', 'Has sub-categories inside'))
                    : null,
                enabled: uses == 0 && subs.isEmpty,
                onTap: () async {
                  Navigator.pop(ctx);
                  await AppScope.read(context).deleteCategory(c.id!);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _makeSub(TxCategory c) async {
    final state = AppScope.read(context);
    final parent = await showCategoryPicker(
      context,
      mainsOnly: true,
      excludeIds: {c.id!, ?c.parentId},
      allowCreate: false,
      title: tr('"${c.name}" কোন ক্যাটাগরির ভিতরে যাবে?', 'Put "${c.name}" inside…'),
    );
    if (parent == null || !mounted) return;
    final subs = state.subsOf(c.id!);
    final uses = state.usageWithSubs(c.id!);
    final ok = await _confirm(
      tr('সাব-ক্যাটাগরি বানান', 'Make sub-category'),
      tr(
        '"${c.name}" এখন "${parent.name}"-এর ভিতরে যাবে, সাথে ${nd(uses)}টি লেনদেন।'
            '${subs.isEmpty ? '' : ' এর ${nd(subs.length)}টি সাব-ক্যাটাগরিও "${parent.name}"-এর সাব-ক্যাটাগরি হবে।'}'
            ' পরে চাইলে আবার মূল ক্যাটাগরি বানানো যাবে।',
        '"${c.name}" will go inside "${parent.name}" with its $uses transactions.'
            '${subs.isEmpty ? '' : ' Its ${subs.length} sub-categories also become sub-categories of "${parent.name}".'}'
            ' You can make it a main category again later.',
      ),
      tr('সরান', 'Move'),
    );
    if (!ok || !mounted) return;
    await state.makeSubCategory(c.id!, parent.id!);
    _snack(tr('"${c.name}" এখন "${parent.name}"-এর ভিতরে', '"${c.name}" is now inside "${parent.name}"'));
  }

  Future<bool> _confirm(String title, String body, String action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('বাতিল', 'Cancel'))),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(96, 44)),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _rename(TxCategory c) async {
    final name = await showNameDialog(context, title: tr('নাম বদলান', 'Rename'), initial: c.name);
    if (name == null || !mounted) return;
    final state = AppScope.read(context);
    final other = state.findChild(c.parentId, name);
    if (other != null && other.id != c.id) {
      _snack(
        tr('"$name" নামে আগেই ক্যাটাগরি আছে। চাইলে মার্জ করুন।', '"$name" already exists. You can merge instead.'),
      );
      return;
    }
    await state.updateCategory(c.copyWith(name: name));
  }

  void _pickColor(TxCategory c) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
          child: Wrap(
            spacing: 16,
            runSpacing: 16,
            children: [
              for (final col in AppColors.categoryPalette)
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    onTap: () {
                      AppScope.read(context).updateCategory(c.copyWith(color: col.toARGB32()));
                      Navigator.pop(ctx);
                    },
                    child: Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: col,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: Colors.white, width: 2),
                        boxShadow: [
                          BoxShadow(color: col.withValues(alpha: 0.4), blurRadius: 8, offset: const Offset(0, 3)),
                        ],
                      ),
                      child: col.toARGB32() == c.color
                          ? Icon(
                              Icons.check_rounded,
                              color: col.computeLuminance() > 0.4 ? AppColors.ink : Colors.white,
                            )
                          : null,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _merge(TxCategory from, int uses) async {
    final state = AppScope.read(context);
    final subs = state.subsOf(from.id!);
    final into = await showCategoryPicker(
      context,
      // Not into itself or its own sub-categories
      excludeIds: {from.id!, for (final s in subs) s.id!},
      title: tr('"${from.name}" কোনটার সাথে মিশবে?', 'Merge "${from.name}" into…'),
      allowCreate: false,
    );
    if (into == null || !mounted) return;
    final intoName = state.categoryLabel(into);
    final parentName = state.categoryName(state.rootId(into.id!));
    final ok = await _confirm(
      tr('মার্জ নিশ্চিত করুন', 'Confirm merge'),
      tr(
        '"${from.name}"-এর ${nd(uses)}টি লেনদেন "$intoName"-এ চলে যাবে এবং "${from.name}" মুছে যাবে।'
            '${subs.isEmpty ? '' : ' এর ${nd(subs.length)}টি সাব-ক্যাটাগরি "$parentName"-এর ভিতরে যাবে।'}',
        '$uses transactions of "${from.name}" will move to "$intoName" and "${from.name}" will be deleted.'
            '${subs.isEmpty ? '' : ' Its ${subs.length} sub-categories move inside "$parentName".'}',
      ),
      tr('মার্জ করুন', 'Merge'),
    );
    if (!ok || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final merged = await state.mergeCategory(from.id!, into.id!);
    if (merged == null) return;
    showUndoSnack(
      messenger,
      tr('"${from.name}" এখন "$intoName"-এর সাথে', '"${from.name}" merged into "$intoName"'),
      () => state.undoMerge(merged),
      seconds: 8,
    );
  }

  void _snack(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({required this.category, required this.onTap});
  final TxCategory category;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = category;
    final subs = state.subsOf(c.id!);
    final own = state.usage[c.id] ?? 0;
    final parts = [
      txnCount(c.isSub ? own : state.usageWithSubs(c.id!)),
      if (subs.isNotEmpty)
        tr('${nd(subs.length)}টি সাব-ক্যাটাগরি', subs.length == 1 ? '1 sub-category' : '${subs.length} sub-categories'),
    ];
    return ListTile(
      contentPadding: EdgeInsets.fromLTRB(c.isSub ? 42 : 14, 2, 8, 2),
      leading: c.isSub
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.subdirectory_arrow_right_rounded,
                  size: 18,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 4),
                CategoryAvatar(category: c, size: 34),
              ],
            )
          : CategoryAvatar(category: c),
      title: Text(c.name, style: TextStyle(fontWeight: c.isSub ? FontWeight.w500 : FontWeight.w600)),
      subtitle: Text(parts.join(' · ')),
      trailing: const Icon(Icons.more_horiz_rounded),
      onTap: onTap,
    );
  }
}
