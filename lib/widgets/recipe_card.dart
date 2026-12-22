import 'package:flutter/material.dart';

import '../models/recipe.dart';

/// 首页的菜谱卡片：点卡片直接跳抖音，长按或点 ⋯ 出操作菜单
class RecipeCard extends StatelessWidget {
  const RecipeCard({
    super.key,
    required this.recipe,
    required this.onTap,
    required this.onMore,
  });

  final Recipe recipe;
  final VoidCallback onTap;
  final VoidCallback onMore;

  static String formatDate(DateTime d) {
    final now = DateTime.now();
    if (d.year == now.year) return '${d.month}月${d.day}日';
    return '${d.year}年${d.month}月${d.day}日';
  }

  @override
  Widget build(BuildContext context) {
    final trimmedName = recipe.name.trim();
    final initial = trimmedName.isEmpty ? '菜' : trimmedName.substring(0, 1);

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        onLongPress: onMore,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFF3E3DB)),
          ),
          padding: const EdgeInsets.fromLTRB(14, 14, 4, 14),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: const Color(0xFFFFEDE6),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  initial,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFFFF5A3C),
                  ),
                ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      recipe.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF2B2320),
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        const Icon(Icons.schedule_rounded, size: 13, color: Color(0xFFB5A8A1)),
                        const SizedBox(width: 4),
                        Text(
                          '添加于 ${formatDate(recipe.createdTime)}',
                          style: const TextStyle(fontSize: 12, color: Color(0xFF9A8C85)),
                        ),
                        if (!recipe.hasVideoId) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFF3DC),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text(
                              '浏览器打开',
                              style: TextStyle(fontSize: 11, color: Color(0xFFB07A1E)),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    onPressed: onTap,
                    tooltip: '跳到抖音',
                    icon: const Icon(Icons.play_circle_fill_rounded, size: 34, color: Color(0xFFFF5A3C)),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 42, minHeight: 42),
                  ),
                  const Text('去抖音看', style: TextStyle(fontSize: 11, color: Color(0xFF9A8C85))),
                ],
              ),
              IconButton(
                onPressed: onMore,
                tooltip: '更多操作',
                icon: const Icon(Icons.more_vert_rounded, size: 20, color: Color(0xFFB5A8A1)),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 40),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
