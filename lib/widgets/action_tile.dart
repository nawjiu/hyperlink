import 'package:flutter/material.dart';

import '../app_style.dart';

/// 底部弹层顶部的灰色小横条
class SheetHandle extends StatelessWidget {
  const SheetHandle({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 40,
        height: 4,
        decoration: BoxDecoration(
          color: const Color(0xFFDDD9EA),
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}

/// 底部弹层里的一行操作
class ActionTile extends StatelessWidget {
  const ActionTile({
    super.key,
    required this.icon,
    required this.title,
    required this.onTap,
    this.color,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppColors.ink;
    return ListTile(
      leading: Icon(icon, color: c, size: 22),
      title: Text(title, style: TextStyle(fontSize: 15, color: c, fontWeight: FontWeight.w500)),
      onTap: onTap,
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 22),
    );
  }
}
