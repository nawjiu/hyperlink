import 'package:flutter/material.dart';

import '../app_style.dart';
import '../models/category.dart';

/// 部分导出：勾选要导出的分类，返回选中的分类名列表
class ExportPickPage extends StatefulWidget {
  const ExportPickPage({super.key, required this.categories});

  final List<VideoCategory> categories;

  @override
  State<ExportPickPage> createState() => _ExportPickPageState();
}

class _ExportPickPageState extends State<ExportPickPage> {
  final Set<int> _selected = <int>{};

  List<VideoCategory> get _selectable => widget.categories.where((c) => c.videoCount > 0).toList();

  int get _selectableCount => _selectable.length;

  bool get _allSelected => _selectableCount > 0 && _selected.length == _selectableCount;

  int get _selectedVideos {
    var total = 0;
    for (final c in widget.categories) {
      if (_selected.contains(c.id)) total += c.videoCount;
    }
    return total;
  }

  void _toggleAll() {
    final wasAll = _allSelected;
    setState(() {
      _selected.clear();
      if (!wasAll) {
        for (final c in _selectable) {
          _selected.add(c.id);
        }
      }
    });
  }

  void _confirm() {
    final names = widget.categories
        .where((c) => _selected.contains(c.id))
        .map((c) => c.name)
        .toList();
    Navigator.of(context).pop(names);
  }

  @override
  Widget build(BuildContext context) {
    final disabledCount = widget.categories.length - _selectableCount;

    return Scaffold(
      appBar: AppBar(
        title: const Text('选择要导出的分类'),
        actions: [
          TextButton(
            onPressed: _selectableCount == 0 ? null : _toggleAll,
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
                disabledCount > 0
                    ? '共 ${widget.categories.length} 个分类，可导出 $_selectableCount 个（$disabledCount 个空分类没有视频，不能单独导出）'
                    : '共 ${widget.categories.length} 个分类，想导出哪几个就勾哪几个',
                style: const TextStyle(fontSize: 13, height: 1.45, color: AppColors.sub),
              ),
            ),
          ),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              itemCount: widget.categories.length,
              separatorBuilder: (_, __) => const SizedBox(height: 6),
              itemBuilder: (context, index) {
                final cat = widget.categories[index];
                final disabled = cat.videoCount == 0;
                final checked = _selected.contains(cat.id);

                return Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: checked ? const Color(0xFFC9C5FB) : AppColors.cardBorder,
                    ),
                  ),
                  child: CheckboxListTile(
                    value: checked,
                    onChanged: disabled
                        ? null
                        : (value) {
                            setState(() {
                              if (value == true) {
                                _selected.add(cat.id);
                              } else {
                                _selected.remove(cat.id);
                              }
                            });
                          },
                    activeColor: AppColors.primary,
                    controlAffinity: ListTileControlAffinity.leading,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    title: Text(
                      cat.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: disabled ? AppColors.hint : AppColors.ink,
                      ),
                    ),
                    subtitle: Text(
                      disabled ? '没有视频' : '${cat.videoCount} 个视频',
                      style: const TextStyle(fontSize: 12, color: AppColors.sub),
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
                  _selected.isEmpty
                      ? '请先勾选要导出的分类'
                      : '导出选中的 ${_selected.length} 个分类（$_selectedVideos 个视频）',
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
