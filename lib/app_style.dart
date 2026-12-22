import 'package:flutter/material.dart';

/// 全 App 共用配色（紫罗兰主色 + 浅灰紫背景）
class AppColors {
  AppColors._();

  static const Color primary = Color(0xFF625BF6);
  static const Color primaryDark = Color(0xFF4B44D9);
  static const Color primarySoft = Color(0xFFEDECFE);

  static const Color bg = Color(0xFFF8F7FC);
  static const Color cardBorder = Color(0xFFECEAF6);

  static const Color ink = Color(0xFF221F2E);
  static const Color inkSoft = Color(0xFF4A455C);
  static const Color sub = Color(0xFF8B869B);
  static const Color hint = Color(0xFFB4AFC6);

  static const Color fieldFill = Color(0xFFF7F6FC);
  static const Color thumb = Color(0xFFF1F0F8);
  static const Color divider = Color(0xFFECEAF6);

  static const Color danger = Color(0xFFD9482B);
  static const Color dangerSoft = Color(0xFFFDECE8);
  static const Color amber = Color(0xFFB07A1E);
  static const Color amberSoft = Color(0xFFFEF4DE);
  static const Color green = Color(0xFF2E8B57);
  static const Color greenSoft = Color(0xFFE8F6EE);
  static const Color info = Color(0xFF2F6FD6);
  static const Color infoSoft = Color(0xFFE8F1FD);
}

/// 分类卡片按顺序轮换的配色（浅底 + 深字）
const List<({Color bg, Color fg})> kCategoryPalette = <({Color bg, Color fg})>[
  (bg: Color(0xFFE9E7FE), fg: Color(0xFF5A52E8)),
  (bg: Color(0xFFE1F4EE), fg: Color(0xFF1E9C82)),
  (bg: Color(0xFFFFEDE3), fg: Color(0xFFE8702A)),
  (bg: Color(0xFFE4F0FD), fg: Color(0xFF2F7BD8)),
  (bg: Color(0xFFFDE8F1), fg: Color(0xFFD4467E)),
  (bg: Color(0xFFEFEFF5), fg: Color(0xFF68647E)),
];
