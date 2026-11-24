import 'package:flutter/material.dart';

/// ব্র্যান্ড প্যালেট: সবুজ, লাইম, হলুদ আর সাদা-কালো। লাল কোথাও নেই।
/// রঙ বদলাতে চাইলে শুধু এই ফাইলটা বদলালেই পুরো অ্যাপে বদলে যাবে।
class AppColors {
  AppColors._();

  // ব্র্যান্ড
  static const brandGreen = Color(0xFF107552);
  static const deepGreen = Color(0xFF0B3D2E);
  static const forest = Color(0xFF062219);
  static const limeGreen = Color(0xFF83C912);
  static const brandGold = Color(0xFFF2B705);
  static const amberDark = Color(0xFF9A6B00); // সাদা পটভূমিতে পড়ার মতো হলুদ
  static const mint = Color(0xFFE3F1E9);

  // সাদা-কালো
  static const ink = Color(0xFF0E1512);
  static const white = Color(0xFFFFFFFF);
  static const paper = Color(0xFFF3F6F1);
  static const night = Color(0xFF060A08);

  /// আয় = সবুজ, খরচ = কালো/সাদা লেখা, মাইনাস ব্যালেন্স = হলুদ।
  static Color credit(BuildContext c) => _dark(c) ? const Color(0xFF5DD39E) : brandGreen;
  static Color debit(BuildContext c) => _dark(c) ? const Color(0xFFF5F7F6) : ink;
  static Color negative(BuildContext c) => _dark(c) ? brandGold : amberDark;

  /// খরচ বোঝাতে অ্যাকসেন্ট (বাটন, চিপ): হলুদ। এর উপরের লেখা কালো।
  static const expenseAccent = brandGold;
  static const onExpenseAccent = ink;

  static bool _dark(BuildContext c) => Theme.of(c).brightness == Brightness.dark;

  static const greenGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF15885F), brandGreen, deepGreen],
  );

  /// চার্টে আয়ের ক্যাটাগরিগুলো সবুজ-লাইমের শেডে।
  static const creditShades = <Color>[
    Color(0xFF107552),
    Color(0xFF83C912),
    Color(0xFF0B3D2E),
    Color(0xFF4FB286),
    Color(0xFFB5DD6E),
    Color(0xFF1F5C46),
    Color(0xFF9BE3C0),
  ];

  /// চার্টে খরচের ক্যাটাগরিগুলো হলুদ-অ্যাম্বার ও ধূসর শেডে।
  static const debitShades = <Color>[
    Color(0xFFF2B705),
    Color(0xFF2B302E),
    Color(0xFFFFD95A),
    Color(0xFF9A6B00),
    Color(0xFF8A938F),
    Color(0xFFD99A00),
    Color(0xFFFFEAA3),
    Color(0xFF5A625F),
  ];

  /// ছোট ছোট টুকরো একসাথে "অন্যান্য"
  static const others = Color(0xFFBFC6C2);

  /// ক্যাটাগরির আইকনের রঙ বাছাইয়ের জন্য (সব ব্র্যান্ডের সাথে মানানসই)।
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

  /// আগের ভার্সনের প্যালেট (ডাটাবেস মাইগ্রেশনে লাল/নীল/বেগুনি বদলাতে লাগে)।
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
