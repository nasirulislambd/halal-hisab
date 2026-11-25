import 'package:flutter/material.dart';

import '../data/models.dart';
import '../l10n/lang.dart';
import '../state/app_state.dart';
import '../widgets/category_avatar.dart';

/// Asks for a new category name, creates it and returns it.
Future<TxCategory?> showNewCategoryDialog(BuildContext context, {String initial = ''}) async {
  final name = await showNameDialog(
    context,
    title: tr('নতুন ক্যাটাগরি', 'New category'),
    initial: initial,
    action: tr('যোগ করুন', 'Add'),
  );
  if (name == null || !context.mounted) return null;
  return AppScope.read(context).addCategory(name);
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
          if (v.trim().isNotEmpty) Navigator.pop(ctx, v.trim());
        },
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('বাতিল', 'Cancel'))),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(96, 44)),
          onPressed: () {
            if (ctrl.text.trim().isNotEmpty) Navigator.pop(ctx, ctrl.text.trim());
          },
          child: Text(action ?? tr('সেভ', 'Save')),
        ),
      ],
    ),
  );
}

/// Category picker with a search box (one category). New categories can be added here too.
Future<TxCategory?> showCategoryPicker(
  BuildContext context, {
  TxType? type,
  int? excludeId,
  String? title,
  bool allowCreate = true,
}) {
  return showModalBottomSheet<TxCategory>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _CategoryPicker(
      type: type,
      excludeId: excludeId,
      title: title ?? tr('ক্যাটাগরি বাছুন', 'Choose category'),
      allowCreate: allowCreate,
    ),
  );
}

class _CategoryPicker extends StatefulWidget {
  const _CategoryPicker({this.type, this.excludeId, required this.title, required this.allowCreate});
  final TxType? type;
  final int? excludeId;
  final String title;
  final bool allowCreate;

  @override
  State<_CategoryPicker> createState() => _CategoryPickerState();
}

class _CategoryPickerState extends State<_CategoryPicker> {
  final search = TextEditingController();

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final q = search.text.trim();
    final ql = q.toLowerCase();
    final list = state
        .categoriesByUsage(type: widget.type)
        .where((c) => c.id != widget.excludeId && (ql.isEmpty || c.name.toLowerCase().contains(ql)))
        .toList();
    final exact = state.findCategoryByName(q) != null;
    final scheme = Theme.of(context).colorScheme;

    Widget addTile(String text, VoidCallback onTap) => ListTile(
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(color: scheme.primaryContainer, borderRadius: BorderRadius.circular(14)),
        child: Icon(Icons.add_rounded, color: scheme.onPrimaryContainer),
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
                      hintText: tr('খুঁজুন বা নতুন নাম লিখুন', 'Search or type a new name'),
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
                  if (widget.allowCreate && q.isNotEmpty && !exact)
                    addTile(tr('নতুন ক্যাটাগরি: "$q"', 'New category: "$q"'), () async {
                      final nav = Navigator.of(context);
                      final c = await AppScope.read(context).addCategory(q);
                      nav.pop(c);
                    }),
                  if (widget.allowCreate && q.isEmpty)
                    addTile(tr('নতুন ক্যাটাগরি', 'New category'), () async {
                      final nav = Navigator.of(context);
                      final c = await showNewCategoryDialog(context);
                      if (c != null) nav.pop(c);
                    }),
                  for (final c in list)
                    ListTile(
                      leading: CategoryAvatar(category: c),
                      title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                      trailing: Text(nd(state.usage[c.id] ?? 0), style: Theme.of(context).textTheme.bodySmall),
                      onTap: () => Navigator.pop(context, c),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
