import 'package:flutter/material.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../widgets/category_avatar.dart';

/// নতুন ক্যাটাগরির নাম জিজ্ঞেস করে, তৈরি করে ফেরত দেয়।
Future<TxCategory?> showNewCategoryDialog(BuildContext context, {String initial = ''}) async {
  final name = await showNameDialog(context, title: 'নতুন ক্যাটাগরি', initial: initial, action: 'যোগ করুন');
  if (name == null || !context.mounted) return null;
  return AppScope.read(context).addCategory(name);
}

/// নাম লেখার ছোট ডায়ালগ (নতুন / নাম বদল)।
Future<String?> showNameDialog(
  BuildContext context, {
  required String title,
  String initial = '',
  String action = 'সেভ',
}) {
  final ctrl = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(hintText: 'যেমন: বাজার'),
        onSubmitted: (v) {
          if (v.trim().isNotEmpty) Navigator.pop(ctx, v.trim());
        },
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('বাতিল')),
        FilledButton(
          onPressed: () {
            if (ctrl.text.trim().isNotEmpty) Navigator.pop(ctx, ctrl.text.trim());
          },
          child: Text(action),
        ),
      ],
    ),
  );
}

/// খোঁজার ঘর সহ ক্যাটাগরি বাছাই (একটা)। নতুন ক্যাটাগরিও এখান থেকে যোগ করা যায়।
Future<TxCategory?> showCategoryPicker(
  BuildContext context, {
  TxType? type,
  int? excludeId,
  String title = 'ক্যাটাগরি বাছুন',
  bool allowCreate = true,
}) {
  return showModalBottomSheet<TxCategory>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _CategoryPicker(type: type, excludeId: excludeId, title: title, allowCreate: allowCreate),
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

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.75,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 10),
                  TextField(
                    controller: search,
                    autofocus: false,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(hintText: 'খুঁজুন বা নতুন নাম লিখুন', prefixIcon: Icon(Icons.search)),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                children: [
                  if (widget.allowCreate && q.isNotEmpty && !exact)
                    ListTile(
                      leading: const CircleAvatar(child: Icon(Icons.add)),
                      title: Text('নতুন ক্যাটাগরি: "$q"'),
                      onTap: () async {
                        final nav = Navigator.of(context);
                        final c = await AppScope.read(context).addCategory(q);
                        nav.pop(c);
                      },
                    ),
                  if (widget.allowCreate && q.isEmpty)
                    ListTile(
                      leading: const CircleAvatar(child: Icon(Icons.add)),
                      title: const Text('নতুন ক্যাটাগরি'),
                      onTap: () async {
                        final nav = Navigator.of(context);
                        final c = await showNewCategoryDialog(context);
                        if (c != null) nav.pop(c);
                      },
                    ),
                  for (final c in list)
                    ListTile(
                      leading: CategoryAvatar(category: c),
                      title: Text(c.name),
                      trailing: Text('${state.usage[c.id] ?? 0}', style: Theme.of(context).textTheme.bodySmall),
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
