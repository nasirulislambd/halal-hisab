import 'package:flutter/material.dart';

import '../categories/category_dialogs.dart';
import '../data/models.dart';
import '../l10n/lang.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../utils/bn_date.dart';
import '../utils/money.dart';
import '../widgets/glass.dart';
import '../widgets/saved_snack.dart';
import '../widgets/sheet_guard.dart';
import '../widgets/undo_snack.dart';

/// Confirm before deleting; after deleting, offer "Undo".
Future<bool> confirmAndDeleteTxn(BuildContext context, Txn txn) async {
  final state = AppScope.read(context);
  final messenger = ScaffoldMessenger.of(context);
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.delete_outline_rounded, size: 32),
      title: Text(tr('লেনদেনটি মুছবেন?', 'Delete this transaction?')),
      content: Text(
        '${state.categoryName(txn.categoryId)} · ${formatMoney(txn.amount, withSymbol: true)}\n${fmtDateLong(txn.dateTime)}',
        textAlign: TextAlign.center,
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('না', 'No'))),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.ink,
            foregroundColor: Colors.white,
            minimumSize: const Size(96, 44),
          ),
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(tr('মুছুন', 'Delete')),
        ),
      ],
    ),
  );
  if (ok != true) return false;
  final removed = await state.deleteTxn(txn.id!);
  if (removed == null) return false;
  showUndoSnack(messenger, tr('ট্রাশে গেছে', 'Moved to Trash'), () => state.restoreTxn(removed));
  return true;
}

/// The edit form was closed with "Add again": a new entry like this one, now.
class _Again {
  const _Again(this.like);
  final Txn like;
}

/// Sheet (slides up from the bottom) to add a new transaction or edit one. [like]: a new one that
/// starts with the type, amount, category and note of that entry.
Future<void> showEntrySheet(BuildContext context, {TxType type = TxType.debit, Txn? existing, Txn? like}) async {
  final state = AppScope.read(context);
  final messenger = ScaffoldMessenger.of(context);
  final tabs = DefaultTabController.maybeOf(context);
  final saved = await showGuardedSheet<Object>(
    context,
    child: EntrySheet(initialType: (existing ?? like)?.type ?? type, existing: existing, like: like),
  );
  if (saved is _Again && context.mounted) return showEntrySheet(context, like: saved.like);
  if (saved is! Txn) return;
  showSavedSnack(
    messenger: messenger,
    state: state,
    txn: saved,
    isNew: existing == null,
    openList: () => tabs?.animateTo(1),
  );
}

class EntrySheet extends StatefulWidget {
  const EntrySheet({super.key, required this.initialType, this.existing, this.like});
  final TxType initialType;
  final Txn? existing;

  /// A new entry starts as a copy of this one, with the date of now.
  final Txn? like;

  @override
  State<EntrySheet> createState() => _EntrySheetState();
}

class _EntrySheetState extends State<EntrySheet> {
  late TxType type = widget.initialType;
  late final TextEditingController amountCtrl;
  late final noteCtrl = TextEditingController(text: (widget.existing ?? widget.like)?.note ?? '');
  late DateTime dateTime = widget.existing?.dateTime ?? DateTime.now();
  int? categoryId;
  String? error;

  /// Which box the error is about, so it is shown right under that box.
  _Err? errorAt;
  String? savedInfo;

  /// What the boxes of a new entry held before anything was typed
  late (String, String) _untouched;
  bool saving = false;
  final amountFocus = FocusNode();

  bool get editing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing ?? widget.like;
    amountCtrl = TextEditingController(text: e == null ? '' : plainMoney(e.amount).replaceAll('.00', ''));
    categoryId = e?.categoryId;
    _untouched = (amountCtrl.text, noteCtrl.text);
    amountFocus.addListener(() {
      if (mounted) setState(() {});
    });
    if (!editing) {
      WidgetsBinding.instance.addPostFrameCallback((_) => amountFocus.requestFocus());
    }
  }

  @override
  void dispose() {
    amountCtrl.dispose();
    noteCtrl.dispose();
    amountFocus.dispose();
    super.dispose();
  }

  /// Something typed or changed would be lost when the sheet closes now.
  bool get _dirty {
    if (saving) return false;
    final e = widget.existing;
    if (e == null) return (amountCtrl.text, noteCtrl.text) != _untouched;
    return type != e.type ||
        evaluateAmount(amountCtrl.text) != e.amount ||
        noteCtrl.text.trim() != e.note.trim() ||
        dateTime != e.dateTime ||
        categoryId != e.categoryId;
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

  /// "=": puts the result of the sum (e.g. 450+50) in the amount box itself.
  void _equals() {
    final v = evaluateAmount(amountCtrl.text);
    if (v == null) {
      if (hasOperator(amountCtrl.text)) {
        setState(() {
          error = tr('হিসাবটা ঠিক নেই', 'The sum is not complete');
          errorAt = _Err.amount;
        });
      }
      return;
    }
    final text = plainMoney(v).replaceAll('.00', '');
    amountCtrl.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    setState(() => error = null);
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
      setState(() {
        error = tr('সঠিক টাকার পরিমাণ লিখুন', 'Enter a valid amount');
        errorAt = _Err.amount;
      });
      amountFocus.requestFocus();
      return;
    }
    // Not chosen, or gone meanwhile (deleted on another device)
    if (!AppScope.read(context).categoryById.containsKey(categoryId)) {
      categoryId = null;
      setState(() {
        error = tr('একটা ক্যাটাগরি বাছুন', 'Choose a category');
        errorAt = _Err.category;
      });
      FocusManager.instance.primaryFocus?.unfocus();
      return;
    }
    setState(() {
      error = null;
      saving = true;
    });
    final state = AppScope.read(context);
    final note = noteCtrl.text.trim();
    if (editing) {
      final t = widget.existing!.copyWith(
        type: type,
        amount: amount,
        dateTime: dateTime,
        categoryId: categoryId,
        note: note,
      );
      await state.updateTxn(t);
      if (mounted) Navigator.pop(context, t);
      return;
    }
    final t = await state.addTxn(
      Txn(
        type: type,
        amount: amount,
        dateTime: dateTime,
        categoryId: categoryId!,
        note: note,
        createdAt: DateTime.now(),
      ),
    );
    if (!mounted) return;
    if (!another) {
      Navigator.pop(context, t);
      return;
    }
    // "Save and add another": date and type stay. The category goes too, or the next entry would
    // easily land in the last one's.
    setState(() {
      savedInfo = '${tr('সেভ হয়েছে', 'Saved')}: ${state.categoryName(categoryId!)} ${formatMoney(amount)}';
      amountCtrl.clear();
      noteCtrl.clear();
      _untouched = ('', '');
      categoryId = null;
      saving = false;
    });
    amountFocus.requestFocus();
  }

  /// A new entry with what the form holds now; the one that was open stays as it was saved.
  void _again() => Navigator.pop(
    context,
    _Again(
      widget.existing!.copyWith(
        type: type,
        amount: evaluateAmount(amountCtrl.text) ?? widget.existing!.amount,
        categoryId: categoryId,
        note: noteCtrl.text.trim(),
      ),
    ),
  );

  Future<void> _delete() async {
    final nav = Navigator.of(context);
    final deleted = await confirmAndDeleteTxn(context, widget.existing!);
    if (deleted && mounted) nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final isCredit = type == TxType.credit;
    final accent = isCredit ? AppColors.brandGreen : AppColors.brandGold;
    final onAccent = isCredit ? Colors.white : AppColors.ink;
    final amountColor = isCredit ? AppColors.credit(context) : scheme.onSurface;
    final preview = hasOperator(amountCtrl.text) ? evaluateAmount(amountCtrl.text) : null;

    // Most used categories first (recent use counts more); the selected one is always shown
    const maxChips = 15;
    var chips = state.categoriesByUsage(type: type).take(maxChips).toList();
    if (categoryId != null && !chips.any((c) => c.id == categoryId)) {
      final sel = state.categoryById[categoryId];
      if (sel != null) chips = [sel, ...chips.take(maxChips - 1)];
    }

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SheetGuard(
        dirty: () => _dirty,
        editing: editing,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      editing ? tr('লেনদেন এডিট', 'Edit transaction') : tr('নতুন লেনদেন', 'New transaction'),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  if (editing)
                    IconButton.filledTonal(
                      tooltip: tr('মুছুন', 'Delete'),
                      onPressed: _delete,
                      icon: const Icon(Icons.delete_outline_rounded),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              PillToggle<TxType>(
                values: const [TxType.debit, TxType.credit],
                selected: type,
                label: (t) => t.label,
                onChanged: (t) => setState(() => type = t),
                selectedColor: (t) => t == TxType.credit ? AppColors.brandGreen : AppColors.brandGold,
                selectedTextColor: (t) => t == TxType.credit ? Colors.white : AppColors.ink,
              ),
              const SizedBox(height: 16),

              // Amount (the calculator keys count as part of the box, so pressing them keeps the keyboard)
              TextFieldTapRegion(
                child: Container(
                  padding: const EdgeInsets.fromLTRB(18, 10, 10, 10),
                  decoration: BoxDecoration(
                    color: dark ? Colors.white.withValues(alpha: 0.05) : Colors.white,
                    borderRadius: BorderRadius.circular(22),
                    border: errorAt == _Err.amount
                        ? Border.all(color: AppColors.negative(context), width: 2)
                        : Border.all(color: accent.withValues(alpha: 0.6), width: 1.5),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        controller: amountCtrl,
                        focusNode: amountFocus,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                        style: TextStyle(
                          fontSize: 34,
                          fontWeight: FontWeight.w800,
                          color: amountColor,
                          letterSpacing: -0.5,
                        ),
                        onChanged: (_) => setState(() {
                          if (errorAt == _Err.amount) errorAt = error = null;
                        }),
                        // iPhone's number keyboard has no "Done": tapping elsewhere closes it.
                        onTapOutside: (_) => amountFocus.unfocus(),
                        decoration: InputDecoration(
                          hintText: nd(0),
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: EdgeInsets.zero,
                          prefixText: '$taka ',
                          prefixStyle: TextStyle(fontSize: 28, color: amountColor, fontWeight: FontWeight.w700),
                        ),
                      ),
                      Row(
                        children: [
                          for (final op in ['+', '−', '×', '÷'])
                            Padding(
                              padding: const EdgeInsets.only(right: 5),
                              child: _OpKey(op: op, onTap: () => _insertOp(op)),
                            ),
                          // "=" puts the result in the box (Save also works out the sum by itself)
                          _OpKey(op: '=', onTap: _equals, color: accent, textColor: onAccent),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              preview != null
                                  ? '= ${formatMoney(preview, withSymbol: true)}'
                                  : amountFocus.hasFocus
                                  ? ''
                                  : tr('ক্যালকুলেটর', 'Calculator'),
                              textAlign: TextAlign.right,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: preview != null
                                  ? TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: amountColor)
                                  : TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                            ),
                          ),
                          // Closes the keyboard (the iPhone number keyboard has no Done key).
                          if (amountFocus.hasFocus)
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: tr('কিবোর্ড বন্ধ', 'Close keyboard'),
                              onPressed: () => amountFocus.unfocus(),
                              icon: const Icon(Icons.keyboard_hide_outlined),
                            )
                          else
                            const SizedBox(width: 6),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              if (error != null && errorAt == _Err.amount) _ErrorLine(error!),
              const SizedBox(height: 16),

              // Category
              Row(
                children: [
                  Text(tr('ক্যাটাগরি', 'Category'), style: Theme.of(context).textTheme.titleSmall),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: () async {
                      final c = await showCategoryPicker(context, type: type);
                      if (c != null) setState(() => categoryId = c.id);
                    },
                    icon: const Icon(Icons.search_rounded, size: 18),
                    label: Text(tr('সব / খুঁজুন', 'All / search')),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in chips)
                    _CatChip(
                      label: state.categoryLabel(c),
                      selected: c.id == categoryId,
                      color: accent,
                      onColor: onAccent,
                      onTap: () => setState(() {
                        categoryId = c.id;
                        if (errorAt == _Err.category) errorAt = error = null;
                      }),
                    ),
                  _CatChip(
                    label: tr('নতুন', 'New'),
                    icon: Icons.add_rounded,
                    selected: false,
                    color: accent,
                    onColor: onAccent,
                    onTap: () async {
                      final c = await showNewCategoryDialog(context);
                      if (c != null) {
                        setState(() {
                          categoryId = c.id;
                          if (errorAt == _Err.category) errorAt = error = null;
                        });
                      }
                    },
                  ),
                ],
              ),
              if (error != null && errorAt == _Err.category) _ErrorLine(error!),
              const SizedBox(height: 18),

              // Note (no suggestion list: it covered the screen and was hard to close)
              TextField(
                controller: noteCtrl,
                textCapitalization: TextCapitalization.sentences,
                onTapOutside: (_) => FocusScope.of(context).unfocus(),
                decoration: InputDecoration(
                  hintText: tr('নোট (ঐচ্ছিক)', 'Note (optional)'),
                  prefixIcon: const Icon(Icons.notes_rounded),
                ),
              ),
              const SizedBox(height: 12),

              // Date and time
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: OutlinedButton.icon(
                      onPressed: _pickDate,
                      icon: const Icon(Icons.event_rounded, size: 18),
                      label: Text(fmtDateLong(dateTime), maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: OutlinedButton.icon(
                      onPressed: _pickTime,
                      icon: const Icon(Icons.schedule_rounded, size: 18),
                      label: Text(fmtTime(dateTime), maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                  ),
                ],
              ),

              if (error != null && errorAt == null) _ErrorLine(error!),
              if (savedInfo != null && error == null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Row(
                    children: [
                      Icon(Icons.check_circle_rounded, size: 18, color: AppColors.credit(context)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          savedInfo!,
                          style: TextStyle(color: AppColors.credit(context), fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 18),

              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(54)),
                      onPressed: saving ? null : () => editing ? Navigator.pop(context) : _save(another: true),
                      child: Text(
                        editing ? tr('বাতিল', 'Cancel') : tr('সেভ + নতুন', 'Save + new'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: BigButton(
                      label: tr('সেভ', 'Save'),
                      icon: Icons.check_rounded,
                      color: isCredit ? null : AppColors.brandGold,
                      textColor: onAccent,
                      onTap: saving ? null : () => _save(another: false),
                    ),
                  ),
                ],
              ),
              if (editing) ...[
                const SizedBox(height: 6),
                TextButton.icon(
                  onPressed: saving ? null : _again,
                  icon: const Icon(Icons.replay_rounded, size: 19),
                  label: Text(tr('আজকের তারিখে আবার যোগ করুন', 'Add again with today\'s date')),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _OpKey extends StatelessWidget {
  const _OpKey({required this.op, required this.onTap, this.color, this.textColor});
  final String op;
  final VoidCallback onTap;
  final Color? color;
  final Color? textColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: color ?? scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: Text(
              op,
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: textColor),
            ),
          ),
        ),
      ),
    );
  }
}

class _CatChip extends StatelessWidget {
  const _CatChip({
    required this.label,
    required this.selected,
    required this.color,
    required this.onColor,
    required this.onTap,
    this.icon,
  });
  final String label;
  final bool selected;
  final Color color;
  final Color onColor;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      decoration: BoxDecoration(
        color: selected ? color : (dark ? Colors.white.withValues(alpha: 0.06) : Colors.white),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: selected ? color : scheme.outlineVariant),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[Icon(icon, size: 18, color: scheme.onSurface), const SizedBox(width: 4)],
                Text(
                  label,
                  style: TextStyle(
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    color: selected ? onColor : scheme.onSurface,
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum _Err { amount, category }

/// An error shown right under the box it is about: amber, with an icon (never red).
class _ErrorLine extends StatelessWidget {
  const _ErrorLine(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.negative(context);
    return Padding(
      padding: const EdgeInsets.only(top: 8, left: 4),
      child: Row(
        children: [
          Icon(Icons.info_outline_rounded, size: 18, color: c),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: c, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}
