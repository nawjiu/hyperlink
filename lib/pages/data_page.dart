import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/recipe.dart';
import '../providers/recipe_provider.dart';
import '../services/backup_service.dart';
import 'import_pick_page.dart';

/// 备份与恢复：导出成 .json 文件分享出去；导入时可选 全部导入 / 部分导入 / 完整覆盖
class DataPage extends StatefulWidget {
  const DataPage({super.key});

  @override
  State<DataPage> createState() => _DataPageState();
}

class _DataPageState extends State<DataPage> {
  bool _busy = false;

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  // ---------------------------------------------------------------- 导出

  Future<void> _export() async {
    if (_busy) return;
    final provider = context.read<RecipeProvider>();
    final messenger = ScaffoldMessenger.of(context);

    setState(() => _busy = true);
    try {
      final recipes = await provider.allRecipes();
      if (recipes.isEmpty) {
        messenger.showSnackBar(const SnackBar(content: Text('还没有菜谱可以导出，先添加几道菜吧')));
        return;
      }

      final json = BackupService.encode(recipes);
      final dir = await getTemporaryDirectory();
      final now = DateTime.now();
      String two(int v) => v.toString().padLeft(2, '0');
      final stamp = '${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}';
      final file = File('${dir.path}/caipuben-backup-$stamp.json');
      await file.writeAsString(json, flush: true);

      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'application/json')],
        subject: '菜谱本备份',
        text: '菜谱本备份，共 ${recipes.length} 条菜谱（用菜谱本 App 导入即可）',
      );
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text('已生成备份文件（${recipes.length} 条菜谱），选个应用发给朋友或存起来吧')),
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

  Future<void> _import() async {
    if (_busy) return;
    final messenger = ScaffoldMessenger.of(context);

    BackupParseResult? parsed;
    setState(() => _busy = true);
    try {
      final picked = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
      if (picked == null || picked.files.isEmpty) return; // 用户取消

      final file = picked.files.first;
      List<int>? bytes = file.bytes;
      if (bytes == null && file.path != null) {
        bytes = await File(file.path!).readAsBytes();
      }
      if (bytes == null) {
        messenger.showSnackBar(const SnackBar(content: Text('读不到这个文件的内容，换一个文件试试')));
        return;
      }
      if (bytes.length > 5 * 1024 * 1024) {
        messenger.showSnackBar(const SnackBar(content: Text('文件太大了，正常的菜谱备份不会超过 5MB')));
        return;
      }

      final result = BackupService.decode(utf8.decode(bytes, allowMalformed: true));
      if (!result.ok) {
        messenger.showSnackBar(SnackBar(content: Text(result.error ?? '文件格式不对')));
        return;
      }
      parsed = result;
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('读取文件失败：$e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }

    if (parsed != null && mounted) {
      await _showImportOptions(parsed);
    }
  }

  Future<void> _showImportOptions(BackupParseResult parsed) async {
    final provider = context.read<RecipeProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final items = parsed.items;
    final totalNow = provider.totalCount;
    final summary = parsed.invalidCount > 0
        ? '文件里共 ${items.length} 条菜谱（另有 ${parsed.invalidCount} 条格式不对，已忽略）'
        : '文件里共 ${items.length} 条菜谱';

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
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(color: const Color(0xFFE0D6D0), borderRadius: BorderRadius.circular(2)),
                  ),
                ),
                const SizedBox(height: 16),
                const Text('选择导入方式', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Color(0xFF2B2320))),
                const SizedBox(height: 6),
                Text(summary, style: const TextStyle(fontSize: 13.5, color: Color(0xFF9A8C85))),
                const SizedBox(height: 16),
                _ImportOptionTile(
                  icon: Icons.playlist_add_check_rounded,
                  color: const Color(0xFFFF5A3C),
                  background: const Color(0xFFFFEDE6),
                  title: '全部导入',
                  subtitle: '把文件里的 ${items.length} 条菜谱加进来，手机里已有的相同菜谱自动跳过',
                  onTap: () async {
                    Navigator.pop(sheetContext);
                    final out = await provider.importMerge(items);
                    messenger.showSnackBar(
                      SnackBar(
                        content: Text(
                          out.skipped > 0 ? '已导入 ${out.imported} 条，跳过 ${out.skipped} 条已有的' : '已导入 ${out.imported} 条菜谱',
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 10),
                _ImportOptionTile(
                  icon: Icons.checklist_rounded,
                  color: const Color(0xFF2E7DD1),
                  background: const Color(0xFFE8F1FC),
                  title: '部分导入',
                  subtitle: '进入列表，自己想导入哪几条就勾哪几条',
                  onTap: () async {
                    Navigator.pop(sheetContext);
                    final existing = await provider.allRecipes();
                    final existingKeys = existing.map((r) => r.dedupeKey).toSet();
                    if (!mounted) return;
                    final selected = await Navigator.of(context).push<List<Recipe>>(
                      MaterialPageRoute(
                        builder: (_) => ImportPickPage(items: items, existingKeys: existingKeys),
                      ),
                    );
                    if (selected == null || selected.isEmpty || !mounted) return;
                    final out = await provider.importMerge(selected);
                    messenger.showSnackBar(SnackBar(content: Text('已导入 ${out.imported} 条菜谱')));
                  },
                ),
                const SizedBox(height: 10),
                _ImportOptionTile(
                  icon: Icons.warning_amber_rounded,
                  color: const Color(0xFFD9482B),
                  background: const Color(0xFFFDEBE6),
                  title: '完整覆盖',
                  subtitle: '清空手机上现有的 $totalNow 条菜谱，只保留文件里的 ${items.length} 条',
                  onTap: () async {
                    Navigator.pop(sheetContext);
                    final confirmed = await _confirmReplace(totalNow, items.length);
                    if (confirmed != true || !mounted) return;
                    final out = await provider.importReplace(items);
                    messenger.showSnackBar(SnackBar(content: Text('已用文件里的 ${out.imported} 条菜谱覆盖完成')));
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<bool?> _confirmReplace(int currentCount, int incomingCount) {
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('确定完整覆盖？', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: Color(0xFF2B2320))),
        content: Text(
          '手机上现有的 $currentCount 条菜谱会全部被删除，换成文件里的 $incomingCount 条。删除后无法恢复，建议先导出一份备份。',
          style: const TextStyle(fontSize: 14, height: 1.5, color: Color(0xFF6B5E58)),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFD9482B), foregroundColor: Colors.white),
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
        border: Border.all(color: const Color(0xFFF3E3DB)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: const Color(0xFFFFEDE6), borderRadius: BorderRadius.circular(12)),
                child: Icon(icon, size: 21, color: const Color(0xFFFF5A3C)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(title, style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: Color(0xFF2B2320))),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(desc, style: const TextStyle(fontSize: 13.5, height: 1.55, color: Color(0xFF8A7B74))),
          const SizedBox(height: 14),
          action,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<RecipeProvider>();
    final total = provider.totalCount;

    return Scaffold(
      appBar: AppBar(title: const Text('备份与恢复')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(color: const Color(0xFFFFF1EA), borderRadius: BorderRadius.circular(16)),
            child: Row(
              children: [
                const Icon(Icons.menu_book_rounded, size: 20, color: Color(0xFFFF5A3C)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '手机上现在共有 $total 条菜谱',
                    style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: Color(0xFF5A3A2E)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _sectionCard(
            icon: Icons.ios_share_rounded,
            title: '导出菜谱',
            desc: total == 0
                ? '还没有菜谱可以导出。先回到首页添加几道菜吧。'
                : '生成一份 .json 备份文件，可以发给朋友、存到网盘，换手机时再导入。',
            action: FilledButton.icon(
              onPressed: (_busy || total == 0) ? null : _export,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFFF5A3C),
                foregroundColor: Colors.white,
                disabledBackgroundColor: const Color(0xFFF6D9D0),
                disabledForegroundColor: Colors.white,
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
              icon: const Icon(Icons.ios_share_rounded, size: 18),
              label: Text(total == 0 ? '还没有可导出的菜谱' : '导出全部 $total 条菜谱'),
            ),
          ),
          const SizedBox(height: 14),
          _sectionCard(
            icon: Icons.download_rounded,
            title: '导入菜谱',
            desc: '选择朋友发来的或之前备份的 .json 文件。导入时可选：全部导入（合并，重复的自动跳过）、部分导入（自己勾选几条）、完整覆盖（清空后只留文件里的）。',
            action: OutlinedButton.icon(
              onPressed: _busy ? null : _import,
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFFF5A3C),
                side: const BorderSide(color: Color(0xFFFFB4A3)),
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
            '说明：备份文件里只有菜名、抖音链接和添加时间，不含视频本身；导入导出全部在本机完成，不会上传任何数据。',
            style: TextStyle(fontSize: 12.5, height: 1.55, color: Color(0xFF9A8C85)),
          ),
        ],
      ),
    );
  }
}

class _ImportOptionTile extends StatelessWidget {
  const _ImportOptionTile({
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
      color: const Color(0xFFFFFBF9),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFF3E3DB)),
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
                    Text(title, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: Color(0xFF2B2320))),
                    const SizedBox(height: 3),
                    Text(subtitle, style: const TextStyle(fontSize: 12.5, height: 1.45, color: Color(0xFF9A8C85))),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              const Icon(Icons.chevron_right_rounded, color: Color(0xFFC9BDB6)),
            ],
          ),
        ),
      ),
    );
  }
}
