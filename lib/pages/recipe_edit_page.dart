import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/recipe.dart';
import '../providers/recipe_provider.dart';
import '../services/douyin_parser.dart';

enum _ParseState { idle, parsing, resolved, failed }

/// 添加 / 编辑菜谱页。widget.recipe 为空是「添加」，不为空是「编辑」。
class RecipeEditPage extends StatefulWidget {
  const RecipeEditPage({
    super.key,
    this.recipe,
    this.initialName,
    this.focusName = false,
    this.focusLink = false,
  });

  /// 传入表示编辑这条菜谱
  final Recipe? recipe;

  /// 从「没搜到，把它添加进来」进来时预填的菜名
  final String? initialName;

  final bool focusName;
  final bool focusLink;

  bool get isEditing => recipe != null;

  @override
  State<RecipeEditPage> createState() => _RecipeEditPageState();
}

class _RecipeEditPageState extends State<RecipeEditPage> {
  final TextEditingController _linkController = TextEditingController();
  final TextEditingController _nameController = TextEditingController();
  final FocusNode _linkFocus = FocusNode();
  final FocusNode _nameFocus = FocusNode();

  late String _originalLink;
  late String _originalName;
  String _lastLinkText = '';

  Timer? _debounce;
  int _parseSeq = 0;

  bool _saving = false;
  bool _saved = false;
  bool _allowPop = false;
  _ParseState _parseState = _ParseState.idle;
  String? _videoId;

  String? _linkError;
  String? _nameError;

  @override
  void initState() {
    super.initState();
    final recipe = widget.recipe;

    _originalLink = recipe?.rawLink ?? '';
    _originalName = recipe?.name ?? (widget.initialName?.trim() ?? '');
    _lastLinkText = _originalLink.trim();

    if (recipe != null) {
      _videoId = recipe.videoId;
      _parseState = recipe.hasVideoId ? _ParseState.resolved : _ParseState.failed;
    }

    _linkController.text = _originalLink;
    _nameController.text = _originalName;
    _linkController.addListener(_onLinkChanged);

    if (widget.focusLink || (!widget.isEditing && widget.initialName == null)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _linkFocus.requestFocus();
      });
    } else if (widget.focusName) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _nameFocus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _linkController.removeListener(_onLinkChanged);
    _linkController.dispose();
    _nameController.dispose();
    _linkFocus.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  bool get _isDirty =>
      _linkController.text.trim() != _originalLink.trim() ||
      _nameController.text.trim() != _originalName.trim();

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  /// 链接内容真的变了才重新识别（光标移动也会触发监听，要排除）
  void _onLinkChanged() {
    final text = _linkController.text.trim();
    if (text == _lastLinkText) return;
    _lastLinkText = text;
    _debounce?.cancel();
    if (mounted) {
      setState(() => _linkError = null);
    }
    _debounce = Timer(const Duration(milliseconds: 600), _parse);
  }

  Future<void> _parse() async {
    if (!mounted) return;
    final text = _linkController.text.trim();
    final seq = ++_parseSeq;

    if (text.isEmpty) {
      setState(() {
        _parseState = _ParseState.idle;
        _videoId = null;
      });
      return;
    }

    setState(() => _parseState = _ParseState.parsing);

    final result = await DouyinParser.parse(text);
    if (!mounted || seq != _parseSeq) return;
    setState(() {
      _videoId = result.videoId;
      _parseState = result.resolved ? _ParseState.resolved : _ParseState.failed;
    });
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = (data?.text ?? '').trim();
    if (!mounted) return;
    if (text.isEmpty) {
      _toast('剪贴板里没有文字，先去抖音点「分享 → 复制链接」');
      return;
    }
    _linkController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  /// 收尾关闭：先让 PopScope 的 canPop 生效，下一帧再真正 pop，避免被自己拦住
  void _close({required bool saved}) {
    setState(() {
      if (saved) {
        _saved = true;
      } else {
        _allowPop = true;
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop(saved);
    });
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    final link = _linkController.text.trim();

    if (_parseState == _ParseState.parsing) {
      _toast('还在识别链接，稍等一下');
      return;
    }
    if (link.isEmpty) {
      setState(() => _linkError = '把抖音里复制的分享链接粘贴进来');
      return;
    }
    if (name.isEmpty) {
      setState(() => _nameError = '给这道菜起个名字吧');
      _nameFocus.requestFocus();
      return;
    }
    if (_saving) return;

    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _linkError = null;
      _nameError = null;
    });

    final provider = context.read<RecipeProvider>();
    final messenger = ScaffoldMessenger.of(context);

    try {
      if (widget.recipe == null) {
        await provider.add(name: name, videoId: _videoId, rawLink: link);
        messenger.showSnackBar(SnackBar(content: Text('已添加「$name」')));
      } else {
        await provider.update(widget.recipe!, name: name, videoId: _videoId, rawLink: link);
        messenger.showSnackBar(const SnackBar(content: Text('已保存修改')));
      }
      if (!mounted) return;
      _close(saved: true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _toast('保存失败：$e');
    }
  }

  Future<bool?> _confirmDiscard() {
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('放弃这次填写？', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: Color(0xFF2B2320))),
        content: const Text('已经填的内容不会保存。', style: TextStyle(fontSize: 14, height: 1.5, color: Color(0xFF6B5E58))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('继续填写')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFD9482B), foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('放弃'),
          ),
        ],
      ),
    );
  }

  InputDecoration _inputDecoration({required String hint, String? errorText}) {
    OutlineInputBorder border(Color color, double width) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: color, width: width),
        );
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(fontSize: 13.5, color: Color(0xFFB5A8A1), height: 1.5),
      filled: true,
      fillColor: const Color(0xFFFFF7F2),
      errorText: errorText,
      errorStyle: const TextStyle(fontSize: 12),
      counterText: '',
      border: border(const Color(0xFFF3E3DB), 1),
      enabledBorder: border(errorText == null ? const Color(0xFFF3E3DB) : const Color(0xFFE28B6E), 1),
      focusedBorder: border(const Color(0xFFFF5A3C), 1.5),
      contentPadding: const EdgeInsets.all(12),
    );
  }

  Widget _card({required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFF3E3DB)),
      ),
      child: child,
    );
  }

  Widget _stepLabel(String step, String title) {
    return Row(
      children: [
        Container(
          width: 22,
          height: 22,
          alignment: Alignment.center,
          decoration: const BoxDecoration(color: Color(0xFFFF5A3C), shape: BoxShape.circle),
          child: Text(step, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white, height: 1.1)),
        ),
        const SizedBox(width: 8),
        Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Color(0xFF2B2320))),
      ],
    );
  }

  Widget _banner(Color bg, Color fg, Widget icon, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: const EdgeInsets.only(top: 1), child: icon),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: TextStyle(fontSize: 12.5, height: 1.4, color: fg)),
          ),
        ],
      ),
    );
  }

  Widget _buildParseBanner() {
    if (_parseState == _ParseState.parsing) {
      return _banner(
        const Color(0xFFFFF3E8),
        const Color(0xFFB07A1E),
        const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFFB07A1E))),
        '正在识别抖音视频…',
      );
    }
    if (_parseState == _ParseState.resolved) {
      return _banner(
        const Color(0xFFEAF7EE),
        const Color(0xFF2E8B57),
        const Icon(Icons.check_circle_rounded, size: 16, color: Color(0xFF2E8B57)),
        '已识别到抖音视频，点开可直接跳转',
      );
    }
    if (_parseState == _ParseState.failed) {
      return _banner(
        const Color(0xFFFFF3DC),
        const Color(0xFFB07A1E),
        const Icon(Icons.info_rounded, size: 16, color: Color(0xFFB07A1E)),
        '没认出抖音链接。可以先保存，打开时会用浏览器跳转',
      );
    }
    return const SizedBox.shrink();
  }

  Widget _buildBottomBar(bool isEditing) {
    return Container(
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
              onPressed: _saving ? null : _save,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFFF5A3C),
                foregroundColor: Colors.white,
                disabledBackgroundColor: const Color(0xFFFFB4A3),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
              child: _saving
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                  : Text(isEditing ? '保存修改' : '保存'),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.isEditing;
    final hasLinkText = _linkController.text.trim().isNotEmpty;

    return PopScope<bool>(
      canPop: _saved || _allowPop || !_isDirty,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final discard = await _confirmDiscard();
        if (discard == true && mounted) {
          _close(saved: false);
        }
      },
      child: Scaffold(
        appBar: AppBar(title: Text(isEditing ? '编辑菜谱' : '添加菜谱')),
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => FocusScope.of(context).unfocus(),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _card(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _stepLabel('1', '抖音分享链接'),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _linkController,
                        focusNode: _linkFocus,
                        minLines: 3,
                        maxLines: 5,
                        keyboardType: TextInputType.multiline,
                        style: const TextStyle(fontSize: 14.5, height: 1.5, color: Color(0xFF2B2320)),
                        decoration: _inputDecoration(
                          hint: '长按粘贴：把抖音里「分享 → 复制链接」的整段文字贴进来',
                          errorText: _linkError,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          OutlinedButton.icon(
                            onPressed: _pasteFromClipboard,
                            icon: const Icon(Icons.content_paste_rounded, size: 17),
                            label: const Text('粘贴'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFFFF5A3C),
                              side: const BorderSide(color: Color(0xFFFFC9B8)),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                              textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (hasLinkText)
                            TextButton.icon(
                              onPressed: _parse,
                              icon: const Icon(Icons.refresh_rounded, size: 17),
                              label: const Text('重新识别'),
                              style: TextButton.styleFrom(
                                foregroundColor: const Color(0xFF9A8C85),
                                textStyle: const TextStyle(fontSize: 13.5),
                              ),
                            ),
                        ],
                      ),
                      if (_parseState != _ParseState.idle) ...[
                        const SizedBox(height: 10),
                        _buildParseBanner(),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                _card(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _stepLabel('2', '菜谱名称（必填）'),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _nameController,
                        focusNode: _nameFocus,
                        maxLength: 30,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _save(),
                        onChanged: (_) {
                          if (_nameError != null) {
                            setState(() => _nameError = null);
                          }
                        },
                        style: const TextStyle(fontSize: 15.5, color: Color(0xFF2B2320)),
                        decoration: _inputDecoration(hint: '例如：番茄炒蛋', errorText: _nameError),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        '起一个自己记得住的名字，之后在首页搜索它就能找到这道菜。',
                        style: TextStyle(fontSize: 12.5, height: 1.5, color: Color(0xFF9A8C85)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF1EA),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.lightbulb_outline_rounded, size: 17, color: Color(0xFFFF5A3C)),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '这里只保存菜名和链接，不下载视频。点开菜谱时会直接跳到抖音里对应的视频，视频能不能看取决于抖音。',
                          style: TextStyle(fontSize: 12.5, height: 1.5, color: Color(0xFF8A6A5C)),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        bottomNavigationBar: _buildBottomBar(isEditing),
      ),
    );
  }
}
