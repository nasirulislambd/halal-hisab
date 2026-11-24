import 'package:flutter/material.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/category_avatar.dart';
import 'category_dialogs.dart';

/// ক্যাটাগরি ম্যানেজ: যোগ, নাম বদল, রঙ বদল, অন্যটার সাথে মার্জ, মুছে ফেলা।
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

    return Scaffold(
      appBar: AppBar(title: Text('ক্যাটাগরি (${state.categories.length})')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showNewCategoryDialog(context),
        icon: const Icon(Icons.add),
        label: const Text('নতুন ক্যাটাগরি'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
            child: TextField(
              controller: search,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(hintText: 'খুঁজুন', prefixIcon: Icon(Icons.search), isDense: true),
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.only(bottom: 90),
              itemCount: list.length,
              itemBuilder: (_, i) {
                final c = list[i];
                final n = state.usage[c.id] ?? 0;
                return ListTile(
                  leading: CategoryAvatar(category: c),
                  title: Text(c.name),
                  subtitle: Text('$nটি লেনদেন'),
                  trailing: const Icon(Icons.more_vert),
                  onTap: () => _actions(c, n),
                );
              },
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
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(title: Text(c.name, style: Theme.of(ctx).textTheme.titleLarge)),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('নাম বদলান'),
              onTap: () async {
                Navigator.pop(ctx);
                await _rename(c);
              },
            ),
            ListTile(
              leading: const Icon(Icons.palette_outlined),
              title: const Text('রঙ বদলান'),
              onTap: () {
                Navigator.pop(ctx);
                _pickColor(c);
              },
            ),
            ListTile(
              leading: const Icon(Icons.merge_type),
              title: const Text('অন্য ক্যাটাগরির সাথে মার্জ করুন'),
              subtitle: const Text('এর সব লেনদেন অন্যটায় চলে যাবে'),
              onTap: () async {
                Navigator.pop(ctx);
                await _merge(c, uses);
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline, color: AppColors.negative),
              title: const Text('মুছে ফেলুন'),
              subtitle: uses > 0 ? const Text('লেনদেন আছে, আগে মার্জ করুন') : null,
              enabled: uses == 0,
              onTap: () async {
                Navigator.pop(ctx);
                await AppScope.read(context).deleteCategory(c.id!);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _rename(TxCategory c) async {
    final name = await showNameDialog(context, title: 'নাম বদলান', initial: c.name);
    if (name == null || !mounted) return;
    final state = AppScope.read(context);
    final other = state.findCategoryByName(name);
    if (other != null && other.id != c.id) {
      _snack('"$name" নামে আগেই ক্যাটাগরি আছে। চাইলে মার্জ করুন।');
      return;
    }
    await state.updateCategory(c.copyWith(name: name));
  }

  void _pickColor(TxCategory c) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Wrap(
            spacing: 14,
            runSpacing: 14,
            children: [
              for (final col in AppColors.categoryPalette)
                GestureDetector(
                  onTap: () {
                    AppScope.read(context).updateCategory(c.copyWith(color: col.toARGB32()));
                    Navigator.pop(ctx);
                  },
                  child: CircleAvatar(
                    radius: 22,
                    backgroundColor: col,
                    child: col.toARGB32() == c.color ? const Icon(Icons.check, color: Colors.white) : null,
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
      title: '"${from.name}" কোনটার সাথে মিশবে?',
      allowCreate: false,
    );
    if (into == null || !mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('মার্জ নিশ্চিত করুন'),
        content: Text('"${from.name}"-এর $usesটি লেনদেন "${into.name}"-এ চলে যাবে এবং "${from.name}" মুছে যাবে। এটা ফেরত নেওয়া যাবে না।'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('বাতিল')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('মার্জ করুন')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await AppScope.read(context).mergeCategory(from.id!, into.id!);
    _snack('মার্জ হয়েছে');
  }

  void _snack(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
}
