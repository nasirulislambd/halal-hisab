import 'package:flutter/material.dart';

import '../l10n/lang.dart';
import '../state/app_state.dart';
import '../sync/drive_sync.dart';
import '../theme/app_colors.dart';
import '../utils/bn_date.dart';
import '../utils/money.dart';
import 'backup_service.dart';

/// Shared last step of every import (backup file, CSV, Excel, PDF):
/// shows a summary, asks "merge" or "replace all", imports, and offers undo.
/// Returns true when something was imported.
Future<bool> confirmAndImport(BuildContext context, String name, ImportBundle bundle, {int ignoredLines = 0}) async {
  final state = AppScope.read(context);
  final svc = BackupService(state);
  if (bundle.isEmpty) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(tr('ফাইলে কোনো লেনদেন পাওয়া যায়নি', 'No transactions found in the file'))));
    return false;
  }
  final mode = await _preview(
    context,
    name,
    bundle,
    svc.countDuplicates(bundle) + svc.countDuplicateLoans(bundle),
    svc.countNewCategories(bundle),
  );
  if (mode == null || !context.mounted) return false;

  ImportResult r;
  try {
    r = await svc.apply(bundle, mode);
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('${tr('সমস্যা হয়েছে', 'Something went wrong')}: $e')));
    }
    return false;
  }
  if (!context.mounted) return true;
  final messenger = ScaffoldMessenger.of(context);
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.check_circle_rounded, color: AppColors.brandGreen, size: 44),
      title: Text(tr('ইমপোর্ট শেষ', 'Import finished')),
      content: Text(
        tr('${nd(r.added)}টি লেনদেন যোগ হয়েছে।', '${r.added} transactions added.') +
            (r.addedLoans > 0
                ? tr('\n${nd(r.addedLoans)}টি ধার যোগ হয়েছে।', '\n${loanCount(r.addedLoans)} added.')
                : '') +
            (r.skipped + r.skippedLoans > 0
                ? tr(
                    '\n${nd(r.skipped + r.skippedLoans)}টি আগে থেকেই ছিল, বাদ দেওয়া হয়েছে।',
                    '\n${r.skipped + r.skippedLoans} already existed and were skipped.',
                  )
                : '') +
            (r.newCategories > 0
                ? tr(
                    '\n${nd(r.newCategories)}টি নতুন ক্যাটাগরি তৈরি হয়েছে।',
                    '\n${r.newCategories} new categories created.',
                  )
                : ''),
      ),
      actions: [
        if (r.added + r.addedLoans > 0)
          TextButton(
            onPressed: () async {
              Navigator.pop(ctx);
              final u = await svc.undoImport(r.source);
              messenger.showSnackBar(
                SnackBar(
                  content: Text(
                    mode == ImportMode.replace
                        ? tr('আগের সব হিসাব ফিরে এসেছে', 'Everything from before is back')
                        : tr('${nd(u.removed)}টি এন্ট্রি ফেরত নেওয়া হয়েছে', '${u.removed} entries removed'),
                  ),
                ),
              );
            },
            child: Text(tr('এই ইমপোর্ট ফেরত নিন', 'Undo this import')),
          ),
        FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('ঠিক আছে', 'OK'))),
      ],
    ),
  );
  return true;
}

Future<ImportMode?> _preview(BuildContext context, String name, ImportBundle b, int dups, int newCats) {
  final state = AppScope.read(context);
  final range = b.firstDate == null ? '' : '${fmtDate(b.firstDate!)} – ${fmtDate(b.lastDate!)}';
  return showDialog<ImportMode>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(tr('ইমপোর্টের আগে দেখে নিন', 'Check before importing')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 10),
            _kv(tr('লেনদেন', 'Transactions'), nd(b.rows.length)),
            if (b.loans?.isNotEmpty ?? false) _kv(tr('ধার', 'Loans'), nd(b.loans!.length)),
            _kv(tr('তারিখ', 'Dates'), range),
            _kv(tr('মোট আয়', 'Total income'), formatMoney(b.totalCredit, withSymbol: true)),
            _kv(tr('মোট খরচ', 'Total expense'), formatMoney(b.totalDebit, withSymbol: true)),
            _kv(
              tr('ব্যালেন্স', 'Balance'),
              formatMoney(b.totalCredit - b.totalDebit + b.loanBalance, withSymbol: true, showPlus: true),
            ),
            _kv(tr('নতুন ক্যাটাগরি', 'New categories'), nd(newCats)),
            if (dups > 0)
              _kv(
                tr('আগে থেকেই আছে', 'Already present'),
                tr('${nd(dups)}টি (মেশালে বাদ যাবে)', '$dups (skipped when merging)'),
              ),
            if (b.errors.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                tr('${nd(b.errors.length)}টি লাইন পড়া যায়নি:', '${b.errors.length} lines could not be read:'),
                style: TextStyle(color: AppColors.negative(ctx), fontWeight: FontWeight.w700),
              ),
              for (final e in b.errors.take(5)) Text(e, style: const TextStyle(fontSize: 12)),
            ],
            const SizedBox(height: 12),
            if (b.isBackup)
              Text(
                tr(
                  '"মিশিয়ে নিন" = এখনকার ডাটা থাকবে, নতুনগুলো যোগ হবে।\n'
                      '"সব বদলে দিন" = এখনকার সব মুছে শুধু ফাইলের ডাটা থাকবে (ফোন বদলের পর রিস্টোরের জন্য)।',
                  '"Merge" = keep current data and add the new rows.\n'
                      '"Replace all" = delete current data and keep only the file (for restoring on a new phone).',
                ),
                style: const TextStyle(fontSize: 13),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('বাতিল', 'Cancel'))),
        if (b.isBackup)
          TextButton(
            onPressed: () async {
              final sure = await showDialog<bool>(
                context: ctx,
                builder: (c2) => AlertDialog(
                  title: Text(tr('সব বদলে দেবেন?', 'Replace everything?')),
                  content: Text(
                    tr(
                          'এই ডিভাইসের এখনকার সব লেনদেন ও ক্যাটাগরি মুছে যাবে। ভুল হলে ৩০ দিনের মধ্যে সেটিংসের ট্রাশ থেকে সব ফেরত আনা যাবে।',
                          'All current transactions and categories on this device will be deleted. If it was a mistake, you can bring everything back from Settings > Trash for 30 days.',
                        ) +
                        (DriveSync.of(state).enabled
                            ? tr(
                                '\n\nসিঙ্ক চালু আছে, তাই আপনার অন্য ডিভাইসেও একই বদল হবে।',
                                '\n\nSync is on, so your other devices will change in the same way.',
                              )
                            : '') +
                        // Only a backup that carries loans replaces them.
                        (state.loans.isEmpty
                            ? ''
                            : b.loans?.isEmpty ?? false
                            ? tr(
                                '\n\nফাইলে কোনো ধার নেই, তাই দেনা-পাওনার ${nd(state.loans.length)}টি ধারও মুছে যাবে।',
                                '\n\nYour ${loanCount(state.loans.length)} will be deleted too: the file has none.',
                              )
                            : b.loans != null
                            ? tr(
                                '\n\nদেনা-পাওনার ${nd(state.loans.length)}টি ধারও ফাইলের ধার দিয়ে বদলে যাবে।',
                                '\n\nYour ${loanCount(state.loans.length)} will be replaced by the loans in the file too.',
                              )
                            : tr(
                                '\n\nএই ফাইলে ধারের হিসাব রাখা হয় না, তাই আপনার ধারগুলো যেমন আছে তেমনই থাকবে।',
                                '\n\nThis file does not carry loans, so your loans stay as they are.',
                              )),
                  ),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(c2, false), child: Text(tr('না', 'No'))),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.ink,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(96, 44),
                      ),
                      onPressed: () => Navigator.pop(c2, true),
                      child: Text(tr('হ্যাঁ, বদলে দিন', 'Yes, replace')),
                    ),
                  ],
                ),
              );
              if (sure == true && ctx.mounted) Navigator.pop(ctx, ImportMode.replace);
            },
            child: Text(tr('সব বদলে দিন', 'Replace all')),
          ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, ImportMode.merge),
          child: Text(b.isBackup ? tr('মিশিয়ে নিন', 'Merge') : tr('যোগ করুন', 'Add')),
        ),
      ],
    ),
  );
}

Widget _kv(String k, String v) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 2),
  child: Row(
    children: [
      SizedBox(width: 120, child: Text(k)),
      Expanded(
        child: Text(v, style: const TextStyle(fontWeight: FontWeight.w600)),
      ),
    ],
  ),
);
