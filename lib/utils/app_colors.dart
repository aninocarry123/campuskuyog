import 'package:flutter/material.dart';

/// CampusKuyog palette (UX Pilot reference): dark teal, white, gold accent.
class AppColors {
  static const Color primary = Color(0xFF125B53);
  static const Color primaryDark = Color(0xFF0C463F);
  static const Color primaryMid = Color(0xFF1B7A6E);
  static const Color primaryLight = Color(0xFFE3F1EE);

  static const Color accent = Color(0xFFFCD34D);
  static const Color accentDark = Color(0xFFE8B214);
  static const Color accentLight = Color(0xFFFEF3C7);

  static const Color background = Color(0xFFF6F8F8);
  static const Color field = Color(0xFFF1F4F4);
  static const Color border = Color(0xFFE3E8E7);

  static const Color text = Color(0xFF13201E);
  static const Color textMuted = Color(0xFF6B7A78);

  static const Color success = Color(0xFF15936F);
  static const Color successLight = Color(0xFFE5F6EF);
  static const Color danger = Color(0xFFDC2F45);
  static const Color dangerLight = Color(0xFFFDECEE);
  static const Color warning = Color(0xFFF59E0B);
  static const Color warningLight = Color(0xFFFFF4DC);
  static const Color info = Color(0xFF2F7FD8);
  static const Color purple = Color(0xFF7C4DDB);

  // Category tints (canteen orange, printing blue, drop-off purple).
  static const Color catFood = Color(0xFFEA7A1E);
  static const Color catPrint = Color(0xFF2F7FD8);
  static const Color catDocs = Color(0xFF7C4DDB);
  static const Color catFetch = Color(0xFF15936F);

  static const LinearGradient gradient = LinearGradient(
    colors: [Color(0xFF125B53), Color(0xFF1B7A6E)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}
