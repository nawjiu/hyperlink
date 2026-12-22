import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/recipe.dart';
import '../providers/recipe_provider.dart';
import '../services/launcher_service.dart';
import '../widgets/recipe_card.dart';
import 'data_page.dart';
import 'recipe_edit_page.dart';

/// 首页：搜索框 + 菜谱列表 + 空状态引导
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  /// 打开添加页；保存成功回来后清空搜索词，保证新菜谱出现在列表最上面
  Future<void> _openAddPage({String? initialName}) async {
    _searchFocus.unfocus();
    final provider = context.read<RecipeProvider>();
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => RecipeEditPage(initialName: initialName)),
    );
    if (saved == true && mounted) {
      _searchController.clear();
      provider.setKeyword('');
      provider.reload(); // setKeyword 词没变时不会刷新，这里强制刷一次
    }
  }

  Future<void> _openEditPage(Recipe recipe, {bool focusName = false, bool focusLink = false}) async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => RecipeEditPage(
          recipe: recipe,
          focusName: focusName,
          focusLink: focusLink,
        ),
      ),
    );
  }

  Future<void> _openDataPage() async {
    _searchFocus.unfocus();
    final provider = context.read<RecipeProvider>();
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => const DataPage()),
    );
    if (mounted) {
      provider.reload();
    }
  }

  /// 点击卡片：直接跳抖音视频，失败或降级时给提示
  Future<void> _openRecipe(Recipe recipe) async {
    final messenger = ScaffoldMessenger.of(context);
    final outcome = await LauncherService.openRecipe(recipe);
    if (!mounted) return;
    final message = outcome.message;
    if (message != null) {
      messenger.showSnackBar(SnackBar(content: Text(message), duration: const Duration(seconds: 2)));
    }
  }

  Future<bool?> _confirmDelete(Recipe recipe) {
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('删除这条菜谱？', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: Color(0xFF2B2320))),
        content: Text(
          '删除后「${recipe.name}」这条记录就找不回了，抖音里的视频不受影响。',
          style: const TextStyle(fontSize: 14, height: 1.5, color: Color(0xFF6B5E58)),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFD9482B), foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
  }

  /// 长按 / 点 ⋯ 弹出的底部操作菜单
  Future<void> _showActions(Recipe recipe) async {
    final provider = context.read<RecipeProvider>();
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
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: const Color(0xFFE0D6D0), borderRadius: BorderRadius.circular(2)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 14, 22, 6),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    recipe.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: Color(0xFF2B2320)),
                  ),
                ),
              ),
              _ActionTile(
                icon: Icons.edit_rounded,
                title: '修改菜名',
                onTap: () {
                  Navigator.pop(sheetContext);
                  _openEditPage(recipe, focusName: true);
                },
              ),
              _ActionTile(
                icon: Icons.link_rounded,
                title: '更换链接',
                onTap: () {
                  Navigator.pop(sheetContext);
                  _openEditPage(recipe, focusLink: true);
                },
              ),
              _ActionTile(
                icon: Icons.copy_rounded,
                title: '复制原链接',
                onTap: () async {
                  Navigator.pop(sheetContext);
                  await Clipboard.setData(ClipboardData(text: recipe.rawLink));
                  messenger.showSnackBar(const SnackBar(content: Text('已复制原链接')));
                },
              ),
              _ActionTile(
                icon: Icons.delete_outline_rounded,
                title: '删除',
                color: const Color(0xFFD9482B),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  final confirmed = await _confirmDelete(recipe);
                  if (confirmed == true) {
                    await provider.remove(recipe.id!);
                    messenger.showSnackBar(SnackBar(content: Text('已删除「${recipe.name}」')));
                  }
                },
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSearchField() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFF3E3DB)),
      ),
      child: TextField(
        controller: _searchController,
        focusNode: _searchFocus,
        onChanged: (value) => context.read<RecipeProvider>().setKeyword(value),
        textInputAction: TextInputAction.search,
        style: const TextStyle(fontSize: 15, color: Color(0xFF2B2320)),
        decoration: InputDecoration(
          hintText: '搜菜名，比如：可乐鸡翅',
          hintStyle: const TextStyle(fontSize: 15, color: Color(0xFFB5A8A1)),
          prefixIcon: const Padding(
            padding: EdgeInsets.only(left: 14, right: 8),
            child: Icon(Icons.search_rounded, color: Color(0xFFB5A8A1), size: 22),
          ),
          prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
          suffixIcon: _searchController.text.isEmpty
              ? null
              : IconButton(
                  icon: const Icon(Icons.cancel_rounded, size: 19, color: Color(0xFFC9BDB6)),
                  onPressed: () {
                    _searchController.clear();
                    context.read<RecipeProvider>().setKeyword('');
                    setState(() {});
                  },
                ),
          border: InputBorder.none,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(vertical: 15),
        ),
      ),
    );
  }

  Widget _buildBody(RecipeProvider provider, String keyword) {
    if (provider.loading) {
      return const Center(child: CircularProgressIndicator(color: Color(0xFFFF5A3C)));
    }
    if (provider.recipes.isEmpty) {
      if (keyword.isEmpty) {
        return _EmptyLibraryView(onAdd: () => _openAddPage());
      }
      return _NoResultView(
        keyword: keyword,
        onAdd: () => _openAddPage(initialName: keyword),
      );
    }
    return ListView.separated(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 110),
      itemCount: provider.recipes.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final recipe = provider.recipes[index];
        return RecipeCard(
          recipe: recipe,
          onTap: () => _openRecipe(recipe),
          onMore: () => _showActions(recipe),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<RecipeProvider>();
    final keyword = provider.keyword.trim();

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 8, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '菜谱本',
                          style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: Color(0xFF2B2320), height: 1.2),
                        ),
                        SizedBox(height: 4),
                        Text(
                          '抖音里看到的菜，存下来搜得到',
                          style: TextStyle(fontSize: 13, color: Color(0xFF9A8C85)),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: _openDataPage,
                    tooltip: '备份与恢复',
                    icon: const Icon(Icons.import_export_rounded, color: Color(0xFF8A7B74)),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: _buildSearchField(),
            ),
            Expanded(child: _buildBody(provider, keyword)),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openAddPage(),
        backgroundColor: const Color(0xFFFF5A3C),
        foregroundColor: Colors.white,
        elevation: 2,
        icon: const Icon(Icons.add_rounded),
        label: const Text('添加菜谱', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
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
    final c = color ?? const Color(0xFF2B2320);
    return ListTile(
      leading: Icon(icon, color: c, size: 22),
      title: Text(title, style: TextStyle(fontSize: 15, color: c, fontWeight: FontWeight.w500)),
      onTap: onTap,
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 22),
    );
  }
}

/// 空状态：一条菜谱都没有时的三步引导
class _EmptyLibraryView extends StatelessWidget {
  const _EmptyLibraryView({required this.onAdd});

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
            decoration: const BoxDecoration(color: Color(0xFFFFEDE6), shape: BoxShape.circle),
            child: const Icon(Icons.menu_book_rounded, size: 42, color: Color(0xFFFF5A3C)),
          ),
        ),
        const SizedBox(height: 20),
        const Center(
          child: Text('还没有菜谱', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: Color(0xFF2B2320))),
        ),
        const SizedBox(height: 8),
        const Center(
          child: Text('把抖音里想学的菜，三步存进来', style: TextStyle(fontSize: 14, color: Color(0xFF9A8C85))),
        ),
        const SizedBox(height: 26),
        const _StepRow(index: '1', text: '在抖音点「分享」→「复制链接」'),
        const SizedBox(height: 12),
        const _StepRow(index: '2', text: '回到这里点「添加菜谱」，粘贴并起个好记的菜名'),
        const SizedBox(height: 12),
        const _StepRow(index: '3', text: '以后搜菜名，点开就能看视频'),
        const SizedBox(height: 30),
        Center(
          child: FilledButton.icon(
            onPressed: onAdd,
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFFF5A3C),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            icon: const Icon(Icons.add_rounded),
            label: const Text('添加第一个菜谱', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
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
        border: Border.all(color: const Color(0xFFF3E3DB)),
      ),
      child: Row(
        children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: const BoxDecoration(color: Color(0xFFFFEDE6), shape: BoxShape.circle),
            child: Text(index, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFFFF5A3C))),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 14, height: 1.4, color: Color(0xFF3F3531)))),
        ],
      ),
    );
  }
}

/// 搜索没结果：引导把当前关键词直接拿去添加
class _NoResultView extends StatelessWidget {
  const _NoResultView({required this.keyword, required this.onAdd});

  final String keyword;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(28, 60, 28, 120),
      children: [
        const Center(child: Icon(Icons.search_off_rounded, size: 64, color: Color(0xFFD8CCC6))),
        const SizedBox(height: 16),
        Center(
          child: Text(
            '没找到「$keyword」相关的菜谱',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Color(0xFF2B2320)),
          ),
        ),
        const SizedBox(height: 8),
        const Center(
          child: Text('可以把这道菜添加进来，菜名已经帮你填好了', style: TextStyle(fontSize: 13.5, color: Color(0xFF9A8C85))),
        ),
        const SizedBox(height: 24),
        Center(
          child: FilledButton.icon(
            onPressed: onAdd,
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFFF5A3C),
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
