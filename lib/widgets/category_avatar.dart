import 'package:flutter/material.dart';

import '../data/models.dart';

/// First letter of the category name on a soft rounded square in the category colour.
class CategoryAvatar extends StatelessWidget {
  const CategoryAvatar({super.key, required this.category, this.size = 40});
  final TxCategory? category;
  final double size;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final color = Color(category?.color ?? 0xFF6B7470);
    final name = category?.name.trim() ?? '?';
    // A name that starts with an emoji ("🛒 Bajar") uses that emoji as its icon.
    final emoji = leadingEmoji(name);
    final letter = emoji ?? (name.isEmpty ? '?' : name.characters.first.toUpperCase());
    // Text on a very light colour (yellow) is hard to read, so use a darker text colour.
    // In dark mode the letter is made much lighter, so dark colours stay readable too.
    final fg = dark
        ? Color.lerp(color, Colors.white, 0.62)!
        : (color.computeLuminance() > 0.4 ? Color.lerp(color, Colors.black, 0.45)! : color);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: dark ? 0.30 : 0.16),
        borderRadius: BorderRadius.circular(size * 0.34),
      ),
      child: Text(
        letter,
        textScaler: TextScaler.noScaling,
        style: TextStyle(color: fg, fontWeight: FontWeight.w800, fontSize: size * (emoji != null ? 0.48 : 0.42)),
      ),
    );
  }
}

/// The emoji a category name starts with ("🛒 Bajar" → "🛒"), or null.
String? leadingEmoji(String name) {
  final t = name.trimLeft();
  if (t.isEmpty) return null;
  final first = t.characters.first;
  final r = first.runes.first;
  final isEmoji = (r >= 0x1F000 && r <= 0x1FAFF) || (r >= 0x2600 && r <= 0x27BF) || (r >= 0x2B00 && r <= 0x2BFF);
  return isEmoji ? first : null;
}
