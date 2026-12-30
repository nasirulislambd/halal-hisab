import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../categories/category_dialogs.dart';
import '../data/models.dart';
import '../l10n/lang.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../utils/bn_date.dart';
import '../utils/money.dart';
import '../widgets/glass.dart';
import '../widgets/sheet_guard.dart';
import '../widgets/undo_snack.dart';
import 'loan_day.dart';
import 'move_to_loans_screen.dart';

/// The day [l] can be paid back at the latest: today (or its own day, when that is later).
DateTime _lastPaidDay(DateTime taken) {
  final today = loanDay(DateTime.now());
  return taken.isAfter(today) ? loanDay(taken) : today;
}

Future<DateTime?> _pickPaidDay(BuildContext context, DateTime current, DateTime taken) => showDatePicker(
  context: context,
  initialDate: current,
  firstDate: dayStart(taken),
  // An entry moved into Loans can have been paid back on a later day already.
  lastDate: current.isAfter(_lastPaidDay(taken)) ? current : _lastPaidDay(taken),
);

/// The round tick of a loan: asks first, and for a loan that is being paid back also the day
/// (today is filled in).
Future<void> toggleLoanPaid(BuildContext context, Loan loan) async {
  final state = AppScope.read(context);
  if (loan.paid) {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('আবার বাকি দেখাবেন?', 'Mark as unpaid?')),
        content: Text('${loan.name} · ${formatMoney(loan.amount, withSymbol: true)}', textAlign: TextAlign.center),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('না', 'No'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('হ্যাঁ', 'Yes'))),
        ],
      ),
    );
    if (ok == true) await state.setLoanPaid(loan, null);
    return;
  }
  var day = _lastPaidDay(loan.date);
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: Text(tr('শোধ হয়েছে?', 'Mark as paid?')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('${loan.name} · ${formatMoney(loan.amount, withSymbol: true)}', textAlign: TextAlign.center),
            const SizedBox(height: 16),
            Text(tr('শোধের তারিখ', 'Paid on'), style: Theme.of(ctx).textTheme.labelLarge),
            const SizedBox(height: 6),
            OutlinedButton.icon(
              onPressed: () async {
                final d = await _pickPaidDay(ctx, day, loan.date);
                if (d != null) setState(() => day = loanDay(d));
              },
              icon: const Icon(Icons.event_rounded, size: 18),
              label: Text(fmtDateLong(day), maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('না', 'No'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('হ্যাঁ', 'Yes'))),
        ],
      ),
    ),
  );
  if (ok == true) await state.setLoanPaid(loan, day);
}

/// For a loan typed in by mistake: asks first, then offers "Undo". (A loan that was paid back
/// is not deleted, only ticked.)
Future<bool> confirmAndDeleteLoan(BuildContext context, Loan loan) async {
  final state = AppScope.read(context);
  final messenger = ScaffoldMessenger.of(context);
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.delete_outline_rounded, size: 32),
      title: Text(tr('ধারটি মুছবেন?', 'Delete this loan?')),
      content: Text(
        '${loan.name} · ${formatMoney(loan.amount, withSymbol: true)}\n${fmtDateLong(loan.date)}\n\n'
        '${tr('শোধ হয়ে থাকলে মুছবেন না, গোল ঘরে টিক দিন।', 'If it was paid back, tick it instead of deleting it.')}',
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
  final removed = await state.deleteLoan(loan.id!);
  if (removed == null) return false;
  showUndoSnack(messenger, tr('ট্রাশে গেছে', 'Moved to Trash'), () => state.restoreLoan(removed));
  return true;
}

/// Asks which category's entries should become loans.
Future<TxCategory?> pickCategoryForLoans(BuildContext context) => showCategoryPicker(
  context,
  title: tr('কোন ক্যাটাগরির লেনদেন দেনা-পাওনায় যাবে?', 'Move entries of which category to Loans?'),
  allowCreate: false,
);

/// Sheet to add a loan or edit one.
Future<void> showLoanSheet(BuildContext context, {LoanSide side = LoanSide.taken, Loan? existing}) async {
  final messenger = ScaffoldMessenger.of(context);
  final saved = await showGuardedSheet<Loan>(
    context,
    child: LoanSheet(initialSide: existing?.side ?? side, existing: existing),
  );
  if (saved == null) return;
  showInfoSnack(
    messenger,
    '${tr('সেভ হয়েছে', 'Saved')}: ${saved.name} ${formatMoney(saved.amount, withSymbol: true)}',
  );
}

class LoanSheet extends StatefulWidget {
  const LoanSheet({super.key, required this.initialSide, this.existing});
  final LoanSide initialSide;
  final Loan? existing;

  @override
  State<LoanSheet> createState() => _LoanSheetState();
}

class _LoanSheetState extends State<LoanSheet> {
  late LoanSide side = widget.initialSide;
  late final nameCtrl = TextEditingController(text: widget.existing?.name ?? '');
  late final amountCtrl = TextEditingController(
    text: widget.existing == null ? '' : plainMoney(widget.existing!.amount).replaceAll('.00', ''),
  );
  late final noteCtrl = TextEditingController(text: widget.existing?.note ?? '');
  late DateTime date = widget.existing?.date ?? loanDay(DateTime.now());
  late DateTime? paidAt = widget.existing?.paidAt;
  final nameFocus = FocusNode();
  final amountFocus = FocusNode();
  String? nameError;
  String? amountError;
  bool saving = false;

  bool get editing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    if (!editing) WidgetsBinding.instance.addPostFrameCallback((_) => nameFocus.requestFocus());
  }

  @override
  void dispose() {
    nameCtrl.dispose();
    amountCtrl.dispose();
    noteCtrl.dispose();
    nameFocus.dispose();
    amountFocus.dispose();
    super.dispose();
  }

  /// Something typed or changed would be lost when the sheet closes now.
  bool get _dirty {
    if (saving) return false;
    final l = widget.existing;
    if (l == null) return [nameCtrl, amountCtrl, noteCtrl].any((c) => c.text.trim().isNotEmpty);
    return side != l.side ||
        nameCtrl.text.trim() != l.name.trim() ||
        evaluateAmount(amountCtrl.text) != l.amount ||
        noteCtrl.text.trim() != l.note.trim() ||
        date != l.date ||
        paidAt != l.paidAt;
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: date,
      firstDate: date.isBefore(DateTime(2000)) ? dayStart(date) : DateTime(2000),
      // Paid already: it cannot have been taken after that day.
      lastDate: paidAt ?? DateTime(DateTime.now().year + 5),
    );
    if (d != null) setState(() => date = loanDay(d));
  }

  Future<void> _pickPaid() async {
    final d = await _pickPaidDay(context, paidAt!, date);
    if (d != null) setState(() => paidAt = loanDay(d));
  }

  Future<void> _save() async {
    final name = nameCtrl.text.trim();
    final amount = evaluateAmount(amountCtrl.text);
    setState(() {
      nameError = name.isEmpty ? tr('নাম লিখুন', 'Enter a name') : null;
      amountError = amount == null || amount <= 0 ? tr('সঠিক টাকার পরিমাণ লিখুন', 'Enter a valid amount') : null;
    });
    if (nameError != null || amountError != null) {
      (nameError != null ? nameFocus : amountFocus).requestFocus();
      return;
    }
    setState(() => saving = true);
    final state = AppScope.read(context);
    final note = noteCtrl.text.trim();
    final Loan saved;
    if (editing) {
      saved = widget.existing!.copyWith(side: side, name: name, amount: amount, date: date, note: note, paidAt: paidAt);
      await state.updateLoan(saved);
    } else {
      saved = await state.addLoan(
        Loan(side: side, name: name, amount: amount!, date: date, note: note, createdAt: DateTime.now()),
      );
      state.loanSide.value = side; // the list shows the side it was added to
    }
    if (mounted) Navigator.pop(context, saved);
  }

  /// Existing entries (a "Lend" category, for example) instead of a new loan.
  Future<void> _fromCategory() async {
    final nav = Navigator.of(context);
    final c = await pickCategoryForLoans(context);
    if (c != null && mounted) nav.pushReplacement(MaterialPageRoute(builder: (_) => MoveToLoansScreen(category: c)));
  }

  Future<void> _delete() async {
    final nav = Navigator.of(context);
    final deleted = await confirmAndDeleteLoan(context, widget.existing!);
    if (deleted && mounted) nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final preview = hasOperator(amountCtrl.text) ? evaluateAmount(amountCtrl.text) : null;
    final errorStyle = TextStyle(color: AppColors.negative(context), fontWeight: FontWeight.w700);
    final names = AppScope.of(context).loanNames(nameCtrl.text).take(6);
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
                      editing ? tr('ধার এডিট', 'Edit loan') : tr('নতুন ধার', 'New loan'),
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
              LoanSideToggle(selected: side, onChanged: (s) => setState(() => side = s)),
              const SizedBox(height: 16),
              TextField(
                controller: nameCtrl,
                focusNode: nameFocus,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                inputFormatters: [LengthLimitingTextInputFormatter(100)],
                onChanged: (_) => setState(() => nameError = null),
                decoration: InputDecoration(
                  labelText: tr('নাম', 'Name'),
                  hintText: side == LoanSide.taken
                      ? tr('কার কাছ থেকে নিয়েছেন', 'Who you took it from')
                      : tr('কাকে দিয়েছেন', 'Who you gave it to'),
                  prefixIcon: const Icon(Icons.person_outline_rounded),
                  errorText: nameError,
                  errorStyle: errorStyle,
                ),
              ),
              // Names of before, so one person is not written in two ways. Only in a new loan.
              if (!editing && names.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final n in names)
                        ActionChip(
                          labelStyle: Theme.of(context).textTheme.labelLarge,
                          label: Text(n, maxLines: 1, overflow: TextOverflow.ellipsis),
                          tooltip: n,
                          onPressed: () {
                            setState(() {
                              nameCtrl.text = n;
                              nameError = null;
                            });
                            amountFocus.requestFocus();
                          },
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 12),
              TextField(
                controller: amountCtrl,
                focusNode: amountFocus,
                keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
                onChanged: (_) => setState(() => amountError = null),
                onTapOutside: (_) => amountFocus.unfocus(),
                decoration: InputDecoration(
                  labelText: tr('টাকা', 'Amount'),
                  prefixIcon: const Icon(Icons.payments_outlined),
                  suffixText: preview != null ? '= ${formatMoney(preview, withSymbol: true)}' : taka,
                  errorText: amountError,
                  errorStyle: errorStyle,
                ),
              ),
              const SizedBox(height: 12),
              _DateRow(
                label: side == LoanSide.taken ? tr('নেওয়ার তারিখ', 'Date taken') : tr('দেওয়ার তারিখ', 'Date given'),
                date: date,
                onTap: _pickDate,
              ),
              if (paidAt != null) ...[
                const SizedBox(height: 12),
                _DateRow(label: tr('শোধের তারিখ', 'Date paid'), date: paidAt!, onTap: _pickPaid),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: noteCtrl,
                textCapitalization: TextCapitalization.sentences,
                inputFormatters: [LengthLimitingTextInputFormatter(1000)],
                onTapOutside: (_) => FocusScope.of(context).unfocus(),
                decoration: InputDecoration(
                  labelText: tr('নোট (ঐচ্ছিক)', 'Note (optional)'),
                  prefixIcon: const Icon(Icons.notes_rounded),
                ),
              ),
              const SizedBox(height: 18),
              BigButton(label: tr('সেভ', 'Save'), icon: Icons.check_rounded, onTap: saving ? null : _save),
              if (!editing && AppScope.of(context).allTransactions.isNotEmpty) ...[
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: _fromCategory,
                  icon: const Icon(Icons.drive_file_move_outline, size: 19),
                  label: Text(tr('পুরনো ক্যাটাগরি থেকে আনুন', 'Bring entries from a category')),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Taken / Given, on the Loans tab and in the form.
class LoanSideToggle extends StatelessWidget {
  const LoanSideToggle({super.key, required this.selected, required this.onChanged});
  final LoanSide selected;
  final ValueChanged<LoanSide> onChanged;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return PillToggle<LoanSide>(
      values: LoanSide.values,
      selected: selected,
      label: (s) => s.label,
      onChanged: onChanged,
      selectedColor: (_) => dark ? AppColors.limeGreen : AppColors.deepGreen,
      selectedTextColor: (_) => dark ? AppColors.ink : Colors.white,
    );
  }
}

class _DateRow extends StatelessWidget {
  const _DateRow({required this.label, required this.date, required this.onTap});
  final String label;
  final DateTime date;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(18),
    onTap: onTap,
    child: InputDecorator(
      decoration: InputDecoration(labelText: label, prefixIcon: const Icon(Icons.event_rounded)),
      child: Text(fmtDateLong(date), maxLines: 1, overflow: TextOverflow.ellipsis),
    ),
  );
}
