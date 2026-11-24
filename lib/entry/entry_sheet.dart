import 'package:flutter/material.dart';

import '../categories/category_dialogs.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../utils/bn_date.dart';
import '../utils/money.dart';

/// নতুন লেনদেন যোগ বা পুরনোটা এডিট করার শিট (নিচ থেকে ওঠে)।
Future<void> showEntrySheet(BuildContext context, {TxType type = TxType.debit, Txn? existing}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => EntrySheet(initialType: existing?.type ?? type, existing: existing),
  );
}

class EntrySheet extends StatefulWidget {
  const EntrySheet({super.key, required this.initialType, this.existing});
  final TxType initialType;
  final Txn? existing;

  @override
  State<EntrySheet> createState() => _EntrySheetState();
}

class _EntrySheetState extends State<EntrySheet> {
  late TxType type = widget.initialType;
  late final TextEditingController amountCtrl;
  TextEditingController? noteCtrl; // Autocomplete-এর নিজের কন্ট্রোলার
  late String noteText = widget.existing?.note ?? '';
  late DateTime dateTime = widget.existing?.dateTime ?? DateTime.now();
  int? categoryId;
  String? error;
  String? savedInfo;
  bool saving = false;
  final amountFocus = FocusNode();

  bool get editing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    amountCtrl = TextEditingController(text: e == null ? '' : plainMoney(e.amount).replaceAll('.00', ''));
    categoryId = e?.categoryId;
    if (!editing) {
      WidgetsBinding.instance.addPostFrameCallback((_) => amountFocus.requestFocus());
    }
  }

  @override
  void dispose() {
    amountCtrl.dispose();
    amountFocus.dispose();
    super.dispose();
  }

  void _insertOp(String op) {
    final sel = amountCtrl.selection;
    final text = amountCtrl.text;
    final start = sel.isValid ? sel.start : text.length;
    final end = sel.isValid ? sel.end : text.length;
    final next = text.replaceRange(start, end, op);
    amountCtrl.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + op.length),
    );
    setState(() {});
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: dateTime,
      firstDate: DateTime(2000),
      lastDate: DateTime(DateTime.now().year + 5),
    );
    if (d != null) {
      setState(() => dateTime = DateTime(d.year, d.month, d.day, dateTime.hour, dateTime.minute));
    }
  }

  Future<void> _pickTime() async {
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(dateTime));
    if (t != null) {
      setState(() => dateTime = DateTime(dateTime.year, dateTime.month, dateTime.day, t.hour, t.minute));
    }
  }

  Future<void> _save({required bool another}) async {
    final amount = evaluateAmount(amountCtrl.text);
    if (amount == null || amount <= 0) {
      setState(() => error = 'সঠিক টাকার পরিমাণ লিখুন');
      return;
    }
    if (categoryId == null) {
      setState(() => error = 'একটা ক্যাটাগরি বাছুন');
      return;
    }
    setState(() {
      error = null;
      saving = true;
    });
    final state = AppScope.read(context);
    final note = (noteCtrl?.text ?? noteText).trim();
    if (editing) {
      await state.updateTxn(widget.existing!.copyWith(
        type: type,
        amount: amount,
        dateTime: dateTime,
        categoryId: categoryId,
        note: note,
      ));
      if (mounted) Navigator.pop(context);
      return;
    }
    await state.addTxn(Txn(
      type: type,
      amount: amount,
      dateTime: dateTime,
      categoryId: categoryId!,
      note: note,
      createdAt: DateTime.now(),
    ));
    if (!mounted) return;
    if (!another) {
      Navigator.pop(context);
      return;
    }
    // "সেভ করে আরেকটা": তারিখ ও ধরন একই থাকে, টাকা ও নোট খালি হয়।
    setState(() {
      savedInfo = '✓ সেভ হয়েছে: ${state.categoryName(categoryId!)} ${formatMoney(amount)}';
      amountCtrl.clear();
      noteCtrl?.clear();
      noteText = '';
      saving = false;
    });
    amountFocus.requestFocus();
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('লেনদেনটি মুছবেন?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('না')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.negative),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('মুছুন'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await AppScope.read(context).deleteTxn(widget.existing!.id!);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final accent = type == TxType.credit ? AppColors.brandGreen : AppColors.debit;
    final preview = hasOperator(amountCtrl.text) ? evaluateAmount(amountCtrl.text) : null;

    // বেশি ব্যবহৃত ক্যাটাগরি আগে; বাছাই করাটা সবসময় দেখাবে
    var chips = state.categoriesByUsage(type: type).take(12).toList();
    if (categoryId != null && !chips.any((c) => c.id == categoryId)) {
      final sel = state.categoryById[categoryId];
      if (sel != null) chips = [sel, ...chips.take(11)];
    }

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(editing ? 'লেনদেন এডিট' : 'নতুন লেনদেন',
                      style: Theme.of(context).textTheme.titleLarge),
                ),
                if (editing)
                  IconButton(
                    tooltip: 'মুছুন',
                    onPressed: _delete,
                    icon: const Icon(Icons.delete_outline, color: AppColors.negative),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            SegmentedButton<TxType>(
              segments: const [
                ButtonSegment(value: TxType.debit, label: Text('খরচ'), icon: Icon(Icons.remove)),
                ButtonSegment(value: TxType.credit, label: Text('আয়'), icon: Icon(Icons.add)),
              ],
              selected: {type},
              showSelectedIcon: false,
              style: ButtonStyle(
                backgroundColor: WidgetStateProperty.resolveWith(
                  (s) => s.contains(WidgetState.selected) ? accent : null,
                ),
                foregroundColor: WidgetStateProperty.resolveWith(
                  (s) => s.contains(WidgetState.selected) ? Colors.white : null,
                ),
              ),
              onSelectionChanged: (s) => setState(() => type = s.first),
            ),
            const SizedBox(height: 14),

            // টাকা
            TextField(
              controller: amountCtrl,
              focusNode: amountFocus,
              keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
              style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: accent),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: '0',
                prefixText: '$taka ',
                prefixStyle: TextStyle(fontSize: 26, color: accent, fontWeight: FontWeight.w700),
                helperText: preview == null ? null : '= ${formatMoney(preview, withSymbol: true)}',
                helperStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                for (final op in ['+', '−', '×', '÷'])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ActionChip(
                      label: Text(op, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                      onPressed: () => _insertOp(op),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                const Spacer(),
                Text('ক্যালকুলেটর', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
              ],
            ),
            const SizedBox(height: 14),

            // ক্যাটাগরি
            Row(
              children: [
                Text('ক্যাটাগরি', style: Theme.of(context).textTheme.titleSmall),
                const Spacer(),
                TextButton.icon(
                  onPressed: () async {
                    final c = await showCategoryPicker(context, type: type);
                    if (c != null) setState(() => categoryId = c.id);
                  },
                  icon: const Icon(Icons.search, size: 18),
                  label: const Text('সব / নতুন'),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final c in chips)
                  ChoiceChip(
                    label: Text(c.name),
                    selected: c.id == categoryId,
                    showCheckmark: false,
                    selectedColor: accent,
                    labelStyle: TextStyle(color: c.id == categoryId ? Colors.white : null),
                    onSelected: (_) => setState(() => categoryId = c.id),
                  ),
                ActionChip(
                  avatar: const Icon(Icons.add, size: 18),
                  label: const Text('নতুন'),
                  onPressed: () async {
                    final c = await showNewCategoryDialog(context);
                    if (c != null) setState(() => categoryId = c.id);
                  },
                ),
              ],
            ),
            const SizedBox(height: 14),

            // নোট (আগের নোট থেকে সাজেশন)
            Autocomplete<String>(
              initialValue: TextEditingValue(text: noteText),
              optionsBuilder: (v) {
                final q = v.text.trim().toLowerCase();
                if (q.isEmpty) return const Iterable<String>.empty();
                return state.noteSuggestions.where((n) => n.toLowerCase().contains(q) && n.toLowerCase() != q).take(6);
              },
              onSelected: (v) => noteText = v,
              fieldViewBuilder: (context, ctrl, focus, onSubmit) {
                noteCtrl = ctrl;
                return TextField(
                  controller: ctrl,
                  focusNode: focus,
                  textCapitalization: TextCapitalization.sentences,
                  onChanged: (v) => noteText = v,
                  decoration: const InputDecoration(hintText: 'নোট (ঐচ্ছিক)', prefixIcon: Icon(Icons.notes)),
                );
              },
            ),
            const SizedBox(height: 12),

            // তারিখ ও সময়
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: OutlinedButton.icon(
                    onPressed: _pickDate,
                    icon: const Icon(Icons.event, size: 18),
                    label: Text(fmtDateLong(dateTime)),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: OutlinedButton.icon(
                    onPressed: _pickTime,
                    icon: const Icon(Icons.schedule, size: 18),
                    label: Text(fmtTime(dateTime)),
                  ),
                ),
              ],
            ),

            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(error!, style: const TextStyle(color: AppColors.negative, fontWeight: FontWeight.w600)),
              ),
            if (savedInfo != null && error == null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(savedInfo!, style: const TextStyle(color: AppColors.brandGreen, fontWeight: FontWeight.w600)),
              ),
            const SizedBox(height: 16),

            Row(
              children: [
                if (!editing) ...[
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                      onPressed: saving ? null : () => _save(another: true),
                      child: const Text('সেভ করে আরেকটা'),
                    ),
                  ),
                  const SizedBox(width: 10),
                ] else ...[
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                      onPressed: () => Navigator.pop(context),
                      child: const Text('বাতিল'),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(50),
                    ),
                    onPressed: saving ? null : () => _save(another: false),
                    child: const Text('সেভ', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
