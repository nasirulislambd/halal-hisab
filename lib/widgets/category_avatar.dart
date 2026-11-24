import 'package:flutter/material.dart';

import '../data/models.dart';

/// ক্যাটাগরির নামের প্রথম অক্ষর, ক্যাটাগরির রঙের গোল ব্যাকগ্রাউন্ডে।
class CategoryAvatar extends StatelessWidget {
  const CategoryAvatar({super.key, required this.category, this.size = 40});
  final TxCategory? category;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = Color(category?.color ?? 0xFF5E6663);
    final name = category?.name.trim() ?? '?';
    final letter = name.isEmpty ? '?' : name.characters.first.toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: color.withValues(alpha: 0.16), shape: BoxShape.circle),
      child: Text(
        letter,
        style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: size * 0.42),
      ),
    );
  }
}
