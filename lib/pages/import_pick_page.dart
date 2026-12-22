import 'package:flutter/material.dart';

import '../models/recipe.dart';
import '../widgets/recipe_card.dart';

/// 「部分导入」的勾选列表：手机里已经有的（同名同链接）会灰掉并标注，不能重复导入。
class ImportPickPage extends StatefulWidget {
  const ImportPickPage({
    super.key,
    required this.items,
    required this.existingKeys,
  });

  final List<Recipe> items;
  final Set<String> existingKeys;

  @override
  State<ImportPickPage> createState() => _ImportPickPageState();
}

class _ImportPickPageState extends State<ImportPickPage> {
  final Set<int> _selected = <int>{};

  bool _isExisting(Recipe recipe) => widget.existingKeys.contains(recipe.dedupeKey);

  int get _selectableCount => widget.items.where((r) => !_isExisting(r)).length;

  bool get _allSelected => _selectableCount > 0 && _selected.length == _selectableCount;

  void _toggleAll() {
    final wasAllSelected = _allSelected;
    setState(() {
      _selected.clear();
      if (!wasAllSelected) {
        for (var i = 0; i < widget.items.length; i++) {
          if (!_isExisting(widget.items[i])) _selected.add(i);
        }
      }
    });
  }

  void _confirm() {
    final picked = _selected.map((i) => widget.items[i]).toList();
    Navigator.of(context).pop(picked);
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    final existingCount = items.length - _selectableCount;

    return Scaffold(
      appBar: AppBar(
        title: const Text('勾选要导入的菜谱'),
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
                existingCount > 0
                    ? '共 ${items.length} 条，可导入 $_selectableCount 条（另 $existingCount 条手机里已有，自动跳过）'
                    : '共 ${items.length} 条，全部可以导入',
                style: const TextStyle(fontSize: 13, color: Color(0xFF9A8C85)),
              ),
            ),
          ),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              itemCount: items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 6),
              itemBuilder: (context, index) {
                final recipe = items[index];
                final exists = _isExisting(recipe);
                final checked = _selected.contains(index);

                return Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: checked ? const Color(0xFFFFB4A3) : const Color(0xFFF3E3DB),
                    ),
                  ),
                  child: CheckboxListTile(
                    value: checked,
                    onChanged: exists
                        ? null
                        : (value) {
                            setState(() {
                              if (value == true) {
                                _selected.add(index);
                              } else {
                                _selected.remove(index);
                              }
                            });
                          },
                    activeColor: const Color(0xFFFF5A3C),
                    controlAffinity: ListTileControlAffinity.leading,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    title: Text(
                      recipe.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: exists ? const Color(0xFFB5A8A1) : const Color(0xFF2B2320),
                      ),
                    ),
                    subtitle: Row(
                      children: [
                        Text(
                          '添加于 ${RecipeCard.formatDate(recipe.createdTime)}',
                          style: const TextStyle(fontSize: 12, color: Color(0xFF9A8C85)),
                        ),
                        if (exists) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF1ECE9),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text('手机里已有', style: TextStyle(fontSize: 11, color: Color(0xFF9A8C85))),
                          ),
                        ],
                      ],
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
          border: Border(top: BorderSide(color: Color(0xFFF3E3DB))),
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
                  backgroundColor: const Color(0xFFFF5A3C),
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: const Color(0xFFF6D9D0),
                  disabledForegroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
                child: Text(_selected.isEmpty ? '请先勾选要导入的菜谱' : '导入选中的 ${_selected.length} 条'),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
