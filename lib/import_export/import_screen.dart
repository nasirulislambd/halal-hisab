import 'package:flutter/material.dart';

import '../data/models.dart';
import '../l10n/lang.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../utils/bn_date.dart';
import '../utils/money.dart';
import '../widgets/glass.dart';
import 'ai_prompt.dart';
import 'import_flow.dart';
import 'table_import.dart';

/// Bulk import from CSV / Excel / PDF: the user checks which column is what,
/// matches categories, sees a preview, then imports.
class ImportMappingScreen extends StatefulWidget {
  const ImportMappingScreen({super.key, required this.fileName, required this.table});
  final String fileName;
  final RawTable table;

  @override
  State<ImportMappingScreen> createState() => _ImportMappingScreenState();
}

class _ImportMappingScreenState extends State<ImportMappingScreen> {
  late ColumnMapping mapping;
  late MappedRows result;

  /// category names found in the file (as written there) -> rows
  Map<String, int> fileCategories = {};

  RawTable get t => widget.table;

  @override
  void initState() {
    super.initState();
    mapping = guessMapping(t)..defaultCategory = tr('অন্যান্য', 'Others');
    _recompute();
  }

  void _recompute() {
    final raw = applyMapping(t, mapping.copy()..categoryMap.clear());
    final counts = <String, int>{};
    final names = <String, String>{};
    for (final r in raw.bundle.rows) {
      final k = r.category.toLowerCase();
      names.putIfAbsent(k, () => r.category);
      counts[names[k]!] = (counts[names[k]!] ?? 0) + 1;
    }
    fileCategories = counts;
    result = applyMapping(t, mapping);
  }

  void _change(VoidCallback f) => setState(() {
    f();
    _recompute();
  });

  String _fieldLabel(ImportField f) => switch (f) {
    ImportField.date => tr('তারিখ *', 'Date *'),
    ImportField.time => tr('সময়', 'Time'),
    ImportField.amount => tr('টাকা (+ / −)', 'Amount (+ / −)'),
    ImportField.income => tr('আয়ের কলাম', 'Income column'),
    ImportField.expense => tr('খরচের কলাম', 'Expense column'),
    ImportField.type => tr('ধরন (আয়/খরচ)', 'Type (income/expense)'),
    ImportField.category => tr('ক্যাটাগরি', 'Category'),
    ImportField.title => tr('শিরোনাম (নোটের শুরুতে)', 'Title (added to the note)'),
    ImportField.note => tr('নোট / বিবরণ', 'Note / description'),
  };

  String _columnLabel(int c) {
    final letter = c < 26 ? String.fromCharCode(65 + c) : '${c + 1}';
    final firstData = mapping.hasHeader ? 1 : 0;
    String sample = '';
    for (var r = firstData; r < t.rows.length && r < firstData + 20; r++) {
      sample = t.cell(r, c);
      if (sample.isNotEmpty) break;
    }
    if (sample.length > 18) sample = '${sample.substring(0, 18)}…';
    final head = mapping.hasHeader ? t.cell(0, c) : '';
    if (head.isNotEmpty) return '$letter · $head';
    return '$letter · ${sample.isEmpty ? tr('খালি', 'empty') : sample}';
  }

  Future<void> _continue() async {
    final ok = await confirmAndImport(context, widget.fileName, result.bundle, ignoredLines: result.ignored);
    if (ok && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final b = result.bundle;
    final dataRows = t.rows.length - (mapping.hasHeader ? 1 : 0);
    final kind = switch (t.source) {
      TableSource.pdf => 'PDF',
      TableSource.excel => 'Excel',
      TableSource.csv => 'CSV',
    };
    final noAmount =
        mapping.col(ImportField.amount) < 0 &&
        mapping.col(ImportField.income) < 0 &&
        mapping.col(ImportField.expense) < 0;
    final noDate = mapping.col(ImportField.date) < 0;

    Widget fieldRow(ImportField f) {
      final value = mapping.col(f);
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 10, 4),
        child: Row(
          children: [
            Expanded(
              flex: 4,
              child: Text(_fieldLabel(f), style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
            Expanded(
              flex: 6,
              child: DropdownButton<int>(
                isExpanded: true,
                value: value,
                underline: const SizedBox.shrink(),
                borderRadius: BorderRadius.circular(16),
                items: [
                  DropdownMenuItem(
                    value: -1,
                    child: Text(tr('— ফাইলে নেই', '— not in file'), style: TextStyle(color: scheme.onSurfaceVariant)),
                  ),
                  for (var c = 0; c < t.width; c++)
                    DropdownMenuItem(
                      value: c,
                      child: Text(_columnLabel(c), maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) => _change(() {
                  if (v == null || v < 0) {
                    mapping.columns.remove(f);
                  } else {
                    // one column can only mean one thing
                    mapping.columns.removeWhere((k, c) => c == v);
                    mapping.columns[f] = v;
                    if (f == ImportField.amount) {
                      mapping.columns.remove(ImportField.income);
                      mapping.columns.remove(ImportField.expense);
                    }
                    if (f == ImportField.income || f == ImportField.expense) mapping.columns.remove(ImportField.amount);
                  }
                }),
              ),
            ),
          ],
        ),
      );
    }

    Widget divider() => const Divider(indent: 16, endIndent: 16, height: 1);

    final existing = state.categories.where((c) => !c.archived).map(state.categoryLabel).toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final newCats = fileCategories.entries.where((e) => state.findCategoryByName(e.key) == null).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final matched = fileCategories.length - newCats.length;

    return GlassPage(
      title: tr('হিসাব ইমপোর্ট', 'Import transactions'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
        children: [
          Glass(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: AppColors.brandGreen.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    kind,
                    style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.brandGreen, fontSize: 12),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.fileName, style: text.titleMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 4),
                      Text(
                        tr('${nd(dataRows)}টি লাইন, ${nd(t.width)}টি কলাম', '$dataRows lines, ${t.width} columns'),
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          SectionLabel(tr('কোন কলামে কী আছে?', 'Which column is what?')),
          SoftCard(
            child: Column(
              children: [
                SwitchListTile(
                  contentPadding: const EdgeInsets.fromLTRB(16, 0, 10, 0),
                  title: Text(tr('প্রথম লাইনে কলামের নাম', 'First line has column names')),
                  value: mapping.hasHeader,
                  onChanged: (v) => _change(() => mapping.hasHeader = v),
                ),
                divider(),
                for (final f in ImportField.values) ...[fieldRow(f), if (f != ImportField.values.last) divider()],
              ],
            ),
          ),
          SectionLabel(tr('অন্যান্য', 'Options')),
          SoftCard(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr('তারিখের ধরন', 'Date format'), style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                PillToggle<DateOrder>(
                  dense: true,
                  values: const [DateOrder.auto, DateOrder.dmy, DateOrder.mdy],
                  selected: mapping.dateOrder == DateOrder.ymd ? DateOrder.auto : mapping.dateOrder,
                  label: (o) => switch (o) {
                    DateOrder.dmy => tr('দিন/মাস', 'Day/Month'),
                    DateOrder.mdy => tr('মাস/দিন', 'Month/Day'),
                    _ => tr('নিজে বুঝে নিক', 'Automatic'),
                  },
                  onChanged: (o) => _change(() => mapping.dateOrder = o),
                ),
                if (mapping.col(ImportField.amount) >= 0) ...[
                  const SizedBox(height: 14),
                  Text(
                    tr('চিহ্ন ছাড়া টাকা মানে', 'An amount without a sign is'),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    tr(
                      'ধরন কলামে "আয়/খরচ" লেখা থাকলে সেটাই মানা হয়।',
                      'If a type column says income/expense, that is used instead.',
                    ),
                    style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 8),
                  PillToggle<SignMode>(
                    dense: true,
                    values: SignMode.values,
                    selected: mapping.signMode,
                    label: (m) => switch (m) {
                      SignMode.signed => tr('− খরচ, + আয়', '− exp, + inc'),
                      SignMode.allExpense => tr('সব খরচ', 'All expense'),
                      SignMode.allIncome => tr('সব আয়', 'All income'),
                    },
                    onChanged: (m) => _change(() => mapping.signMode = m),
                  ),
                ],
                const SizedBox(height: 14),
                Text(
                  tr('ক্যাটাগরি না থাকলে', 'When a line has no category'),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                DropdownButton<String>(
                  isExpanded: true,
                  value: existing.contains(mapping.defaultCategory) ? mapping.defaultCategory : null,
                  hint: Text(mapping.defaultCategory),
                  underline: const SizedBox.shrink(),
                  items: [for (final n in existing) DropdownMenuItem(value: n, child: Text(n))],
                  onChanged: (v) => _change(() => mapping.defaultCategory = v ?? mapping.defaultCategory),
                ),
              ],
            ),
          ),
          if (newCats.isNotEmpty) ...[
            SectionLabel(
              tr('নতুন ক্যাটাগরি (${nd(newCats.length)}টি)', 'New categories (${newCats.length})'),
              trailing: matched > 0
                  ? Text(
                      tr('${nd(matched)}টি আগের সাথে মিলেছে', '$matched match existing'),
                      style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
                    )
                  : null,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
              child: Text(
                tr(
                  'ফাইলের যে নামগুলো অ্যাপে নেই। চাইলে অ্যাপের কোনো ক্যাটাগরির সাথে মিলিয়ে দিন, নইলে নতুন তৈরি হবে।',
                  'Names in the file that the app does not have yet. Match them to an existing category, or a new one is created.',
                ),
                style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
              ),
            ),
            SoftCard(
              child: Column(
                children: [
                  for (var i = 0; i < newCats.length; i++) ...[
                    if (i > 0) divider(),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 2, 10, 2),
                      child: Row(
                        children: [
                          Expanded(
                            flex: 5,
                            child: Text(
                              '${newCats[i].key}  (${nd(newCats[i].value)})',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ),
                          Expanded(
                            flex: 5,
                            child: DropdownButton<String>(
                              isExpanded: true,
                              underline: const SizedBox.shrink(),
                              value: mapping.categoryMap[newCats[i].key.toLowerCase()] ?? '',
                              items: [
                                DropdownMenuItem(
                                  value: '',
                                  child: Text(
                                    tr('নতুন ক্যাটাগরি', 'New category'),
                                    style: const TextStyle(color: AppColors.brandGreen),
                                  ),
                                ),
                                for (final n in existing)
                                  DropdownMenuItem(
                                    value: n,
                                    child: Text(n, overflow: TextOverflow.ellipsis),
                                  ),
                              ],
                              onChanged: (v) => _change(() {
                                final k = newCats[i].key.toLowerCase();
                                if (v == null || v.isEmpty) {
                                  mapping.categoryMap.remove(k);
                                } else {
                                  mapping.categoryMap[k] = v;
                                }
                              }),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          SectionLabel(tr('আগে দেখে নিন', 'Preview')),
          SoftCard(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (noDate || noAmount)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      noDate
                          ? tr('কোন কলামে তারিখ, সেটা বেছে দিন।', 'Choose the column that has the date.')
                          : tr('কোন কলামে টাকা, সেটা বেছে দিন।', 'Choose the column that has the amount.'),
                      style: TextStyle(color: AppColors.negative(context), fontWeight: FontWeight.w700),
                    ),
                  ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _chip(
                      context,
                      tr('${nd(b.rows.length)}টি লেনদেন', '${b.rows.length} transactions'),
                      AppColors.brandGreen,
                    ),
                    if (b.errors.isNotEmpty)
                      _chip(
                        context,
                        tr('${nd(b.errors.length)}টি পড়া যায়নি', '${b.errors.length} unreadable'),
                        AppColors.negative(context),
                      ),
                    if (result.ignored > 0)
                      _chip(
                        context,
                        tr('${nd(result.ignored)}টি অন্য লাইন বাদ', '${result.ignored} other lines skipped'),
                        scheme.onSurfaceVariant,
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                _total(
                  tr('মোট আয়', 'Total income'),
                  formatMoney(b.totalCredit, withSymbol: true),
                  AppColors.credit(context),
                ),
                _total(
                  tr('মোট খরচ', 'Total expense'),
                  formatMoney(b.totalDebit, withSymbol: true),
                  AppColors.debit(context),
                ),
                _total(
                  tr('ব্যালেন্স', 'Balance'),
                  formatMoney(b.totalCredit - b.totalDebit, withSymbol: true, showPlus: true),
                  b.totalCredit >= b.totalDebit ? AppColors.credit(context) : AppColors.negative(context),
                ),
                const Divider(height: 20),
                for (final r in b.rows.take(12)) _previewRow(context, r),
                if (b.rows.length > 12)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      tr('…আরও ${nd(b.rows.length - 12)}টি', '…and ${b.rows.length - 12} more'),
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  ),
                if (b.errors.isNotEmpty) ...[
                  const Divider(height: 20),
                  Text(
                    tr('যে লাইনগুলো পড়া যায়নি:', 'Lines that could not be read:'),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  for (final e in b.errors.take(4))
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(e, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                    ),
                  const SizedBox(height: 6),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          SoftCard(
            child: ListTile(
              contentPadding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
              leading: const Icon(Icons.auto_awesome_rounded, color: AppColors.brandGreen),
              title: Text(
                tr('সব লেনদেন আসেনি বা এলোমেলো?', 'Rows missing or mixed up?'),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                tr(
                  'AI প্রম্পট কপি করে ফাইলটা ফ্রি AI চ্যাটে দিন, ঠিক ফরম্যাটের CSV পাবেন।',
                  'Copy the AI prompt and give this file to a free AI chat to get a clean CSV.',
                ),
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => showAiPromptSheet(context),
            ),
          ),
          const SizedBox(height: 18),
          BigButton(
            label: tr('পরের ধাপ', 'Continue'),
            icon: Icons.arrow_forward_rounded,
            onTap: b.rows.isEmpty ? null : _continue,
          ),
        ],
      ),
    );
  }

  Widget _chip(BuildContext context, String label, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
    child: Text(
      label,
      style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 12.5),
    ),
  );

  Widget _total(String k, String v, Color c) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        Expanded(child: Text(k)),
        Text(
          v,
          style: TextStyle(fontWeight: FontWeight.w700, color: c),
        ),
      ],
    ),
  );

  Widget _previewRow(BuildContext context, dynamic r) {
    final scheme = Theme.of(context).colorScheme;
    final credit = r.type == TxType.credit;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 82,
            child: Text(
              fmtDateShort(r.dateTime as DateTime),
              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(r.category as String, style: const TextStyle(fontWeight: FontWeight.w600)),
                if ((r.note as String).isNotEmpty)
                  Text(
                    r.note as String,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '${credit ? '+' : '−'}${formatMoney(r.amount as int)}',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: credit ? AppColors.credit(context) : AppColors.debit(context),
            ),
          ),
        ],
      ),
    );
  }
}
