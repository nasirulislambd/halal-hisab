import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../utils/money.dart';

/// মোট আয়, মোট খরচ ও ব্যালেন্স।
class SummaryCards extends StatelessWidget {
  const SummaryCards({super.key, required this.credit, required this.debit});
  final int credit;
  final int debit;

  @override
  Widget build(BuildContext context) {
    final balance = credit - debit;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      children: [
        // ব্যালেন্স কার্ড (বড়)
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
          decoration: BoxDecoration(
            color: dark ? const Color(0xFF12392C) : AppColors.deepGreen,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('ব্যালেন্স', style: TextStyle(color: Colors.white70, fontSize: 14)),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  formatMoney(balance, withSymbol: true, showPlus: true),
                  style: TextStyle(
                    color: balance < 0 ? const Color(0xFFFF9F8A) : AppColors.limeGreen,
                    fontSize: 32,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(child: _MiniCard(label: 'মোট আয়', amount: credit, color: AppColors.credit, icon: Icons.south_west)),
            const SizedBox(width: 10),
            Expanded(child: _MiniCard(label: 'মোট খরচ', amount: debit, color: AppColors.debit, icon: Icons.north_east)),
          ],
        ),
      ],
    );
  }
}

class _MiniCard extends StatelessWidget {
  const _MiniCard({required this.label, required this.amount, required this.color, required this.icon});
  final String label;
  final int amount;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final c = dark && color == AppColors.debit ? Colors.white70 : (dark ? const Color(0xFF5CC49A) : color);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 16, color: c),
                const SizedBox(width: 6),
                Text(label, style: TextStyle(color: c, fontWeight: FontWeight.w600)),
              ],
            ),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                formatMoney(amount, withSymbol: true),
                style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
