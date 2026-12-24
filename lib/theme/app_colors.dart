import 'package:flutter/material.dart';

/// Brand palette: green, lime, yellow, plus black and white. No red anywhere.
/// Change a colour here and it changes across the whole app.
class AppColors {
  AppColors._();

  // Brand
  static const brandGreen = Color(0xFF107552);
  static const deepGreen = Color(0xFF0B3D2E);
  static const forest = Color(0xFF062219);
  static const limeGreen = Color(0xFF83C912);
  static const brandGold = Color(0xFFF2B705);
  static const amberDark = Color(0xFF8A5F00); // a yellow that is readable on white (5:1 on the paper colour)
  static const mint = Color(0xFFE3F1E9);

  // The logo's own colours (app icon, header logo, opening animation)
  static const logoGreen = Color(0xFF053D2E);
  static const logoLime = Color(0xFFABDB59);

  // Black and white
  static const ink = Color(0xFF0E1512);
  static const white = Color(0xFFFFFFFF);
  static const paper = Color(0xFFF3F6F1);
  static const night = Color(0xFF060A08);

  /// Income = green, expense = black/white text, negative balance = yellow.
  static Color credit(BuildContext c) => _dark(c) ? const Color(0xFF5DD39E) : brandGreen;
  static Color debit(BuildContext c) => _dark(c) ? const Color(0xFFF5F7F6) : ink;
  static Color negative(BuildContext c) => _dark(c) ? brandGold : amberDark;

  /// Accent for expenses (buttons, chips): yellow, with black text on it.
  static const expenseAccent = brandGold;
  static const onExpenseAccent = ink;

  static bool _dark(BuildContext c) => Theme.of(c).brightness == Brightness.dark;

  static const greenGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF15885F), brandGreen, deepGreen],
  );

  /// Income categories in the chart use green and lime shades.
  static const creditShades = <Color>[
    Color(0xFF107552),
    Color(0xFF83C912),
    Color(0xFF0B3D2E),
    Color(0xFF4FB286),
    Color(0xFFB5DD6E),
    Color(0xFF1F5C46),
    Color(0xFF9BE3C0),
  ];

  /// Expense categories in the chart use yellow/amber and grey shades. No very pale shade:
  /// every one stays visible on a white card and on the dark background.
  static const debitShades = <Color>[
    Color(0xFFF2B705),
    Color(0xFF59625E),
    Color(0xFFD99A00),
    Color(0xFF8A5F00),
    Color(0xFF8A938F),
    Color(0xFFC9A227),
    Color(0xFF3F4744),
    Color(0xFFE0B84A),
  ];

  /// Small slices together as "Others"
  static const others = Color(0xFF9AA39F);

  /// Colours to choose from for category icons (all match the brand).
  static const categoryPalette = <Color>[
    Color(0xFF107552),
    Color(0xFF83C912),
    Color(0xFF0B3D2E),
    Color(0xFFF2B705),
    Color(0xFF4FB286),
    Color(0xFF9A6B00),
    Color(0xFF2B302E),
    Color(0xFFD99A00),
    Color(0xFF6B7470),
    Color(0xFF5E9E1A),
  ];

  /// The palette of earlier versions (the database migration needs it to replace red/blue/purple).
  static const legacyPalette = <int>[
    0xFF107552,
    0xFF83C912,
    0xFF0B3D2E,
    0xFFF2B705,
    0xFF2E7D9A,
    0xFF7A5CA8,
    0xFFC8553D,
    0xFFB5651D,
    0xFF5E6663,
    0xFFD9467A,
  ];
}
