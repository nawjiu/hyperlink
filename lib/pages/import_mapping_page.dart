import 'package:flutter/material.dart';

import '../app_style.dart';
import '../models/category.dart';
import '../widgets/action_tile.dart';

/// 备份文件里的一个源分类（名字 + 视频数量）
class ImportSourceCategory {
  const ImportSourceCategory({required this.name, required this.count});

  final String name;
  final int count;
}

/// 导入前的分类映射页：
/// 文件里的每个分类，可以「合并到手机上已有的某个分类」，也可以「按文件里的名字新建一个分类」。
/// 确认后把映射表（源分类名 → 目标分类名）pop 回上一页。
class ImportMappingPage extends StatefulWidget {
  const ImportMappingPage({
    super.key,
    required this.sourceCategories,
    required this.existing,
    required this.isPartial,
  });

  final List<ImportSourceCategory> sourceCategories;
  final List<VideoCategory> existing;

  /// true 时下一步是勾选视频（部分导入）
  final bool isPartial;

  @override
  State<ImportMappingPage> createState() => _ImportMappingPageState();
}

class _ImportMappingPageState extends State<ImportMappingPage> {
  /// 源分类名 → 目标分类名
  final Map<String, String> _target = <String, String>{};

  /// 目标是否为"新建分类"（false 表示合并到现有分类）
  final Set<String> _isNew = <String>{};

  @override
  void initState() {
    super.initState();
    for (final src in widget.sourceCategories) {
      final same = _findExisting(src.name);
      if (same != null) {
        _target[src.name] = same.name;
        _isNew.remove(src.name);
      } else {
        _target[src.name] = src.name.trim();
        _isNew.add(src.name);
      }
    }
  }

  VideoCategory? _findExisting(String name) {
    final key = name.trim().toLowerCase();
    for (final c in widget.existing) {
      if (c.name.trim().toLowerCase() == key) return c;
    }
    return null;
  }

  int get _incomingVideos => widget.sourceCategories.fold<int>(0, (sum, c) => sum + c.count);

  Future<void> _chooseTarget(ImportSourceCategory src) async {
    final sameExisting = _findExisting(src.name);
    final currentTarget = _target[src.name];
    final currentIsNew = _isNew.contains(src.name);

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (sheetContext) {
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(sheetContext).size.height * 0.7),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 10),
                const SheetHandle(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 14, 22, 6),
                  child: Text(
                    '把「${src.name}」导入到',
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: AppColors.ink),
                  ),
                ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.only(bottom: 10),
                    children: [
                      if (sameExisting == null) ...[
                        const Padding(
                          padding: EdgeInsets.fromLTRB(22, 8, 22, 2),
                          child: Text(
                            '按原名新建',
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.sub),
                          ),
                        ),
                        ListTile(
                          leading: Icon(
                            currentIsNew ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
                            color: currentIsNew ? AppColors.primary : AppColors.hint,
                            size: 22,
                          ),
                          title: Text(
                            '新建分类「${src.name}」',
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: AppColors.ink),
                          ),
                          subtitle: const Text(
                            '按文件里的分类名，在手机上新建一个分类',
                            style: TextStyle(fontSize: 12.5, color: AppColors.sub),
                          ),
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 22),
                          onTap: () {
                            setState(() {
                              _target[src.name] = src.name.trim();
                              _isNew.add(src.name);
                            });
                            Navigator.pop(sheetContext);
                          },
                        ),
                      ],
                      Padding(
                        padding: const EdgeInsets.fromLTRB(22, 10, 22, 2),
                        child: Text(
                          widget.existing.isEmpty ? '合并到现有分类（手机上还没有分类）' : '合并到现有分类',
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.sub),
                        ),
                      ),
                      for (final cat in widget.existing)
                        ListTile(
                          leading: Icon(
                            !currentIsNew && currentTarget == cat.name
                                ? Icons.radio_button_checked_rounded
                                : Icons.radio_button_unchecked_rounded,
                            color: !currentIsNew && currentTarget == cat.name ? AppColors.primary : AppColors.hint,
                            size: 22,
                          ),
                          title: Text(
                            cat.name,
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: AppColors.ink),
                          ),
                          subtitle: Text(
                            '已有 ${cat.videoCount} 个视频',
                            style: const TextStyle(fontSize: 12.5, color: AppColors.sub),
                          ),
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 22),
                          onTap: () {
                            setState(() {
                              _target[src.name] = cat.name;
                              _isNew.remove(src.name);
                            });
                            Navigator.pop(sheetContext);
                          },
                        ),
                      if (widget.existing.isEmpty)
                        const Padding(
                          padding: EdgeInsets.fromLTRB(22, 4, 22, 10),
                          child: Text(
                            '手机上还没有任何分类，文件里的分类会按原名新建。',
                            style: TextStyle(fontSize: 12.5, height: 1.5, color: AppColors.sub),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _confirm() {
    Navigator.of(context).pop(Map<String, String>.from(_target));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('导入到哪个分类')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
            child: const Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '文件里的每个分类，可以合并到手机上已有的某个分类，也可以按文件里的名字新建一个分类。点一行就能改。',
                style: TextStyle(fontSize: 13, height: 1.5, color: AppColors.sub),
              ),
            ),
          ),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              itemCount: widget.sourceCategories.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final src = widget.sourceCategories[index];
                final target = _target[src.name] ?? src.name;
                final isNew = _isNew.contains(src.name);

                return Material(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => _chooseTarget(src),
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppColors.cardBorder),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: AppColors.primarySoft,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(Icons.folder_rounded, size: 22, color: AppColors.primary),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${src.name}（${src.count} 个视频）',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.ink,
                                    height: 1.3,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    const Icon(Icons.subdirectory_arrow_right_rounded, size: 14, color: AppColors.sub),
                                    const SizedBox(width: 4),
                                    Flexible(
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: isNew ? AppColors.greenSoft : AppColors.primarySoft,
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          isNew ? '新建分类「$target」' : '合并到「$target」',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: isNew ? AppColors.green : AppColors.primary,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          const Icon(Icons.chevron_right_rounded, color: AppColors.hint),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: AppColors.cardBorder)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Padding(
                  padding: EdgeInsets.only(bottom: 10),
                  child: Text(
                    '导入时自动去重：目标分类里已有「相同标题 + 相同链接」的视频会自动跳过',
                    style: TextStyle(fontSize: 12, height: 1.4, color: AppColors.sub),
                  ),
                ),
                SizedBox(
                  height: 50,
                  child: FilledButton(
                    onPressed: _confirm,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                    ),
                    child: Text(
                      widget.isPartial ? '下一步：勾选要导入的视频' : '开始导入 $_incomingVideos 个视频',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
