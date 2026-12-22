import 'package:flutter/material.dart';

import '../app_style.dart';
import '../models/video_item.dart';
import '../widgets/video_card.dart';

/// 「部分导入」的勾选列表。
/// 传入的 drafts 已经按"目标分类"改写过 categoryName；existingKeys 是手机里现有视频的 dedupeKey。
/// 目标分类里已经有的（同标题同链接）会灰掉并标注，不能重复导入。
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
  final Set<int> _selected = <int>{};

  bool _isExisting(VideoDraft draft) => widget.existingKeys.contains(draft.dedupeKey);

  int get _selectableCount => widget.drafts.where((d) => !_isExisting(d)).length;

  bool get _allSelected => _selectableCount > 0 && _selected.length == _selectableCount;

  void _toggleAll() {
    final wasAllSelected = _allSelected;
    setState(() {
      _selected.clear();
      if (!wasAllSelected) {
        for (var i = 0; i < widget.drafts.length; i++) {
          if (!_isExisting(widget.drafts[i])) _selected.add(i);
        }
      }
    });
  }

  void _confirm() {
    final picked = _selected.map((i) => widget.drafts[i]).toList();
    Navigator.of(context).pop(picked);
  }

  @override
  Widget build(BuildContext context) {
    final drafts = widget.drafts;
    final existingCount = drafts.length - _selectableCount;

    return Scaffold(
      appBar: AppBar(
        title: const Text('勾选要导入的视频'),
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
                    ? '共 ${drafts.length} 个，可导入 $_selectableCount 个（另 $existingCount 个目标分类里已有，自动跳过）'
                    : '共 ${drafts.length} 个，全部可以导入（已按标题 + 链接去重）',
                style: const TextStyle(fontSize: 13, height: 1.45, color: AppColors.sub),
              ),
            ),
          ),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              itemCount: drafts.length,
              separatorBuilder: (_, __) => const SizedBox(height: 6),
              itemBuilder: (context, index) {
                final draft = drafts[index];
                final exists = _isExisting(draft);
                final checked = _selected.contains(index);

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
                    activeColor: AppColors.primary,
                    controlAffinity: ListTileControlAffinity.leading,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    title: Text(
                      draft.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: exists ? AppColors.hint : AppColors.ink,
                      ),
                    ),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _Tag(
                            text: draft.categoryName,
                            color: exists ? AppColors.hint : AppColors.primary,
                            background: exists ? AppColors.thumb : AppColors.primarySoft,
                          ),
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
                              text: '已存在',
                              color: AppColors.sub,
                              background: Color(0xFFEDEBF5),
                            ),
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
                  _selected.isEmpty ? '请先勾选要导入的视频' : '导入选中的 ${_selected.length} 个视频',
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
