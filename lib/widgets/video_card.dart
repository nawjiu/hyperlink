import 'package:flutter/material.dart';

import '../app_style.dart';
import '../models/video_item.dart';

/// 视频卡片：
/// - 点卡片本身：展开 / 收起备注（默认只显示一行，超出省略）
/// - 点右侧「去 xx 看 / 打开链接」：直接跳对应 App 的视频
/// - 点 ⋯：编辑 / 复制链接 / 删除
class VideoCard extends StatefulWidget {
  const VideoCard({
    super.key,
    required this.video,
    required this.onOpen,
    required this.onMore,
    this.showCategory = false,
    this.selecting = false,
    this.selected = false,
    this.onSelect,
    this.onLongPress,
  });

  final VideoItem video;
  final VoidCallback onOpen;
  final VoidCallback onMore;

  /// 跨分类的搜索结果里，标题上面多显示一个分类小标签
  final bool showCategory;

  /// 多选模式：点卡片变成勾选 / 取消，右侧显示圆圈
  final bool selecting;
  final bool selected;
  final VoidCallback? onSelect;

  /// 普通模式下长按卡片（用于进入多选）
  final VoidCallback? onLongPress;

  static String formatDate(DateTime d) {
    final now = DateTime.now();
    if (d.year == now.year) return '${d.month}月${d.day}日';
    return '${d.year}年${d.month}月${d.day}日';
  }

  @override
  State<VideoCard> createState() => _VideoCardState();
}

class _VideoCardState extends State<VideoCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final video = widget.video;
    final note = video.note.trim();
    final hasNote = note.isNotEmpty;
    final selecting = widget.selecting;

    return Material(
      color: selecting && widget.selected ? AppColors.primarySoft : Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: selecting
            ? (widget.onSelect ?? () {})
            : (hasNote ? () => setState(() => _expanded = !_expanded) : null),
        onLongPress: selecting ? null : widget.onLongPress,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: selecting && widget.selected ? AppColors.primary : AppColors.cardBorder),
          ),
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (widget.showCategory && video.categoryName.isNotEmpty) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: AppColors.primarySoft,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.folder_rounded, size: 12, color: AppColors.primary),
                                const SizedBox(width: 4),
                                ConstrainedBox(
                                  constraints: const BoxConstraints(maxWidth: 150),
                                  child: Text(
                                    video.categoryName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.primary,
                                      height: 1.2,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                        Text(
                          video.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: AppColors.ink,
                            height: 1.35,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppColors.thumb,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                video.platformLabel,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.sub,
                                  height: 1.3,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(Icons.schedule_rounded, size: 12, color: AppColors.hint),
                            const SizedBox(width: 3),
                            Text(
                              '添加于 ${VideoCard.formatDate(video.createdTime)}',
                              style: const TextStyle(fontSize: 12, color: AppColors.sub),
                            ),
                            const Spacer(),
                            if (!selecting)
                              InkWell(
                                onTap: widget.onMore,
                                borderRadius: BorderRadius.circular(8),
                                child: const Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                  child: Text(
                                    '更多',
                                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.sub),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  if (selecting)
                    Padding(
                      padding: const EdgeInsets.only(left: 4, top: 2),
                      child: Icon(
                        widget.selected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                        size: 24,
                        color: widget.selected ? AppColors.primary : AppColors.hint,
                      ),
                    )
                  else
                    _OpenButton(label: video.actionLabel, onTap: widget.onOpen),
                ],
              ),
              if (hasNote) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: AppColors.bg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: AnimatedSize(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOut,
                    alignment: Alignment.topCenter,
                    child: Text(
                      note,
                      maxLines: _expanded ? null : 1,
                      overflow: _expanded ? TextOverflow.visible : TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        height: 1.55,
                        color: AppColors.inkSoft,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 卡片右侧的跳转按钮："去抖音看" / "去B站看" / "打开链接"…
class _OpenButton extends StatelessWidget {
  const _OpenButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.primarySoft,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.play_circle_fill_rounded, size: 30, color: AppColors.primary),
              const SizedBox(height: 3),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 74),
                child: Text(
                  label,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primary,
                    height: 1.2,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
