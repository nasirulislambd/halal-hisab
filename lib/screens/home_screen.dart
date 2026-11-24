import 'package:flutter/material.dart';

import '../categories/categories_screen.dart';
import '../filters/filter_banner.dart';
import '../filters/filter_sheet.dart';
import '../filters/period_bar.dart';
import '../import_export/backup_screen.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import 'overview_screen.dart';
import 'transactions_screen.dart';

/// মূল স্ক্রিন: উপরে পিরিয়ড ও ফিল্টার, নিচে দুটি ট্যাব (সোয়াইপ করে বদলানো যায়)।
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final onBar = dark ? Theme.of(context).colorScheme.onSurface : AppColors.white;

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('হালাল হিসাব', style: TextStyle(fontWeight: FontWeight.w700)),
          actions: [
            IconButton(
              tooltip: 'ফিল্টার',
              onPressed: () => showFilterSheet(context),
              icon: Badge(
                isLabelVisible: state.filterActive,
                backgroundColor: AppColors.limeGreen,
                smallSize: 10,
                child: const Icon(Icons.filter_alt_outlined),
              ),
            ),
            PopupMenuButton<String>(
              tooltip: 'আরও',
              onSelected: (v) {
                final page = v == 'cat' ? const CategoriesScreen() : const BackupScreen();
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'cat',
                  child: ListTile(leading: Icon(Icons.category_outlined), title: Text('ক্যাটাগরি')),
                ),
                PopupMenuItem(
                  value: 'backup',
                  child: ListTile(
                      leading: Icon(Icons.save_alt_outlined), title: Text('ব্যাকআপ ও রিস্টোর')),
                ),
              ],
            ),
          ],
          bottom: TabBar(
            labelColor: onBar,
            unselectedLabelColor: onBar.withValues(alpha: 0.65),
            indicatorColor: AppColors.limeGreen,
            indicatorWeight: 3,
            labelStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
            tabs: const [
              Tab(text: 'সারসংক্ষেপ'),
              Tab(text: 'লেনদেন'),
            ],
          ),
        ),
        body: Column(
          children: [
            if (!state.loaded) const LinearProgressIndicator(),
            const PeriodBar(),
            const FilterBanner(),
            const Expanded(
              child: TabBarView(
                children: [OverviewScreen(), TransactionsScreen()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
