import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/models.dart';
import '../l10n/lang.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../utils/bn_date.dart';
import '../utils/money.dart';
import '../widgets/glass.dart';
import 'loan_drafts.dart';
import 'loan_sheet.dart';

/// "Move to Loans": the entries of a category (and its sub-categories) as the loans they would
/// become. The person unticks what should stay, corrects a name or a side, and moves the rest.
class MoveToLoansScreen extends StatefulWidget {
  const MoveToLoansScreen({super.key, required this.category});
  final TxCategory category;

  @override
  State<MoveToLoansScreen> createState() => _MoveToLoansScreenState();
}

class _MoveToLoansScreenState extends State<MoveToLoansScreen> {
  LoanDrafts? _drafts;
  String _seen = '';
  bool moving = false;

  LoanDrafts get drafts => _drafts!;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!moving) _read();
  }

  /// (Again) when the entries changed while the page was open, through sync for example.
  void _read() {
    final entries = AppScope.of(context).entriesOf(widget.category.id!);
    final now = [
      for (final t in entries)
        '${t.uid} ${t.type.index} ${t.amount} ${t.dateTime.millisecondsSinceEpoch} ${t.categoryId} ${t.note}',
    ].join('\n');
    if (_drafts != null && now == _seen) return;
    _seen = now;
    _drafts = LoanDrafts(
      entries,
      categoryName: (t) => AppScope.read(context).categoryById[t.categoryId]?.name ?? widget.category.name,
    );
  }

  Future<void> _move() async {
    final state = AppScope.read(context);
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final chosen = drafts.chosen.toList();
    final txns = [for (final d in chosen) ...d.entries];
    final sum = _Sums(state, chosen);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('দেনা-পাওনায় নেবেন?', 'Move to Loans?')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(
                  'লেনদেনের তালিকা থেকে ${nd(txns.length)}টি সরে ${loanCount(chosen.length)} হবে।',
                  '${txnCount(txns.length)} will leave the Transactions list and become ${loanCount(chosen.length)}.',
                ),
              ),
              const SizedBox(height: 10),
              Text(
                sum.text,
                style: TextStyle(fontWeight: FontWeight.w700, color: sum.same ? null : AppColors.negative(ctx)),
              ),
              const SizedBox(height: 10),
              Text(_totalsWarning),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('না', 'No'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('হ্যাঁ, নিন', 'Yes, move'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    // Until the last question is answered the list stays as it is, so "Undo" keeps the choices.
    setState(() => moving = true);
    try {
      final stay = await _moveAndOfferUndo(state, messenger, txns, chosen);
      if (!stay && mounted) nav.pop();
    } finally {
      if (mounted) {
        setState(() {
          moving = false;
          _read();
        });
      }
    }
  }

  /// True: the entries are still here (nothing was moved, or it was undone).
  Future<bool> _moveAndOfferUndo(
    AppState state,
    ScaffoldMessengerState messenger,
    List<Txn> txns,
    List<LoanDraft> chosen,
  ) async {
    final move = await state.moveToLoans(txns, [for (final d in chosen) d.toLoan()]);
    if (move == null) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'এর মধ্যে কিছু লেনদেন বদলেছে, তাই কিছুই সরানো হয়নি। তালিকাটা আবার দেখে নিন।',
              'Some entries changed meanwhile, so nothing was moved. Please check the list again.',
            ),
          ),
        ),
      );
      return true;
    }
    if (!mounted) return false;
    // Show the side that has the most of them.
    final given = chosen.where((d) => d.side == LoanSide.given).length;
    state.loanSide.value = given * 2 > chosen.length ? LoanSide.given : LoanSide.taken;
    final undo = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.check_circle_rounded, color: AppColors.brandGreen, size: 44),
        title: Text(tr('দেনা-পাওনায় নেওয়া হয়েছে', 'Moved to Loans')),
        content: Text(
          tr(
            '${loanCount(chosen.length)} এখন দেনা-পাওনা ট্যাবে আছে।',
            '${loanCount(chosen.length)} ${chosen.length == 1 ? 'is' : 'are'} in the Loans tab now.',
          ),
          textAlign: TextAlign.center,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('ফেরত নিন', 'Undo'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('ঠিক আছে', 'OK'))),
        ],
      ),
    );
    if (undo == true) {
      await state.undoMoveToLoans(move);
      messenger.showSnackBar(SnackBar(content: Text(tr('আগের মতো ফেরত এসেছে', 'Everything is back as it was'))));
    }
    return undo == true;
  }

  static String get _totalsWarning => tr(
    'ধার আয় বা খরচ না, তাই পুরনো মাসগুলোর মোট আয় ও মোট খরচ থেকে এই টাকা বাদ যাবে।',
    'A loan is neither income nor expense, so this money leaves the income and expense totals of past months.',
  );

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final chosen = drafts.chosen.toList();
    final sum = _Sums(state, chosen);
    final all = chosen.length == drafts.list.length;
    if (drafts.list.isEmpty) {
      return GlassPage(
        title: tr('দেনা-পাওনায় নিন', 'Move to Loans'),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Text(
              tr(
                '"${widget.category.name}" ক্যাটাগরিতে কোনো লেনদেন নেই',
                'There are no entries in "${widget.category.name}"',
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }
    final top = <Widget>[
      SoftCard(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(
                  '"${widget.category.name}"-এর কোনগুলো ধার, দেখে টিক রাখুন। নাম বা দিক বদলাতে লেখার উপর চাপুন।',
                  'Keep the tick on the entries of "${widget.category.name}" that are loans. Tap one to change its name or side.',
                ),
                style: const TextStyle(fontSize: 14),
              ),
              const SizedBox(height: 8),
              Text(
                sum.text,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: sum.same ? AppColors.credit(context) : AppColors.negative(context),
                ),
              ),
              const SizedBox(height: 6),
              Text(_totalsWarning, style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
            ],
          ),
        ),
      ),
      InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => setState(() {
          for (final d in drafts.list) {
            d.on = !all;
          }
        }),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
          child: Row(
            children: [
              ExcludeFocus(
                child: IgnorePointer(
                  child: Checkbox(
                    tristate: true,
                    value: all ? true : (chosen.isEmpty ? false : null),
                    onChanged: (_) {},
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  tr(
                    '${nd(drafts.list.length)}টির মধ্যে ${nd(chosen.length)}টি বাছা হয়েছে',
                    '${chosen.length} of ${drafts.list.length} chosen',
                  ),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
    ];
    return GlassPage(
      title: tr('দেনা-পাওনায় নিন', 'Move to Loans'),
      body: Column(
        children: [
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              itemCount: top.length + drafts.list.length,
              itemBuilder: (context, i) {
                if (i < top.length) return top[i];
                final d = drafts.list[i - top.length];
                return Padding(
                  key: ValueKey(d.entry.id),
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _DraftTile(
                    draft: d,
                    drafts: drafts,
                    onEdit: () => _edit(d),
                    onChanged: (change) => setState(change),
                  ),
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: BigButton(
                label: tr('${nd(chosen.length)}টি দেনা-পাওনায় নিন', 'Move ${chosen.length} to Loans'),
                icon: Icons.swap_horiz_rounded,
                onTap: chosen.isEmpty || moving ? null : _move,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _edit(LoanDraft d) async {
    final r = await showModalBottomSheet<(String, LoanSide)>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _EditDraft(draft: d),
    );
    if (r == null || !mounted) return;
    setState(() {
      if (r.$1 != d.name) d.nameIsGuess = false;
      d
        ..name = r.$1
        ..side = r.$2
        ..on = true;
    });
  }
}

/// The balance of everything before and after the move.
class _Sums {
  _Sums(AppState state, List<LoanDraft> chosen) {
    before =
        state.allTransactions.fold(0, (s, t) => s + t.signedAmount) +
        state.loans.fold(0, (s, l) => s + l.balanceIn((_) => true));
    after = chosen.fold(before, (s, d) => s - d.entryBalance + d.toLoan().balanceIn((_) => true));
  }
  late final int before;
  late final int after;

  bool get same => before == after;

  String get text {
    final b = formatMoney(before, withSymbol: true);
    return same
        ? tr('ব্যালেন্স একই থাকবে: $b', 'The balance stays the same: $b')
        : tr(
            'দিক বদলানোয় ব্যালেন্স বদলাবে: $b থেকে ${formatMoney(after, withSymbol: true)}',
            'Changing a side changes the balance: $b to ${formatMoney(after, withSymbol: true)}',
          );
  }
}

String _day(DateTime d) => d.year == DateTime.now().year ? fmtDateShort(d) : '${fmtDateShort(d)} ${nd(d.year)}';

class _DraftTile extends StatelessWidget {
  const _DraftTile({required this.draft, required this.drafts, required this.onEdit, required this.onChanged});
  final LoanDraft draft;
  final LoanDrafts drafts;
  final VoidCallback onEdit;
  final void Function(VoidCallback) onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurfaceVariant;
    final d = draft;
    final small = TextStyle(fontSize: 13, color: muted);
    // In a sub-category, its name may say who it is about.
    final sub = AppScope.read(context).categoryById[d.entry.categoryId];
    final repayment = d.back == null ? drafts.possibleRepayment(d) : null;
    final days = d.back == null
        ? _day(d.entry.dateTime)
        : '${_day(d.entry.dateTime)} · ${tr('শোধ', 'paid')} ${_day(d.back!.dateTime)}';
    return SoftCard(
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onEdit,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 14, 8),
          child: LayoutBuilder(
            builder: (context, box) => Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Checkbox(
                  key: ValueKey('move-tick-${d.entry.id}'),
                  semanticLabel: d.name,
                  value: d.on,
                  onChanged: (v) => onChanged(() => d.on = v ?? false),
                ),
                Expanded(
                  child: Opacity(
                    opacity: d.on ? 1 : 0.5,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  d.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15.5),
                                ),
                              ),
                              const SizedBox(width: 10),
                              ConstrainedBox(
                                constraints: BoxConstraints(maxWidth: box.maxWidth * 0.4),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    formatMoney(d.entry.amount, withSymbol: true),
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                      fontFeatures: [FontFeature.tabularFigures()],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: d.side.label,
                                  style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.credit(context)),
                                ),
                                TextSpan(text: ' · $days'),
                                if (sub != null && sub.isSub && sub.name != d.name) TextSpan(text: ' · ${sub.name}'),
                              ],
                            ),
                            style: small,
                          ),
                          if (d.note.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(d.note, maxLines: 2, overflow: TextOverflow.ellipsis, style: small),
                          ],
                          if (d.back != null)
                            _Hint(
                              text: tr(
                                'নেওয়া আর শোধ, দুটো লেনদেন মিলে একটা ধার',
                                'Two entries joined: the loan and its repayment',
                              ),
                              action: tr('আলাদা করুন', 'Split'),
                              onTap: () => onChanged(() => drafts.split(d)),
                            )
                          else if (repayment != null)
                            _Hint(
                              text: tr(
                                'এটা কি এর শোধ? ${repayment.name}, ${_day(repayment.entry.dateTime)}, একই টাকা',
                                'Is this its repayment? ${repayment.name}, ${_day(repayment.entry.dateTime)}, same amount',
                              ),
                              action: tr('একসাথে করুন', 'Join'),
                              onTap: () => onChanged(() => drafts.join(d, repayment)),
                            )
                          else if (drafts.hasOtherWay(d))
                            _Hint(
                              text: tr(
                                'এই নামে উল্টো দিকেও টাকা আছে, কিন্তু অঙ্ক আলাদা। আংশিক শোধ হলে সেটা অন্য দিকে আলাদা ধার হয়ে থাকবে।',
                                'This name also has money going the other way, but the amount differs. A part repayment becomes a loan of its own on the other side.',
                              ),
                            ),
                        ],
                      ),
                    ),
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

class _Hint extends StatelessWidget {
  const _Hint({required this.text, this.action, this.onTap});
  final String text;
  final String? action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    final button = action == null
        ? null
        : TextButton(
            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
            onPressed: onTap,
            child: Text(action!),
          );
    // With a large phone font the button goes under the words.
    final under = MediaQuery.textScalerOf(context).scale(10) > 12;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Row(
            children: [
              Icon(action == null ? Icons.info_outline_rounded : Icons.link_rounded, size: 16, color: color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(text, style: TextStyle(fontSize: 12.5, color: color)),
              ),
              if (!under) ?button,
            ],
          ),
          if (under) ?button,
        ],
      ),
    );
  }
}

/// Name and side of one entry, before it is moved.
class _EditDraft extends StatefulWidget {
  const _EditDraft({required this.draft});
  final LoanDraft draft;

  @override
  State<_EditDraft> createState() => _EditDraftState();
}

class _EditDraftState extends State<_EditDraft> {
  late final name = TextEditingController(text: widget.draft.name);
  late LoanSide side = widget.draft.side;
  String? error;

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  void _done() {
    final n = name.text.trim();
    if (n.isEmpty) {
      setState(() => error = tr('নাম লিখুন', 'Enter a name'));
      return;
    }
    Navigator.pop(context, (n, side));
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.draft;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final notes = <String>{for (final t in d.entries) t.note.trim()}..remove('');
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${formatMoney(d.entry.amount, withSymbol: true)} · ${fmtDateLong(d.entry.dateTime)}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (notes.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('${tr('নোট', 'Note')}: ${notes.join(' · ')}', style: TextStyle(fontSize: 13.5, color: muted)),
            ],
            const SizedBox(height: 14),
            // The side of a loan with its repayment is clear from the two entries.
            if (d.back == null) ...[
              LoanSideToggle(selected: side, onChanged: (s) => setState(() => side = s)),
              if (side != LoanDraft.sideOf(d.entry)) ...[
                const SizedBox(height: 8),
                Text(
                  d.entry.type == TxType.credit
                      ? tr(
                          'এটা টাকা আসার লেনদেন ছিল, দিক বদলালে ব্যালেন্স বদলে যাবে।',
                          'This was money in, so changing the side changes your balance.',
                        )
                      : tr(
                          'এটা টাকা যাওয়ার লেনদেন ছিল, দিক বদলালে ব্যালেন্স বদলে যাবে।',
                          'This was money out, so changing the side changes your balance.',
                        ),
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.negative(context)),
                ),
              ],
              const SizedBox(height: 16),
            ],
            TextField(
              controller: name,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.done,
              inputFormatters: [LengthLimitingTextInputFormatter(100)],
              onSubmitted: (_) => _done(),
              decoration: InputDecoration(
                labelText: tr('নাম', 'Name'),
                prefixIcon: const Icon(Icons.person_outline_rounded),
                errorText: error,
              ),
            ),
            const SizedBox(height: 18),
            BigButton(label: tr('ঠিক আছে', 'OK'), icon: Icons.check_rounded, onTap: _done),
          ],
        ),
      ),
    );
  }
}
