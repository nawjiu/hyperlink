import 'package:flutter/material.dart';

import '../app_style.dart';
import '../models/video_item.dart';
import '../widgets/video_card.dart';

/// 「部分导入」的勾选页：两级勾选。
/// 传入的 drafts 已经按"目标分类"改写过 categoryName；existingKeys 是手机里现有收藏的 dedupeKey。
/// - 目标分类前打勾 = 勾选该分类下所有可导入的条目
/// - 展开分类可以只勾其中几条；右上角「全选」一键全勾/全不勾
/// - 目标分类里已存在的（同标题同链接）灰掉并标「已存在」，会被自动跳过
class ImportPickPage extends StatefulWidget {
  const ImportPickPage({
    super.key,
    required this.drafts,
    required this.existingKeys,
  });

  final List<VideoDraft> drafts;
  final Set<String> existingKeys;

  @override
  State<ImportPickPage> createState() => _ImportPickPageState();
}

class _ImportPickPageState extends State<ImportPickPage> {
  /// 已勾选的 drafts 下标
  final Set<int> _selected = <int>{};
  final Set<String> _expandedGroups = <String>{};

  late final Map<String, List<int>> _groups;
  late final List<String> _groupNames;
  late final List<bool> _existingFlags;

  @override
  void initState() {
    super.initState();
    final groups = <String, List<int>>{};
    for (var i = 0; i < widget.drafts.length; i++) {
      final name = widget.drafts[i].categoryName.trim().isEmpty ? '未分类' : widget.drafts[i].categoryName.trim();
      groups.putIfAbsent(name, () => <int>[]).add(i);
    }
    _groups = groups;
    _groupNames = groups.keys.toList();
    _expandedGroups.addAll(_groupNames); // 默认展开
    _existingFlags = [for (final d in widget.drafts) widget.existingKeys.contains(d.dedupeKey)];
  }

  bool _isExisting(int index) => _existingFlags[index];

  int get _selectableCount => _existingFlags.where((e) => !e).length;

  bool get _allSelected => _selectableCount > 0 && _selected.length == _selectableCount;

  int _selectableInGroup(String name) => _groups[name]!.where((i) => !_isExisting(i)).length;

  int _selectedInGroup(String name) => _groups[name]!.where((i) => _selected.contains(i)).length;

  bool? _groupState(String name) {
    final selectable = _selectableInGroup(name);
    if (selectable == 0) return false;
    final selected = _selectedInGroup(name);
    if (selected == 0) return false;
    if (selected == selectable) return true;
    return null;
  }

  void _toggleAll() {
    setState(() {
      if (_allSelected) {
        _selected.clear();
      } else {
        _selected
          ..clear()
          ..addAll([
            for (var i = 0; i < widget.drafts.length; i++)
              if (!_isExisting(i)) i,
          ]);
      }
    });
  }

  void _toggleGroup(String name) {
    final ids = _groups[name]!.where((i) => !_isExisting(i)).toList();
    if (ids.isEmpty) return;
    final allSelected = ids.every(_selected.contains);
    setState(() {
      for (final i in ids) {
        if (allSelected) {
          _selected.remove(i);
        } else {
          _selected.add(i);
        }
      }
    });
  }

  void _toggleItem(int index) {
    if (_isExisting(index)) return;
    setState(() {
      if (!_selected.remove(index)) _selected.add(index);
    });
  }

  void _toggleExpanded(String name) {
    setState(() {
      if (!_expandedGroups.remove(name)) _expandedGroups.add(name);
    });
  }

  void _confirm() {
    final sortedIndexes = _selected.toList()..sort();
    Navigator.of(context).pop([for (final i in sortedIndexes) widget.drafts[i]]);
  }

  Widget _buildItemRow(int index) {
    final draft = widget.drafts[index];
    final exists = _isExisting(index);
    final checked = !exists && _selected.contains(index);

    return InkWell(
      onTap: () => _toggleItem(index),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(30, 2, 10, 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Checkbox(
              value: checked,
              activeColor: AppColors.primary,
              onChanged: exists ? null : (_) => _toggleItem(index),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      draft.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        height: 1.35,
                        color: exists ? AppColors.hint : AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _Tag(
                          text: draft.platformLabel,
                          color: AppColors.sub,
                          background: AppColors.thumb,
                        ),
                        Text(
                          VideoCard.formatDate(draft.createdTime),
                          style: const TextStyle(fontSize: 12, color: AppColors.sub),
                        ),
                        if (exists)
                          const _Tag(
                            text: '已存在，自动跳过',
                            color: AppColors.sub,
                            background: Color(0xFFEDEBF5),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGroupCard(String name) {
    final indexes = _groups[name]!;
    final selectable = _selectableInGroup(name);
    final selected = _selectedInGroup(name);
    final state = _groupState(name);
    final expanded = _expandedGroups.contains(name);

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
            onTap: () => _toggleExpanded(name),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(6, 8, 12, 8),
              child: Row(
                children: [
                  Checkbox(
                    value: state,
                    tristate: true,
                    activeColor: AppColors.primary,
                    onChanged: selectable == 0 ? null : (_) => _toggleGroup(name),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.subdirectory_arrow_right_rounded, size: 15, color: AppColors.primary),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.ink,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          selectable == 0
                              ? '共 ${indexes.length} 条，全部已存在'
                              : (selected == 0
                                  ? '可导入 $selectable 条 / 共 ${indexes.length} 条'
                                  : '已选 $selected / 可导入 $selectable 条（共 ${indexes.length} 条）'),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: selected > 0 ? FontWeight.w600 : FontWeight.normal,
                            color: selected > 0 ? AppColors.primary : AppColors.sub,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                    color: AppColors.hint,
                  ),
                ],
              ),
            ),
          ),
          if (expanded) ...[
            const Divider(height: 1, color: AppColors.divider),
            const SizedBox(height: 4),
            for (final i in indexes) _buildItemRow(i),
            const SizedBox(height: 4),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.drafts.length;
    final selectable = _selectableCount;
    final existingCount = total - selectable;

    return Scaffold(
      appBar: AppBar(
        title: const Text('勾选要导入的链接'),
        actions: [
          TextButton(
            onPressed: selectable == 0 ? null : _toggleAll,
            child: Text(
              _allSelected ? '取消全选' : '全选',
              style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 2, 20, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                existingCount > 0
                    ? '共 $total 条，可导入 $selectable 条（另 $existingCount 条已存在或重复，自动跳过）。可以整类勾选，也可以展开只勾几条。'
                    : '共 $total 条，全部可以导入（已按标题 + 链接去重）。可以整类勾选，也可以展开只勾几条。',
                style: const TextStyle(fontSize: 13, height: 1.45, color: AppColors.sub),
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              children: [
                for (final name in _groupNames) ...[
                  _buildGroupCard(name),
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
                onPressed: _selected.isEmpty ? null : _confirm,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: const Color(0xFFD9D7FB),
                  disabledForegroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
                child: Text(
                  _selected.isEmpty ? '请先勾选要导入的链接' : '导入选中的 ${_selected.length} 条链接',
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.text, required this.color, required this.background});

  final String text;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(5)),
      child: Text(
        text,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color, height: 1.3),
      ),
    );
  }
}
