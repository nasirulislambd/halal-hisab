import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/models.dart';
import '../l10n/lang.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/glass.dart';

/// The "master prompt": the user pastes it into any AI chat (ChatGPT, Gemini,
/// Claude…) together with a file from another app or bank, and gets back a CSV
/// in the exact layout our importer reads best. The app itself never talks to
/// an AI (no internet use apart from Google Drive backup).
///
/// The prompt stays in English (AI chats follow English rules most reliably);
/// in Bangla mode it asks the AI to answer in Bangla.
String aiImportPrompt({required bool bangla, List<String> categories = const []}) {
  final known = categories.where((c) => c.trim().isNotEmpty).toList();
  return '''
Convert the attached money / finance file into a CSV for my expense app "Halal Hisab".
The file can be a PDF, Excel, CSV, screenshot, photo or text export from any app or bank.

OUTPUT: a CSV with exactly this header line and these 6 columns:
date,time,type,category,note,amount

Columns:
- date: DD/MM/YYYY, for example 04/07/2026. If the file writes month first (MM/DD) or uses month names, convert it to DD/MM/YYYY.
- time: HH:MM in 24-hour time if the file has a time for the row, otherwise leave it empty.
- type: "debit" for money going out (expense, payment, withdrawal, minus sign, Dr) or "credit" for money coming in (income, deposit, received, plus sign, Cr).
- category: the category / type / head of the row exactly as written in the file. If the file has no category, use one short category name based on the note (like Bajar, Rent, Salary) and reuse the same name for similar rows.
  Sub-categories: the app has main categories with one level of sub-categories. If the file has a category AND a sub-category (or a group and a head), write both as "Main > Sub", for example "Transport > Rickshaw". Never use more than one ">" in a name. Do not put ">" in a plain category name.
- note: the note / description / details, as one line. If it continues on the next line in the file, join it with a space. Leave empty if there is none. If the file has a separate title or name column, write "Title - note".
- amount: a positive number with a dot for decimals and no thousands commas, no currency sign, no minus sign. For example 1500.00. The type column already says if it is in or out.
${known.isEmpty ? '' : '''

My app already has these categories. When a row clearly belongs to one of them, write that exact name (sub-categories are written "Main > Sub"). Otherwise keep the file's own category name:
${known.map((c) => c.replaceAll(categoryPathSeparator, ' > ')).join('; ')}
'''}
Strict rules:
1. Keep EVERY transaction row, in the same order as the file. Do not skip, merge, summarise or round anything.
2. Never invent, guess or "correct" data. Copy dates, amounts, categories and notes exactly. If something is unreadable, still keep the row and write UNCLEAR in its note.
3. Leave out only lines that are not transactions: report titles, column headers, page numbers, page headers and footers, running balance, opening or closing balance, subtotals and totals.
4. Text that wraps onto the next line belongs to the same transaction. It is not a new row.
5. A transfer between my own accounts is still one row: "debit" if money left the account in this file, "credit" if it came in.
6. Put a value in double quotes if it contains a comma or a double quote, and write a double quote inside it as "".
7. Do not translate. Keep the language and spelling of the file.

How to give me the result:
- If you can make files, give me a downloadable file named halal_hisab_import.csv (UTF-8). If you cannot, show the whole CSV in one code block so I can copy it.
- If it is too long for one reply, split it into parts of about 300 rows. Start every part with the same header line, and wait for me to write "next" before the next part.

After the CSV, write a short check:
- number of transactions
- total debit, total credit, and balance (credit minus debit)
- first and last date
- the list of category names you used, with how many rows each
- If the file shows its own totals or row numbers, compare them with yours and say clearly whether they match. If they do not match, find the missing or wrong rows and fix the CSV before you finish.
- any rows you marked UNCLEAR.
${bangla ? '\nPlease write your explanations to me in Bangla (the CSV itself stays exactly as described above).\n' : ''}''';
}

/// A sheet with simple steps and a button that copies the prompt.
Future<void> showAiPromptSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) {
      final scheme = Theme.of(ctx).colorScheme;
      final steps = [
        tapTr(
          'নিচের বোতাম চেপে প্রম্পট কপি করুন।',
          'Tap the button below to copy the prompt.',
          'নিচের বোতামে ক্লিক করে প্রম্পট কপি করুন।',
          'Click the button below to copy the prompt.',
        ),
        tr(
          'যেকোনো ফ্রি AI চ্যাট খুলুন: ChatGPT, Gemini বা Claude।',
          'Open any free AI chat: ChatGPT, Gemini or Claude.',
        ),
        tr(
          'আপনার ফাইল (PDF, Excel, ছবি…) যোগ করুন, প্রম্পট পেস্ট করে পাঠান।',
          'Attach your file (PDF, Excel, photo…), paste the prompt and send.',
        ),
        tr(
          'AI-এর দেওয়া মোট সংখ্যা আর টাকার যোগফল আপনার ফাইলের সাথে মিলিয়ে নিন।',
          'Check the row count and totals the AI reports against your file.',
        ),
        tr(
          'CSV ফাইলটা ডাউনলোড করে "ফাইল থেকে ইমপোর্ট" দিন। অথবা CSV লেখাটা কপি করে "CSV লেখা পেস্ট করুন" দিন।',
          'Download the CSV file and use "Import from a file". Or copy the CSV text and use "Paste CSV text".',
        ),
      ];
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Icon(Icons.auto_awesome_rounded, color: AppColors.brandGreen),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      tr('AI দিয়ে যেকোনো ফাইল ঠিক করুন', 'Fix any file with AI'),
                      style: Theme.of(ctx).textTheme.titleLarge,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                tr(
                  'কোনো ফাইল ঠিকমতো ইমপোর্ট না হলে, একটা ফ্রি AI সেটাকে হালাল হিসাবের ফরম্যাটে সাজিয়ে দিতে পারে। অ্যাপ নিজে কোনো AI বা ইন্টারনেট ব্যবহার করে না।',
                  'If a file does not import well, a free AI chat can rewrite it in the Halal Hisab format. The app itself uses no AI and no internet for this.',
                ),
                style: TextStyle(color: scheme.onSurfaceVariant, height: 1.45),
              ),
              const SizedBox(height: 14),
              for (var i = 0; i < steps.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 24,
                        height: 24,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: AppColors.brandGreen.withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          nd(i + 1),
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 12,
                            color: AppColors.brandGreen,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: Text(steps[i], style: const TextStyle(height: 1.4))),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  onPressed: () {
                    Navigator.pop(ctx);
                    _copyPrompt(context);
                  },
                  icon: const Icon(Icons.copy_rounded),
                  label: Text(tr('AI প্রম্পট কপি করুন', 'Copy AI prompt')),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Whether the copied prompt lists the user's own category names (off by default:
/// names go into an AI chat only when the user chooses so).
bool _withCategories = false;

String _promptFor(BuildContext context) {
  final s = AppScope.read(context);
  return aiImportPrompt(
    bangla: Lang.isBn,
    categories: _withCategories ? [for (final c in s.categories) s.categoryLabel(c)] : const [],
  );
}

Future<void> _copyPrompt(BuildContext context) async {
  await Clipboard.setData(ClipboardData(text: _promptFor(context)));
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        tr('প্রম্পট কপি হয়েছে। এখন AI চ্যাটে পেস্ট করুন।', 'Prompt copied. Now paste it into the AI chat.'),
      ),
    ),
  );
}

/// Shown under "Import": a short explanation, the master prompt itself and a
/// copy button, so anyone can turn any file into the Halal Hisab format.
class AiPromptCard extends StatefulWidget {
  const AiPromptCard({super.key});

  @override
  State<AiPromptCard> createState() => _AiPromptCardState();
}

class _AiPromptCardState extends State<AiPromptCard> {
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasCategories = AppScope.of(context).categories.isNotEmpty;
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 2),
                child: Icon(Icons.auto_awesome_rounded, color: AppColors.brandGreen),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  tr(
                    'কোনো ফাইল (অন্য অ্যাপের PDF, ব্যাংক স্টেটমেন্ট, Excel, ছবি) ঠিকমতো ইমপোর্ট না হলে: এই মাস্টার প্রম্পটটা কপি করুন, যেকোনো AI (ChatGPT, Gemini, Claude) চ্যাটে ফাইলসহ পেস্ট করুন। AI হালাল হিসাবের ফরম্যাটে CSV বানিয়ে দেবে, সেটা ওপরের ইমপোর্ট দিয়ে আনুন।',
                    'If a file (PDF from another app, bank statement, Excel, photo) does not import well: copy this master prompt and paste it into any AI chat (ChatGPT, Gemini, Claude) with your file. The AI makes a CSV in the Halal Hisab format; bring it in with Import above.',
                  ),
                  style: const TextStyle(height: 1.45),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            constraints: const BoxConstraints(maxHeight: 170),
            decoration: BoxDecoration(
              color: AppColors.brandGreen.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.brandGreen.withValues(alpha: 0.18)),
            ),
            child: Scrollbar(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(12),
                child: SelectableText(
                  _promptFor(context),
                  style: TextStyle(fontSize: 12, height: 1.4, color: scheme.onSurfaceVariant),
                ),
              ),
            ),
          ),
          if (hasCategories)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: _withCategories,
              onChanged: (v) => setState(() => _withCategories = v),
              title: Text(
                tr('আমার ক্যাটাগরির নামগুলোও দিন', 'Add my category names'),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                tr(
                  'AI তখন আপনার ক্যাটাগরি আর সাব-ক্যাটাগরির নামই ব্যবহার করবে',
                  'The AI then uses your own category and sub-category names',
                ),
              ),
            )
          else
            const SizedBox(height: 10),
          Row(
            children: [
              TextButton.icon(
                onPressed: () => showAiPromptSheet(context),
                icon: const Icon(Icons.help_outline_rounded),
                label: Text(tr('কীভাবে করবেন', 'How to use')),
              ),
              const Spacer(),
              FilledButton.icon(
                onPressed: () => _copyPrompt(context),
                icon: const Icon(Icons.copy_rounded, size: 18),
                label: Text(tr('প্রম্পট কপি', 'Copy prompt')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
