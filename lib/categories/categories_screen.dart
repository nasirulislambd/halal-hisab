import 'package:flutter/material.dart';

import '../data/models.dart';
import '../l10n/lang.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/category_avatar.dart';
import '../widgets/glass.dart';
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
    final list = state.categories.where((c) => q.isEmpty || c.name.toLowerCase().contains(q)).toList();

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
                else
                  SoftCard(
                    child: Column(
                      children: [
                        for (var i = 0; i < list.length; i++) ...[
                          if (i > 0) const Divider(indent: 70, endIndent: 16),
                          ListTile(
                            contentPadding: const EdgeInsets.fromLTRB(14, 2, 8, 2),
                            leading: CategoryAvatar(category: list[i]),
                            title: Text(list[i].name, style: const TextStyle(fontWeight: FontWeight.w600)),
                            subtitle: Text(txnCount(state.usage[list[i].id] ?? 0)),
                            trailing: const Icon(Icons.more_horiz_rounded),
                            onTap: () => _actions(list[i], state.usage[list[i].id] ?? 0),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _actions(TxCategory c, int uses) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: CategoryAvatar(category: c),
                title: Text(c.name, style: Theme.of(ctx).textTheme.titleLarge),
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
                leading: const Icon(Icons.delete_outline_rounded),
                title: Text(tr('মুছে ফেলুন', 'Delete')),
                subtitle: uses > 0 ? Text(tr('লেনদেন আছে, আগে মার্জ করুন', 'Has transactions, merge it first')) : null,
                enabled: uses == 0,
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

  Future<void> _rename(TxCategory c) async {
    final name = await showNameDialog(context, title: tr('নাম বদলান', 'Rename'), initial: c.name);
    if (name == null || !mounted) return;
    final state = AppScope.read(context);
    final other = state.findCategoryByName(name);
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
                GestureDetector(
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
                        ? Icon(Icons.check_rounded, color: col.computeLuminance() > 0.4 ? AppColors.ink : Colors.white)
                        : null,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _merge(TxCategory from, int uses) async {
    final into = await showCategoryPicker(
      context,
      excludeId: from.id,
      title: tr('"${from.name}" কোনটার সাথে মিশবে?', 'Merge "${from.name}" into…'),
      allowCreate: false,
    );
    if (into == null || !mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('মার্জ নিশ্চিত করুন', 'Confirm merge')),
        content: Text(
          tr(
            '"${from.name}"-এর ${nd(uses)}টি লেনদেন "${into.name}"-এ চলে যাবে এবং "${from.name}" মুছে যাবে। এটা ফেরত নেওয়া যাবে না।',
            '$uses transactions of "${from.name}" will move to "${into.name}" and "${from.name}" will be deleted. This cannot be undone.',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('বাতিল', 'Cancel'))),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(96, 44)),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('মার্জ করুন', 'Merge')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await AppScope.read(context).mergeCategory(from.id!, into.id!);
    _snack(tr('মার্জ হয়েছে', 'Merged'));
  }

  void _snack(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
}
