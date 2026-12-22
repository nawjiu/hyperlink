import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../app_style.dart';
import '../models/category.dart';
import '../models/video_item.dart';
import '../providers/collection_provider.dart';
import '../services/launcher_service.dart';
import '../widgets/action_tile.dart';
import '../widgets/video_card.dart';
import 'category_videos_page.dart';
import 'data_page.dart';
import 'video_edit_page.dart';

/// 首页：分类列表（进入后选分类看视频）+ 顶部全局搜索
class CategoriesPage extends StatefulWidget {
  const CategoriesPage({super.key});

  @override
  State<CategoriesPage> createState() => _CategoriesPageState();
}

class _CategoriesPageState extends State<CategoriesPage> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  String _keyword = '';
  List<VideoItem> _results = <VideoItem>[];
  bool _searching = false;
  int _searchSeq = 0;

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------ 搜索

  Future<void> _onSearchChanged(String value) async {
    final provider = context.read<CollectionProvider>();
    final kw = value.trim();
    if (kw.isEmpty) {
      _searchSeq++;
      setState(() {
        _keyword = '';
        _results = <VideoItem>[];
        _searching = false;
      });
      return;
    }
    final seq = ++_searchSeq;
    setState(() {
      _keyword = kw;
      _searching = true;
    });
    final rows = await provider.searchAll(kw);
    if (!mounted || seq != _searchSeq) return;
    setState(() {
      _results = rows;
      _searching = false;
    });
  }

  Future<void> _refreshSearch() async {
    final kw = _searchController.text.trim();
    if (kw.isEmpty) return;
    final provider = context.read<CollectionProvider>();
    final rows = await provider.searchAll(kw);
    if (!mounted) return;
    setState(() => _results = rows);
  }

  // ------------------------------------------------------------ 分类操作

  Future<void> _openCategory(VideoCategory category) async {
    _searchFocus.unfocus();
    final provider = context.read<CollectionProvider>();
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => CategoryVideosPage(category: category)),
    );
    if (mounted) provider.reloadCategories();
  }

  Future<void> _openDataPage() async {
    _searchFocus.unfocus();
    final provider = context.read<CollectionProvider>();
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => const DataPage()),
    );
    if (mounted) {
      provider.reloadCategories();
      _refreshSearch();
    }
  }

  /// 新建分类 / 重命名分类 共用一个输入框弹窗
  Future<void> _showCategoryDialog({VideoCategory? editing}) async {
    final controller = TextEditingController(text: editing?.name ?? '');
    String? error;
    final provider = context.read<CollectionProvider>();
    final messenger = ScaffoldMessenger.of(context);

    await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            Future<void> submit() async {
              final name = controller.text.trim();
              if (name.isEmpty) {
                setDialogState(() => error = '给分类起个名字吧');
                return;
              }
              if (provider.categoryNameExists(name, exceptId: editing?.id)) {
                setDialogState(() => error = '已经有同名分类了');
                return;
              }
              if (editing == null) {
                await provider.addCategory(name);
                messenger.showSnackBar(SnackBar(content: Text('已创建分类「$name」')));
              } else {
                await provider.renameCategory(editing.id, name);
                messenger.showSnackBar(const SnackBar(content: Text('已重命名分类')));
              }
              if (dialogContext.mounted) Navigator.pop(dialogContext, true);
            }

            return AlertDialog(
              backgroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              title: Text(
                editing == null ? '新建分类' : '重命名分类',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: AppColors.ink),
              ),
              content: TextField(
                controller: controller,
                autofocus: true,
                maxLength: 12,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => submit(),
                onChanged: (_) {
                  if (error != null) setDialogState(() => error = null);
                },
                style: const TextStyle(fontSize: 15.5, color: AppColors.ink),
                decoration: InputDecoration(
                  hintText: '比如：做菜、教程、想看',
                  hintStyle: const TextStyle(fontSize: 14, color: AppColors.hint),
                  errorText: error,
                  counterText: '',
                  filled: true,
                  fillColor: AppColors.fieldFill,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: AppColors.cardBorder),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: AppColors.cardBorder),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('取消', style: TextStyle(color: AppColors.sub)),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: submit,
                  child: Text(editing == null ? '创建' : '重命名'),
                ),
              ],
            );
          },
        );
      },
    );
    controller.dispose();
  }

  Future<void> _deleteCategory(VideoCategory category) async {
    final provider = context.read<CollectionProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final count = category.videoCount;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          '删除分类「${category.name}」？',
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: AppColors.ink),
        ),
        content: Text(
          count > 0 ? '分类里的 $count 条链接也会一起删掉，删除后找不回来。' : '这个分类里没有链接，删掉不影响任何收藏。',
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
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await provider.deleteCategory(category.id);
    messenger.showSnackBar(SnackBar(content: Text('已删除分类「${category.name}」')));
  }

  Future<void> _showCategoryActions(VideoCategory category) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              const SheetHandle(),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 14, 22, 6),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    category.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: AppColors.ink),
                  ),
                ),
              ),
              ActionTile(
                icon: Icons.drive_file_rename_outline_rounded,
                title: '重命名分类',
                onTap: () {
                  Navigator.pop(sheetContext);
                  _showCategoryDialog(editing: category);
                },
              ),
              ActionTile(
                icon: Icons.delete_outline_rounded,
                title: '删除分类',
                color: AppColors.danger,
                onTap: () {
                  Navigator.pop(sheetContext);
                  _deleteCategory(category);
                },
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  // ------------------------------------------------------------ 搜索结果里的视频操作

  Future<void> _openVideo(VideoItem video) async {
    final messenger = ScaffoldMessenger.of(context);
    final outcome = await LauncherService.openVideo(video);
    if (!mounted) return;
    final message = outcome.message;
    if (message != null) {
      messenger.showSnackBar(SnackBar(content: Text(message), duration: const Duration(seconds: 2)));
    }
  }

  Future<bool?> _confirmDeleteVideo(VideoItem video) {
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('删除这条链接？', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: AppColors.ink)),
        content: Text(
          '删除后「${video.title}」这条记录就找不回了，原平台上的内容不受影响。',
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
            child: const Text('删除'),
          ),
        ],
      ),
    );
  }

  Future<void> _showVideoActions(VideoItem video) async {
    final provider = context.read<CollectionProvider>();
    final messenger = ScaffoldMessenger.of(context);

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              const SheetHandle(),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 14, 22, 6),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    video.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: AppColors.ink),
                  ),
                ),
              ),
              ActionTile(
                icon: Icons.edit_rounded,
                title: '编辑链接',
                onTap: () async {
                  Navigator.pop(sheetContext);
                  final changed = await Navigator.of(context).push<bool>(
                    MaterialPageRoute(builder: (_) => VideoEditPage(video: video)),
                  );
                  if (changed == true && mounted) {
                    _refreshSearch();
                    provider.reloadCategories();
                  }
                },
              ),
              ActionTile(
                icon: Icons.copy_rounded,
                title: '复制原链接',
                onTap: () async {
                  Navigator.pop(sheetContext);
                  await Clipboard.setData(ClipboardData(text: video.rawLink));
                  messenger.showSnackBar(const SnackBar(content: Text('已复制原链接')));
                },
              ),
              ActionTile(
                icon: Icons.delete_outline_rounded,
                title: '删除',
                color: AppColors.danger,
                onTap: () async {
                  Navigator.pop(sheetContext);
                  final confirmed = await _confirmDeleteVideo(video);
                  if (confirmed != true) return;
                  await provider.deleteVideo(video.id!);
                  if (mounted) _refreshSearch();
                  messenger.showSnackBar(SnackBar(content: Text('已删除「${video.title}」')));
                },
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  // ------------------------------------------------------------ 界面

  Widget _buildSearchField() {
    final hasText = _searchController.text.isNotEmpty;
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: TextField(
        controller: _searchController,
        focusNode: _searchFocus,
        onChanged: _onSearchChanged,
        textInputAction: TextInputAction.search,
        style: const TextStyle(fontSize: 15, color: AppColors.ink),
        decoration: InputDecoration(
          hintText: '搜标题或备注，全部链接一起找',
          hintStyle: const TextStyle(fontSize: 15, color: AppColors.hint),
          prefixIcon: const Padding(
            padding: EdgeInsets.only(left: 14, right: 8),
            child: Icon(Icons.search_rounded, color: AppColors.hint, size: 22),
          ),
          prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
          suffixIcon: hasText
              ? IconButton(
                  icon: const Icon(Icons.cancel_rounded, size: 19, color: AppColors.hint),
                  onPressed: () {
                    _searchController.clear();
                    _onSearchChanged('');
                  },
                )
              : null,
          border: InputBorder.none,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(vertical: 15),
        ),
      ),
    );
  }

  Widget _buildSearchResults() {
    if (_searching) {
      return const Center(child: CircularProgressIndicator(color: AppColors.primary));
    }
    if (_results.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(28, 56, 28, 120),
        children: [
          const Center(child: Icon(Icons.search_off_rounded, size: 64, color: Color(0xFFD5D1E4))),
          const SizedBox(height: 14),
          Center(
            child: Text(
              '没找到「$_keyword」相关的链接',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.ink),
            ),
          ),
          const SizedBox(height: 8),
          const Center(
            child: Text(
              '搜索会同时匹配标题和备注；也可以回到分类里添加新的链接',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13.5, height: 1.5, color: AppColors.sub),
            ),
          ),
        ],
      );
    }
    return ListView.separated(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 110),
      itemCount: _results.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final video = _results[index];
        return VideoCard(
          video: video,
          showCategory: true,
          onOpen: () => _openVideo(video),
          onMore: () => _showVideoActions(video),
        );
      },
    );
  }

  Widget _buildCategoryGrid(CollectionProvider provider) {
    if (provider.loading) {
      return const Center(child: CircularProgressIndicator(color: AppColors.primary));
    }
    if (provider.categories.isEmpty) {
      return _EmptyCategoriesView(onCreate: () => _showCategoryDialog());
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 8),
          child: Row(
            children: [
              const Text(
                '我的分类',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppColors.inkSoft),
              ),
              const SizedBox(width: 6),
              Text(
                '${provider.categories.length} 个 · 点分类进入',
                style: const TextStyle(fontSize: 12, color: AppColors.sub),
              ),
            ],
          ),
        ),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 110),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              mainAxisExtent: 126,
            ),
            itemCount: provider.categories.length,
            itemBuilder: (context, index) {
              final category = provider.categories[index];
              final palette = kCategoryPalette[index % kCategoryPalette.length];
              return _CategoryTile(
                category: category,
                palette: palette,
                onTap: () => _openCategory(category),
                onMore: () => _showCategoryActions(category),
              );
            },
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<CollectionProvider>();
    final searching = _keyword.isNotEmpty;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 16, 0),
              child: Row(
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Hyperlink',
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                            height: 1.2,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          '各种链接，按分类收好',
                          style: TextStyle(fontSize: 13, color: AppColors.sub),
                        ),
                      ],
                    ),
                  ),
                  Material(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: _openDataPage,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: AppColors.cardBorder),
                        ),
                        child: const Text(
                          '导入导出',
                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppColors.primary),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: _buildSearchField(),
            ),
            Expanded(
              child: searching ? _buildSearchResults() : _buildCategoryGrid(provider),
            ),
          ],
        ),
      ),
      floatingActionButton: searching
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _showCategoryDialog(),
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              elevation: 2,
              icon: const Icon(Icons.create_new_folder_rounded),
              label: const Text('新建分类', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            ),
    );
  }
}

/// 首页的分类卡片
class _CategoryTile extends StatelessWidget {
  const _CategoryTile({
    required this.category,
    required this.palette,
    required this.onTap,
    required this.onMore,
  });

  final VideoCategory category;
  final ({Color bg, Color fg}) palette;
  final VoidCallback onTap;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: palette.bg,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        onLongPress: onMore,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 6, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.8),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.folder_rounded, color: palette.fg, size: 21),
                  ),
                  const Spacer(),
                  InkWell(
                    onTap: onMore,
                    borderRadius: BorderRadius.circular(16),
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Icon(
                        Icons.more_horiz_rounded,
                        size: 20,
                        color: palette.fg.withValues(alpha: 0.7),
                      ),
                    ),
                  ),
                ],
              ),
              const Spacer(),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  category.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w700,
                    color: palette.fg,
                    height: 1.25,
                  ),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                '${category.videoCount} 条链接',
                style: TextStyle(
                  fontSize: 12,
                  color: palette.fg.withValues(alpha: 0.72),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 一个分类都没有时的引导
class _EmptyCategoriesView extends StatelessWidget {
  const _EmptyCategoriesView({required this.onCreate});

  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(28, 36, 28, 120),
      children: [
        Center(
          child: Container(
            width: 92,
            height: 92,
            decoration: const BoxDecoration(color: AppColors.primarySoft, shape: BoxShape.circle),
            child: const Icon(Icons.video_library_rounded, size: 42, color: AppColors.primary),
          ),
        ),
        const SizedBox(height: 20),
        const Center(
          child: Text('还没有分类', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: AppColors.ink)),
        ),
        const SizedBox(height: 8),
        const Center(
          child: Text('先建一个分类，再把链接收进来', style: TextStyle(fontSize: 14, color: AppColors.sub)),
        ),
        const SizedBox(height: 24),
        const _StepRow(index: '1', text: '新建一个分类，比如「好帖」「做菜」「想买」'),
        const SizedBox(height: 12),
        const _StepRow(index: '2', text: '点进分类，把从各 App 复制的链接粘贴进来'),
        const SizedBox(height: 12),
        const _StepRow(index: '3', text: '以后点卡片看备注，点「去 xx 看」直达对应 App'),
        const SizedBox(height: 28),
        Center(
          child: FilledButton.icon(
            onPressed: onCreate,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            icon: const Icon(Icons.add_rounded),
            label: const Text('新建第一个分类', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          ),
        ),
      ],
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({required this.index, required this.text});

  final String index;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Row(
        children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: const BoxDecoration(color: AppColors.primarySoft, shape: BoxShape.circle),
            child: Text(
              index,
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.primary),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text, style: const TextStyle(fontSize: 14, height: 1.4, color: AppColors.inkSoft)),
          ),
        ],
      ),
    );
  }
}
