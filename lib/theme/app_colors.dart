import 'package:flutter/material.dart';

/// ব্র্যান্ড প্যালেট (Brand\Nasirul Islam Brand Guidelines.png থেকে)।
/// রঙ বদলাতে চাইলে শুধু এই ফাইলটা বদলালেই পুরো অ্যাপে বদলে যাবে।
class AppColors {
  AppColors._();

  static const brandGreen = Color(0xFF107552);
  static const limeGreen = Color(0xFF83C912);
  static const brandGold = Color(0xFFF2B705);
  static const deepGreen = Color(0xFF0B3D2E);
  static const warmWhite = Color(0xFFF7F5EF);
  static const mintTint = Color(0xFFE6F2EC);
  static const ink = Color(0xFF1A1A1A);
  static const white = Color(0xFFFFFFFF);

  /// আয় (ক্রেডিট) = ব্র্যান্ড গ্রিন, খরচ (ডেবিট) = ধূসর, মাইনাস ব্যালেন্স = নরম লাল।
  static const credit = brandGreen;
  static const debit = Color(0xFF5E6663);
  static const negative = Color(0xFFC8553D);

  /// চার্টে আয়ের ক্যাটাগরিগুলো সবুজের শেডে।
  static const creditShades = <Color>[
    Color(0xFF107552),
    Color(0xFF83C912),
    Color(0xFF0B3D2E),
    Color(0xFF4FB286),
    Color(0xFFB5DD6E),
    Color(0xFF1F5C46),
    Color(0xFF7DCBA6),
  ];

  /// চার্টে খরচের ক্যাটাগরিগুলো ধূসরের শেডে।
  static const debitShades = <Color>[
    Color(0xFF3F4543),
    Color(0xFF9AA19E),
    Color(0xFF6B7370),
    Color(0xFFC6CBC9),
    Color(0xFF2A2F2D),
    Color(0xFF838B88),
    Color(0xFFB0B6B3),
  ];

  /// ২% এর কম অংশগুলো একসাথে "অন্যান্য" — গোল্ড অ্যাকসেন্ট।
  static const others = brandGold;

  /// ক্যাটাগরির আইকনের রঙ বাছাইয়ের জন্য।
  static const categoryPalette = <Color>[
    Color(0xFF107552),
    Color(0xFF83C912),
    Color(0xFF0B3D2E),
    Color(0xFFF2B705),
    Color(0xFF2E7D9A),
    Color(0xFF7A5CA8),
    Color(0xFFC8553D),
    Color(0xFFB5651D),
    Color(0xFF5E6663),
    Color(0xFFD9467A),
  ];
}
