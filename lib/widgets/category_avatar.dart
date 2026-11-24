import 'package:flutter/material.dart';

import '../data/models.dart';

/// ক্যাটাগরির নামের প্রথম অক্ষর, ক্যাটাগরির রঙের নরম গোলাকার-চৌকো পটভূমিতে।
class CategoryAvatar extends StatelessWidget {
  const CategoryAvatar({super.key, required this.category, this.size = 40});
  final TxCategory? category;
  final double size;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final color = Color(category?.color ?? 0xFF6B7470);
    final name = category?.name.trim() ?? '?';
    final letter = name.isEmpty ? '?' : name.characters.first.toUpperCase();
    // খুব হালকা রঙে (হলুদ) লেখা পড়া কঠিন, তাই লেখার রঙ একটু গাঢ়
    final fg = dark
        ? Color.lerp(color, Colors.white, 0.35)!
        : (color.computeLuminance() > 0.4 ? Color.lerp(color, Colors.black, 0.45)! : color);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: dark ? 0.22 : 0.16),
        borderRadius: BorderRadius.circular(size * 0.34),
      ),
      child: Text(
        letter,
        style: TextStyle(color: fg, fontWeight: FontWeight.w800, fontSize: size * 0.42),
      ),
    );
  }
}
