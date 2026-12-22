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
import 'video_edit_page.dart';

/// 某个分类下的视频列表：搜索、添加、编辑、删除、点卡片展开备注、点「去 xx 看」跳转
class CategoryVideosPage extends StatefulWidget {
  const CategoryVideosPage({super.key, required this.category});

  final VideoCategory category;

  @override
  State<CategoryVideosPage> createState() => _CategoryVideosPageState();
}

class _CategoryVideosPageState extends State<CategoryVideosPage> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  late int _categoryId;
  late String _categoryName;
  List<VideoItem> _videos = <VideoItem>[];
  bool _loading = true;
  String _keyword = '';
  int _loadSeq = 0;

  // 多选状态：长按卡片进入，可勾选多条一起删除
  bool _selecting = false;
  final Set<int> _selectedIds = <int>{};

  @override
  void initState() {
    super.initState();
    _categoryId = widget.category.id;
    _categoryName = widget.category.name;
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final seq = ++_loadSeq;
    final provider = context.read<CollectionProvider>();
    try {
      final rows = await provider.videosOf(_categoryId, keyword: _keyword);
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _videos = rows;
        _loading = false;
        if (_selectedIds.isNotEmpty) {
          final alive = rows.where((v) => v.id != null).map((v) => v.id!).toSet();
          _selectedIds.removeWhere((id) => !alive.contains(id));
        }
      });
    } catch (_) {
      if (!mounted || seq != _loadSeq) return;
      setState(() => _loading = false);
    }
  }

  void _onSearchChanged(String value) {
    _keyword = value.trim();
    _load();
  }

  // ------------------------------------------------------------ 视频操作

  Future<void> _openAdd({String? initialTitle}) async {
    _searchFocus.unfocus();
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => VideoEditPage(
          initialCategoryId: _categoryId,
          initialCategoryName: _categoryName,
          initialTitle: initialTitle,
        ),
      ),
    );
    if (saved != true || !mounted) return;
    // 新增后清空搜索词，保证刚加的视频能显示出来
    if (_searchController.text.isNotEmpty) {
      _searchController.clear();
      _keyword = '';
      setState(() {});
    }
    _load();
  }

  Future<void> _openEdit(VideoItem video) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => VideoEditPage(video: video)),
    );
    if (changed == true && mounted) _load();
  }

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
                onTap: () {
                  Navigator.pop(sheetContext);
                  _openEdit(video);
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
                  if (!mounted) return;
                  _load();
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

  // ------------------------------------------------------------ 分类操作

  Future<void> _renameCategory() async {
    final controller = TextEditingController(text: _categoryName);
    String? error;
    final provider = context.read<CollectionProvider>();
    final messenger = ScaffoldMessenger.of(context);

    final newName = await showDialog<String>(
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
              if (provider.categoryNameExists(name, exceptId: _categoryId)) {
                setDialogState(() => error = '已经有同名分类了');
                return;
              }
              if (name == _categoryName) {
                Navigator.pop(dialogContext, null);
                return;
              }
              await provider.renameCategory(_categoryId, name);
              if (dialogContext.mounted) Navigator.pop(dialogContext, name);
            }

            return AlertDialog(
              backgroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              title: const Text('重命名分类', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: AppColors.ink)),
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
                  hintText: '分类名称',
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
                  onPressed: () => Navigator.pop(dialogContext, null),
                  child: const Text('取消', style: TextStyle(color: AppColors.sub)),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: submit,
                  child: const Text('重命名'),
                ),
              ],
            );
          },
        );
      },
    );
    controller.dispose();
    if (newName != null && mounted) {
      setState(() => _categoryName = newName);
      messenger.showSnackBar(const SnackBar(content: Text('已重命名分类')));
    }
  }

  Future<void> _deleteCategory() async {
    final provider = context.read<CollectionProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final fresh = provider.categoryById(_categoryId);
    final count = fresh?.videoCount ?? _videos.length;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          '删除分类「$_categoryName」？',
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

    final name = _categoryName;
    await provider.deleteCategory(_categoryId);
    if (!mounted) return;
    Navigator.of(context).pop();
    messenger.showSnackBar(SnackBar(content: Text('已删除分类「$name」')));
  }

  // ------------------------------------------------------------ 多选

  void _enterSelection(VideoItem video) {
    final id = video.id;
    if (id == null) return;
    setState(() {
      _selecting = true;
      _selectedIds.add(id);
    });
  }

  void _toggleSelection(VideoItem video) {
    final id = video.id;
    if (id == null) return;
    setState(() {
      if (!_selectedIds.add(id)) _selectedIds.remove(id);
    });
  }

  void _exitSelection() {
    setState(() {
      _selecting = false;
      _selectedIds.clear();
    });
  }

  void _toggleSelectAll() {
    setState(() {
      final all = _videos.where((v) => v.id != null).map((v) => v.id!).toList();
      if (all.isNotEmpty && _selectedIds.length == all.length) {
        _selectedIds.clear();
      } else {
        _selectedIds.addAll(all);
      }
    });
  }

  Future<void> _deleteSelected() async {
    final ids = _selectedIds.toList();
    if (ids.isEmpty) return;
    final provider = context.read<CollectionProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          '删除选中的 ${ids.length} 条链接？',
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: AppColors.ink),
        ),
        content: const Text(
          '删除后这些记录就找不回了，原平台上的内容不受影响。',
          style: TextStyle(fontSize: 14, height: 1.5, color: AppColors.inkSoft),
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
    for (final id in ids) {
      await provider.deleteVideo(id);
    }
    if (!mounted) return;
    setState(() {
      _selecting = false;
      _selectedIds.clear();
    });
    _load();
    messenger.showSnackBar(SnackBar(content: Text('已删除 ${ids.length} 条链接')));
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
          hintText: '在「$_categoryName」里搜标题或备注',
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
                    setState(() {});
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

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(color: AppColors.primary));
    }
    if (_videos.isEmpty) {
      if (_keyword.isEmpty) {
        return _EmptyCategoryView(categoryName: _categoryName, onAdd: () => _openAdd());
      }
      return _NoResultView(keyword: _keyword, onAdd: () => _openAdd(initialTitle: _keyword));
    }
    return ListView.separated(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 110),
      itemCount: _videos.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final video = _videos[index];
        return VideoCard(
          video: video,
          selecting: _selecting,
          selected: video.id != null && _selectedIds.contains(video.id),
          onSelect: () => _toggleSelection(video),
          onLongPress: () => _enterSelection(video),
          onOpen: () => _openVideo(video),
          onMore: () => _showVideoActions(video),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final allCount = _videos.where((v) => v.id != null).length;
    final allSelected = allCount > 0 && _selectedIds.length == allCount;

    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _selecting) _exitSelection();
      },
      child: Scaffold(
        appBar: _selecting
            ? AppBar(
                leading: IconButton(
                  icon: const Icon(Icons.close_rounded),
                  tooltip: '退出多选',
                  onPressed: _exitSelection,
                ),
                title: Text('已选择 ${_selectedIds.length} 项'),
                actions: [
                  TextButton(
                    onPressed: allCount == 0 ? null : _toggleSelectAll,
                    child: Text(
                      allSelected ? '取消全选' : '全选',
                      style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              )
            : AppBar(
                title: Text(_categoryName, overflow: TextOverflow.ellipsis),
                actions: [
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.more_vert_rounded, color: AppColors.inkSoft),
                    tooltip: '分类操作',
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    color: Colors.white,
                    onSelected: (value) {
                      if (value == 'rename') {
                        _renameCategory();
                      } else if (value == 'delete') {
                        _deleteCategory();
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem<String>(
                        value: 'rename',
                        child: Text('重命名分类', style: TextStyle(fontSize: 14.5, color: AppColors.ink)),
                      ),
                      PopupMenuItem<String>(
                        value: 'delete',
                        child: Text('删除分类', style: TextStyle(fontSize: 14.5, color: AppColors.danger)),
                      ),
                    ],
                  ),
                ],
              ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: _buildSearchField(),
            ),
            Expanded(child: _buildBody()),
          ],
        ),
        floatingActionButton: _keyword.isEmpty && !_selecting
            ? FloatingActionButton.extended(
                onPressed: () => _openAdd(),
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                elevation: 2,
                icon: const Icon(Icons.add_rounded),
                label: const Text('添加链接', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              )
            : null,
        bottomNavigationBar: _selecting
            ? SafeArea(
                child: Container(
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    border: Border(top: BorderSide(color: AppColors.cardBorder)),
                  ),
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                  child: SizedBox(
                    height: 46,
                    child: FilledButton.icon(
                      onPressed: _selectedIds.isEmpty ? null : _deleteSelected,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.danger,
                        foregroundColor: Colors.white,
                        disabledBackgroundColor: const Color(0xFFE9C4BC),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                      ),
                      icon: const Icon(Icons.delete_outline_rounded, size: 19),
                      label: Text(_selectedIds.isEmpty ? '删除选中的链接' : '删除选中的 ${_selectedIds.length} 条链接'),
                    ),
                  ),
                ),
              )
            : null,
      ),
    );
  }
}

/// 分类里一个视频都没有时的引导
class _EmptyCategoryView extends StatelessWidget {
  const _EmptyCategoryView({required this.categoryName, required this.onAdd});

  final String categoryName;
  final VoidCallback onAdd;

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
            child: const Icon(Icons.bookmark_add_rounded, size: 42, color: AppColors.primary),
          ),
        ),
        const SizedBox(height: 20),
        Center(
          child: Text(
            '「$categoryName」里还没有链接',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: AppColors.ink),
          ),
        ),
        const SizedBox(height: 8),
        const Center(
          child: Text('在任意 App 里点分享 → 复制链接，回来粘贴就行', style: TextStyle(fontSize: 14, color: AppColors.sub)),
        ),
        const SizedBox(height: 24),
        const _StepRow(index: '1', text: '抖音、B站、小红书、知乎、微博、快手、YouTube 的分享文字都认，任何网页、帖子地址也能贴'),
        const SizedBox(height: 12),
        const _StepRow(index: '2', text: '填一个自己记得住的标题，备注选填（关键步骤、为什么收藏…）'),
        const SizedBox(height: 12),
        const _StepRow(index: '3', text: '以后点卡片看备注，点「去 xx 看」直接跳到对应 App 里的原内容'),
        const SizedBox(height: 28),
        Center(
          child: FilledButton.icon(
            onPressed: onAdd,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            icon: const Icon(Icons.add_rounded),
            label: const Text('添加第一个链接', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          ),
        ),
      ],
    );
  }
}

/// 搜索没结果：把关键词直接预填成标题去添加
class _NoResultView extends StatelessWidget {
  const _NoResultView({required this.keyword, required this.onAdd});

  final String keyword;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(28, 60, 28, 120),
      children: [
        const Center(child: Icon(Icons.search_off_rounded, size: 64, color: Color(0xFFD5D1E4))),
        const SizedBox(height: 16),
        Center(
          child: Text(
            '没找到「$keyword」相关的链接',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.ink),
          ),
        ),
        const SizedBox(height: 8),
        const Center(
          child: Text('可以把它添加进来，标题已经帮你填好了', style: TextStyle(fontSize: 13.5, color: AppColors.sub)),
        ),
        const SizedBox(height: 24),
        Center(
          child: FilledButton.icon(
            onPressed: onAdd,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 13),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            icon: const Icon(Icons.add_rounded, size: 20),
            label: const Text('把它添加进来', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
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
