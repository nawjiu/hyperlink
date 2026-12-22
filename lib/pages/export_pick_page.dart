import 'package:flutter/material.dart';

import '../app_style.dart';
import '../models/category.dart';
import '../models/video_item.dart';
import '../widgets/video_card.dart';

/// 部分导出：两级勾选。
/// 分类前打勾 = 整类导出；展开分类可以只勾其中几条链接；右上角「全选」一键全勾/全不勾。
/// 返回选中的 [VideoItem] 列表（按分类顺序、分类内按原顺序）。
class ExportPickPage extends StatefulWidget {
  const ExportPickPage({
    super.key,
    required this.categories,
    required this.videosByCategory,
  });

  final List<VideoCategory> categories;
  final Map<int, List<VideoItem>> videosByCategory;

  @override
  State<ExportPickPage> createState() => _ExportPickPageState();
}

class _ExportPickPageState extends State<ExportPickPage> {
  final Set<int> _selectedVideoIds = <int>{};
  late final Set<int> _expandedCategoryIds;

  @override
  void initState() {
    super.initState();
    // 默认全部展开，打开就能看到分类下的具体链接
    _expandedCategoryIds = widget.categories.map((c) => c.id).toSet();
  }

  List<VideoItem> _videosOf(int categoryId) =>
      widget.videosByCategory[categoryId] ?? const <VideoItem>[];

  List<int> _allVideoIds() {
    final ids = <int>[];
    for (final c in widget.categories) {
      for (final v in _videosOf(c.id)) {
        if (v.id != null) ids.add(v.id!);
      }
    }
    return ids;
  }

  int _selectedInCategory(int categoryId) =>
      _videosOf(categoryId).where((v) => v.id != null && _selectedVideoIds.contains(v.id)).length;

  bool? _categoryState(int categoryId) {
    final videos = _videosOf(categoryId).where((v) => v.id != null).toList();
    if (videos.isEmpty) return false;
    final selected = _selectedInCategory(categoryId);
    if (selected == 0) return false;
    if (selected == videos.length) return true;
    return null; // 部分选中
  }

  bool get _allSelected {
    final ids = _allVideoIds();
    return ids.isNotEmpty && _selectedVideoIds.length >= ids.length;
  }

  int get _selectedCount => _selectedVideoIds.length;

  int get _selectedCategoryCount =>
      widget.categories.where((c) => _selectedInCategory(c.id) > 0).length;

  void _toggleAll() {
    final ids = _allVideoIds();
    setState(() {
      if (_selectedVideoIds.length >= ids.length) {
        _selectedVideoIds.clear();
      } else {
        _selectedVideoIds
          ..clear()
          ..addAll(ids);
      }
    });
  }

  void _toggleCategory(int categoryId) {
    final ids = _videosOf(categoryId).where((v) => v.id != null).map((v) => v.id!).toList();
    if (ids.isEmpty) return;
    final allSelected = ids.every(_selectedVideoIds.contains);
    setState(() {
      for (final id in ids) {
        if (allSelected) {
          _selectedVideoIds.remove(id);
        } else {
          _selectedVideoIds.add(id);
        }
      }
    });
  }

  void _toggleVideo(VideoItem video) {
    final id = video.id;
    if (id == null) return;
    setState(() {
      if (!_selectedVideoIds.remove(id)) _selectedVideoIds.add(id);
    });
  }

  void _toggleExpanded(int categoryId) {
    setState(() {
      if (!_expandedCategoryIds.remove(categoryId)) _expandedCategoryIds.add(categoryId);
    });
  }

  void _confirm() {
    final picked = <VideoItem>[];
    for (final c in widget.categories) {
      for (final v in _videosOf(c.id)) {
        if (v.id != null && _selectedVideoIds.contains(v.id)) picked.add(v);
      }
    }
    Navigator.of(context).pop(picked);
  }

  Widget _buildVideoRow(VideoItem video) {
    final selected = video.id != null && _selectedVideoIds.contains(video.id);
    return InkWell(
      onTap: () => _toggleVideo(video),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(30, 2, 10, 2),
        child: Row(
          children: [
            Checkbox(
              value: selected,
              activeColor: AppColors.primary,
              onChanged: (_) => _toggleVideo(video),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    video.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, color: AppColors.ink, height: 1.35),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${video.platformLabel} · ${VideoCard.formatDate(video.createdTime)}'
                    '${video.hasNote ? ' · 有备注' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11.5, color: AppColors.sub),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCategoryCard(VideoCategory cat) {
    final videos = _videosOf(cat.id);
    final state = _categoryState(cat.id);
    final expanded = _expandedCategoryIds.contains(cat.id);
    final selectedCount = _selectedInCategory(cat.id);

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: videos.isEmpty ? null : () => _toggleExpanded(cat.id),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(6, 8, 12, 8),
              child: Row(
                children: [
                  Checkbox(
                    value: state,
                    tristate: true,
                    activeColor: AppColors.primary,
                    onChanged: videos.isEmpty ? null : (_) => _toggleCategory(cat.id),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          cat.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: videos.isEmpty ? AppColors.hint : AppColors.ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          videos.isEmpty
                              ? '没有链接'
                              : (selectedCount == 0
                                  ? '共 ${videos.length} 条链接'
                                  : '已选 $selectedCount / ${videos.length} 条链接'),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: selectedCount > 0 ? FontWeight.w600 : FontWeight.normal,
                            color: selectedCount > 0 ? AppColors.primary : AppColors.sub,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (videos.isNotEmpty)
                    Icon(
                      expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                      color: AppColors.hint,
                    ),
                ],
              ),
            ),
          ),
          if (expanded && videos.isNotEmpty) ...[
            const Divider(height: 1, color: AppColors.divider),
            const SizedBox(height: 4),
            for (final video in videos) _buildVideoRow(video),
            const SizedBox(height: 4),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('选择要导出的内容'),
        actions: [
          TextButton(
            onPressed: _allVideoIds().isEmpty ? null : _toggleAll,
            child: Text(
              _allSelected ? '取消全选' : '全选',
              style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 2, 20, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '勾选整个分类就导出这一类；也可以展开分类，只勾其中的某几条链接。右上角可以一键全选。',
                style: TextStyle(fontSize: 13, height: 1.45, color: AppColors.sub),
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              children: [
                for (final cat in widget.categories) ...[
                  _buildCategoryCard(cat),
                  const SizedBox(height: 6),
                ],
              ],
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
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: SizedBox(
              height: 50,
              child: FilledButton(
                onPressed: _selectedCount == 0 ? null : _confirm,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: const Color(0xFFD9D7FB),
                  disabledForegroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
                child: Text(
                  _selectedCount == 0
                      ? '请先勾选要导出的链接'
                      : '导出选中的 $_selectedCount 条链接（$_selectedCategoryCount 个分类）',
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
