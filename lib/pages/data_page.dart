import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../app_style.dart';
import '../models/category.dart';
import '../models/video_item.dart';
import '../providers/collection_provider.dart';
import '../services/backup_service.dart';
import '../widgets/action_tile.dart';
import 'export_pick_page.dart';
import 'import_mapping_page.dart';
import 'import_pick_page.dart';

/// 导入导出：
/// - 导出：全部导出，或进入两级勾选页——可以勾整个分类，也可以展开只勾分类里的某几条链接
/// - 导入：选 .json 后，可选 全部导入 / 部分导入 / 完整覆盖；
///   合并类导入支持把文件里的每个分类「合并到现有分类」或「按原名新建分类」，并且自动去重
class DataPage extends StatefulWidget {
  const DataPage({super.key});

  @override
  State<DataPage> createState() => _DataPageState();
}

class _DataPageState extends State<DataPage> {
  bool _busy = false;

  // ---------------------------------------------------------------- 导出

  Map<String, List<VideoItem>> _groupByCategoryName(
    List<VideoCategory> categories,
    Map<int, List<VideoItem>> videosByCategory,
  ) {
    return <String, List<VideoItem>>{
      for (final c in categories) c.name: videosByCategory[c.id] ?? <VideoItem>[],
    };
  }

  /// 点「导出」先选：全部导出 or 自选分类 / 链接导出
  Future<void> _openExportSheet() async {
    if (_busy) return;
    final provider = context.read<CollectionProvider>();
    final messenger = ScaffoldMessenger.of(context);

    final categories = provider.categories;
    final videosByCategory = await provider.videosGroupedByCategoryId();
    if (!mounted) return;
    final totalVideos = provider.totalVideos;
    if (totalVideos == 0) {
      messenger.showSnackBar(const SnackBar(content: Text('还没有收藏可以导出，先去加几条链接吧')));
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SheetHandle(),
                const SizedBox(height: 16),
                const Text(
                  '导出方式',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.ink),
                ),
                const SizedBox(height: 6),
                Text(
                  '现在共有 ${categories.length} 个分类、$totalVideos 条链接',
                  style: const TextStyle(fontSize: 13.5, color: AppColors.sub),
                ),
                const SizedBox(height: 14),
                _OptionTile(
                  icon: Icons.inventory_2_rounded,
                  color: AppColors.primary,
                  background: AppColors.primarySoft,
                  title: '全部导出',
                  subtitle: '把全部 ${categories.length} 个分类、$totalVideos 条链接打包成一个备份文件',
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _doExport(_groupByCategoryName(categories, videosByCategory));
                  },
                ),
                const SizedBox(height: 10),
                _OptionTile(
                  icon: Icons.checklist_rounded,
                  color: AppColors.info,
                  background: AppColors.infoSoft,
                  title: '自选分类 / 链接导出',
                  subtitle: '勾整个分类，或展开分类只勾其中某几条链接；支持一键全选',
                  onTap: () async {
                    Navigator.pop(sheetContext);
                    await _exportPicked(categories, videosByCategory);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _exportPicked(
    List<VideoCategory> categories,
    Map<int, List<VideoItem>> videosByCategory,
  ) async {
    final picked = await Navigator.of(context).push<List<VideoItem>>(
      MaterialPageRoute(
        builder: (_) => ExportPickPage(categories: categories, videosByCategory: videosByCategory),
      ),
    );
    if (picked == null || picked.isEmpty || !mounted) return;

    // 按分类顺序重新分组，保持和列表一致的顺序
    final grouped = <String, List<VideoItem>>{};
    for (final c in categories) {
      final list = picked.where((v) => v.categoryName == c.name).toList();
      if (list.isNotEmpty) grouped[c.name] = list;
    }
    await _doExport(grouped);
  }

  Future<void> _doExport(Map<String, List<VideoItem>> grouped) async {
    if (_busy) return;
    final messenger = ScaffoldMessenger.of(context);
    final totalVideos = grouped.values.fold<int>(0, (sum, list) => sum + list.length);
    if (totalVideos == 0) {
      messenger.showSnackBar(const SnackBar(content: Text('选中的内容里没有链接')));
      return;
    }

    setState(() => _busy = true);
    try {
      final json = BackupService.encode(grouped);
      final dir = await getTemporaryDirectory();
      final now = DateTime.now();
      String two(int v) => v.toString().padLeft(2, '0');
      final stamp = '${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}';
      final file = File('${dir.path}/hyperlink-backup-$stamp.json');
      await file.writeAsString(json, flush: true);

      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'application/json')],
          subject: 'Hyperlink 备份',
          text: 'Hyperlink 备份：${grouped.length} 个分类，$totalVideos 条链接（用 Hyperlink App 导入即可）',
        ),
      );
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text('已生成备份文件（${grouped.length} 个分类 · $totalVideos 条链接），选个应用发给朋友或存起来吧')),
        );
      }
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(SnackBar(content: Text('导出失败：$e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ---------------------------------------------------------------- 导入

  Future<void> _pickImportFile() async {
    if (_busy) return;
    final messenger = ScaffoldMessenger.of(context);

    BackupData? data;
    setState(() => _busy = true);
    try {
      final PlatformFile? file = await FilePicker.pickFile(type: FileType.any);
      if (file == null) return; // 用户取消

      final bytes = await file.readAsBytes();
      if (bytes.length > 5 * 1024 * 1024) {
        messenger.showSnackBar(const SnackBar(content: Text('文件太大了，正常的备份文件不会超过 5MB')));
        return;
      }

      final result = BackupService.decode(utf8.decode(bytes, allowMalformed: true));
      if (!result.ok) {
        messenger.showSnackBar(SnackBar(content: Text(result.error ?? '文件格式不对')));
        return;
      }
      data = result;
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('读取文件失败：$e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }

    if (data != null && mounted) {
      await _showImportOptions(data);
    }
  }

  Future<void> _showImportOptions(BackupData data) async {
    final provider = context.read<CollectionProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final totalVideos = provider.totalVideos;
    final totalCategories = provider.categories.length;
    final summary = data.invalidCount > 0
        ? '文件里共 ${data.videoCount} 条链接、${data.categoryCount} 个分类（另有 ${data.invalidCount} 条格式不对，已忽略）'
        : '文件里共 ${data.videoCount} 条链接、${data.categoryCount} 个分类';

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (sheetContext) {
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SheetHandle(),
                const SizedBox(height: 16),
                const Text(
                  '选择导入方式',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.ink),
                ),
                const SizedBox(height: 6),
                Text(summary, style: const TextStyle(fontSize: 13.5, color: AppColors.sub)),
                const SizedBox(height: 14),
                _OptionTile(
                  icon: Icons.playlist_add_check_rounded,
                  color: AppColors.primary,
                  background: AppColors.primarySoft,
                  title: '全部导入',
                  subtitle: '导入文件里的全部链接。下一步可选每个分类合并到哪、或按原名新建；重复的自动跳过',
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _startImport(data, partial: false);
                  },
                ),
                const SizedBox(height: 10),
                _OptionTile(
                  icon: Icons.checklist_rounded,
                  color: AppColors.info,
                  background: AppColors.infoSoft,
                  title: '部分导入',
                  subtitle: '先选每个分类导入到哪，再勾选要导入的链接（可整类勾，也可只勾几条）；重复的自动跳过',
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _startImport(data, partial: true);
                  },
                ),
                const SizedBox(height: 10),
                _OptionTile(
                  icon: Icons.warning_amber_rounded,
                  color: AppColors.danger,
                  background: AppColors.dangerSoft,
                  title: '完整覆盖',
                  subtitle: '清空现有的 $totalCategories 个分类、$totalVideos 条链接，完全按文件里的分类和内容替换',
                  onTap: () async {
                    Navigator.pop(sheetContext);
                    final confirmed = await _confirmReplace(totalCategories, totalVideos, data);
                    if (confirmed != true || !mounted) return;
                    final out = await provider.importReplace(data.drafts);
                    messenger.showSnackBar(
                      SnackBar(content: Text('已用文件里的 ${out.importedVideos} 条链接（${out.addedCategories} 个分类）覆盖完成')),
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// 合并类导入：先选分类映射，部分导入再进两级勾选页，然后统一交给 provider 去重入库
  Future<void> _startImport(BackupData data, {required bool partial}) async {
    final provider = context.read<CollectionProvider>();
    final messenger = ScaffoldMessenger.of(context);

    // 按文件里的顺序归并出源分类
    final sourceCategories = <ImportSourceCategory>[];
    final indexByName = <String, int>{};
    for (final draft in data.drafts) {
      final name = draft.categoryName.trim().isEmpty ? '未分类' : draft.categoryName.trim();
      final key = name.toLowerCase();
      final idx = indexByName[key];
      if (idx == null) {
        indexByName[key] = sourceCategories.length;
        sourceCategories.add(ImportSourceCategory(name: name, count: 1));
      } else {
        final old = sourceCategories[idx];
        sourceCategories[idx] = ImportSourceCategory(name: old.name, count: old.count + 1);
      }
    }

    final mapping = await Navigator.of(context).push<Map<String, String>>(
      MaterialPageRoute(
        builder: (_) => ImportMappingPage(
          sourceCategories: sourceCategories,
          existing: provider.categories,
          isPartial: partial,
        ),
      ),
    );
    if (mapping == null || !mounted) return;

    final drafts = data.drafts.map((d) => _remapDraft(d, mapping)).toList();

    if (!partial) {
      final out = await provider.importMerge(drafts);
      messenger.showSnackBar(SnackBar(content: Text(_mergeMessage(out))));
      return;
    }

    final existing = await provider.allVideos();
    final existingKeys = existing.map((v) => v.dedupeKey).toSet();
    if (!mounted) return;

    final selected = await Navigator.of(context).push<List<VideoDraft>>(
      MaterialPageRoute(
        builder: (_) => ImportPickPage(drafts: drafts, existingKeys: existingKeys),
      ),
    );
    if (selected == null || selected.isEmpty || !mounted) return;

    final out = await provider.importMerge(selected);
    messenger.showSnackBar(SnackBar(content: Text(_mergeMessage(out))));
  }

  /// 按映射表把每条收藏的分类名改写成目标分类名（映射表：源分类名 → 目标分类名）
  VideoDraft _remapDraft(VideoDraft d, Map<String, String> mapping) {
    final target = mapping[d.categoryName] ?? mapping[d.categoryName.trim()];
    if (target == null || target == d.categoryName) return d;
    return VideoDraft(
      categoryName: target,
      title: d.title,
      note: d.note,
      platform: d.platform,
      videoId: d.videoId,
      appId: d.appId,
      appLink: d.appLink,
      appPackage: d.appPackage,
      appLabel: d.appLabel,
      rawLink: d.rawLink,
      resolvedUrl: d.resolvedUrl,
      createdAt: d.createdAt,
    );
  }

  String _mergeMessage(ImportOutcome out) {
    final buffer = StringBuffer('已导入 ${out.importedVideos} 条链接');
    if (out.skippedVideos > 0) buffer.write('，跳过 ${out.skippedVideos} 条重复的');
    if (out.addedCategories > 0) buffer.write('，新建 ${out.addedCategories} 个分类');
    return buffer.toString();
  }

  Future<bool?> _confirmReplace(int currentCategories, int currentVideos, BackupData data) {
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('确定完整覆盖？', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: AppColors.ink)),
        content: Text(
          '手机上的 $currentCategories 个分类、$currentVideos 条链接会被全部删除，换成文件里的 ${data.categoryCount} 个分类、${data.videoCount} 条链接。删除后无法恢复，建议先导出一份备份。',
          style: const TextStyle(fontSize: 14, height: 1.5, color: AppColors.inkSoft),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消', style: TextStyle(color: AppColors.sub)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('覆盖并替换'),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- 界面

  Widget _sectionCard({
    required IconData icon,
    required String title,
    required String desc,
    required Widget action,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(12)),
                child: Icon(icon, size: 21, color: AppColors.primary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(title, style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: AppColors.ink)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(desc, style: const TextStyle(fontSize: 13.5, height: 1.55, color: AppColors.sub)),
          const SizedBox(height: 14),
          action,
        ],
      ),
    );
  }

  Widget _statBox(String value, String label) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
        child: Column(
          children: [
            Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: AppColors.primary, height: 1.2)),
            const SizedBox(height: 3),
            Text(label, style: const TextStyle(fontSize: 12.5, color: AppColors.sub)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<CollectionProvider>();
    final totalVideos = provider.totalVideos;
    final totalCategories = provider.categories.length;

    return Scaffold(
      appBar: AppBar(title: const Text('导入导出')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Row(
            children: [
              _statBox('$totalCategories', '个分类'),
              const SizedBox(width: 12),
              _statBox('$totalVideos', '条链接'),
            ],
          ),
          const SizedBox(height: 14),
          _sectionCard(
            icon: Icons.ios_share_rounded,
            title: '导出备份',
            desc: totalVideos == 0
                ? '还没有收藏可以导出。先回到首页添加分类和链接吧。'
                : '生成一份 .json 备份文件，可以发给朋友、存到网盘，换手机时再导入。可以全部导出，也可以自己挑：勾整个分类，或展开分类只勾其中几条链接。',
            action: FilledButton.icon(
              onPressed: (_busy || totalVideos == 0) ? null : _openExportSheet,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                disabledBackgroundColor: const Color(0xFFD9D7FB),
                disabledForegroundColor: Colors.white,
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
              icon: const Icon(Icons.ios_share_rounded, size: 18),
              label: Text(totalVideos == 0 ? '还没有可导出的链接' : '选择全部或部分内容导出'),
            ),
          ),
          const SizedBox(height: 14),
          _sectionCard(
            icon: Icons.download_rounded,
            title: '导入备份',
            desc: '选择朋友发来的或之前备份的 .json 文件（旧版「菜谱本」「片单」的备份也能导入）。\n· 全部导入 / 部分导入：先选每个分类合并到现有分类还是按原名新建分类；部分导入还会进入勾选页，可以整类勾选、展开只勾几条，或一键全选；同分类下「标题 + 链接」相同的自动跳过\n· 完整覆盖：清空现有数据，完全按文件里的分类和内容替换',
            action: OutlinedButton.icon(
              onPressed: _busy ? null : _pickImportFile,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.primary,
                side: const BorderSide(color: Color(0xFFC9C5FB)),
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
              icon: const Icon(Icons.folder_open_rounded, size: 18),
              label: const Text('选择备份文件并导入'),
            ),
          ),
          const SizedBox(height: 18),
          const Text(
            '说明：备份文件里只有分类名、标题、备注和链接，不含内容本身；导入导出全部在本机完成，不会上传任何数据。',
            style: TextStyle(fontSize: 12.5, height: 1.55, color: AppColors.sub),
          ),
        ],
      ),
    );
  }
}

class _OptionTile extends StatelessWidget {
  const _OptionTile({
    required this.icon,
    required this.color,
    required this.background,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final Color background;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFFFCFBFF),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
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
                decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(12)),
                child: Icon(icon, size: 22, color: color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: AppColors.ink)),
                    const SizedBox(height: 3),
                    Text(subtitle, style: const TextStyle(fontSize: 12.5, height: 1.45, color: AppColors.sub)),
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
  }
}
