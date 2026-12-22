import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../app_style.dart';
import '../models/category.dart';
import '../models/video_item.dart';
import '../providers/collection_provider.dart';
import '../services/video_platforms.dart';

enum _LinkState { idle, parsing, parsed, failed }

/// 添加 / 编辑视频页：链接（自动识别平台）+ 标题 + 备注 + 所属分类
class VideoEditPage extends StatefulWidget {
  const VideoEditPage({
    super.key,
    this.video,
    this.initialCategoryId,
    this.initialCategoryName,
    this.initialTitle,
  });

  /// 传入表示编辑这条视频
  final VideoItem? video;

  /// 添加时默认放进哪个分类
  final int? initialCategoryId;
  final String? initialCategoryName;

  /// 从「没搜到，把它添加进来」进来时预填的标题
  final String? initialTitle;

  bool get isEditing => video != null;

  @override
  State<VideoEditPage> createState() => _VideoEditPageState();
}

class _VideoEditPageState extends State<VideoEditPage> {
  final TextEditingController _linkController = TextEditingController();
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _noteController = TextEditingController();
  final FocusNode _linkFocus = FocusNode();
  final FocusNode _titleFocus = FocusNode();

  late String _originalLink;
  late String _originalTitle;
  late String _originalNote;
  late int _originalCategoryId;
  String _lastLinkText = '';

  Timer? _debounce;
  int _parseSeq = 0;

  bool _saving = false;
  bool _saved = false;
  bool _allowPop = false;
  bool _detecting = false;

  _LinkState _linkState = _LinkState.idle;
  ParsedVideoLink? _parsed;

  /// 识别到的多条候选跳转地址（≥2 条时才在页面上列出来让用户选）
  List<AppLinkCandidate> _appCandidates = const <AppLinkCandidate>[];
  int _selectedCandidate = 0;

  late int _categoryId;
  late String _categoryName;

  String? _linkError;
  String? _titleError;

  @override
  void initState() {
    super.initState();
    final video = widget.video;

    _originalLink = video?.rawLink ?? '';
    _originalTitle = video?.title ?? (widget.initialTitle?.trim() ?? '');
    _originalNote = video?.note ?? '';

    _linkController.text = _originalLink;
    _titleController.text = _originalTitle;
    _noteController.text = _originalNote;
    _lastLinkText = _originalLink.trim();

    if (video != null) {
      _categoryId = video.categoryId;
      _categoryName = video.categoryName;
      _parsed = ParsedVideoLink(
        platform: video.platform,
        videoId: video.videoId,
        appId: video.appId,
        appLink: video.appLink,
        appPackage: video.appPackage,
        appLabel: video.appLabel,
        resolvedUrl: video.resolvedUrl,
        rawUrl: video.rawLink,
      );
      _linkState = _LinkState.parsed;
      _appCandidates = const <AppLinkCandidate>[];
      _selectedCandidate = 0;
    } else {
      _categoryId = widget.initialCategoryId ?? -1;
      _categoryName = widget.initialCategoryName ?? '';
      if (_categoryId < 0) {
        // 兜底：没传分类时用第一个已有分类
        final provider = context.read<CollectionProvider>();
        if (provider.categories.isNotEmpty) {
          _categoryId = provider.categories.first.id;
          _categoryName = provider.categories.first.name;
        }
      }
    }
    _originalCategoryId = _categoryId;

    _linkController.addListener(_onLinkChanged);

    if (video == null && widget.initialTitle == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _linkFocus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _linkController.removeListener(_onLinkChanged);
    _linkController.dispose();
    _titleController.dispose();
    _noteController.dispose();
    _linkFocus.dispose();
    _titleFocus.dispose();
    super.dispose();
  }

  bool get _isDirty =>
      _linkController.text.trim() != _originalLink.trim() ||
      _titleController.text.trim() != _originalTitle.trim() ||
      _noteController.text.trim() != _originalNote.trim() ||
      _categoryId != _originalCategoryId;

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

  /// 把候选跳转地址套到解析结果上：只有 1 条就直接填上；多条时默认用第一条，并在页面上列出来让用户选
  void _applyCandidates(ParsedVideoLink result, List<AppLinkCandidate> candidates) {
    if (candidates.isEmpty) {
      _appCandidates = const <AppLinkCandidate>[];
      _selectedCandidate = 0;
      _parsed = result;
      return;
    }
    _appCandidates = candidates.length > 1 ? candidates : const <AppLinkCandidate>[];
    _selectedCandidate = 0;
    _parsed = ParsedVideoLink(
      platform: result.platform,
      videoId: result.videoId,
      appId: result.appId,
      appLink: candidates.first.url,
      appPackage: candidates.first.package,
      appLabel: candidates.first.label,
      resolvedUrl: result.resolvedUrl,
      rawUrl: result.rawUrl,
    );
  }

  void _selectCandidate(int index) {
    if (index < 0 || index >= _appCandidates.length) return;
    final cur = _parsed;
    if (cur == null) return;
    final chosen = _appCandidates[index];
    setState(() {
      _selectedCandidate = index;
      _parsed = ParsedVideoLink(
        platform: cur.platform,
        videoId: cur.videoId,
        appId: cur.appId,
        appLink: chosen.url,
        appPackage: chosen.package,
        appLabel: chosen.label,
        resolvedUrl: cur.resolvedUrl,
        rawUrl: cur.rawUrl,
      );
    });
    _toast('已选用这条跳转地址');
  }

  Future<void> _parse() async {
    if (!mounted) return;
    final text = _linkController.text.trim();
    final seq = ++_parseSeq;

    if (text.isEmpty) {
      setState(() {
        _linkState = _LinkState.idle;
        _parsed = null;
        _appCandidates = const <AppLinkCandidate>[];
        _selectedCandidate = 0;
      });
      return;
    }

    setState(() => _linkState = _LinkState.parsing);

    final result = await VideoPlatforms.parse(text);

    // 规则内没拿到 App 直达链接（规则外的网页，或微博 / 视频号这类没有稳定深链的平台）：
    // 抓一次页面，按多种规则找唤起 App 的线索，拿到所有候选
    var candidates = const <AppLinkCandidate>[];
    if (result.hasUrl && !result.hasAppLink) {
      candidates = await VideoPlatforms.extractPageAppLinks(result.resolvedUrl ?? result.rawUrl!);
    }

    if (!mounted || seq != _parseSeq) return;
    setState(() {
      if (result.hasUrl) {
        _applyCandidates(result, candidates);
        _linkState = _LinkState.parsed;
      } else {
        _parsed = null;
        _appCandidates = const <AppLinkCandidate>[];
        _selectedCandidate = 0;
        _linkState = _LinkState.failed;
      }
    });
  }

  /// 手动「尝试识别跳转地址」：重新解析一遍（含短链/落地页/页面里的各种唤起线索），尽量挖出 App 直达链接
  Future<void> _tryDetectAppLink() async {
    if (_detecting) return;
    final text = _linkController.text.trim();
    if (text.isEmpty) return;
    setState(() => _detecting = true);
    final seq = ++_parseSeq;

    final result = await VideoPlatforms.parse(text);
    var candidates = const <AppLinkCandidate>[];
    if (result.hasUrl && !result.hasAppLink) {
      candidates = await VideoPlatforms.extractPageAppLinks(result.resolvedUrl ?? result.rawUrl!);
    }

    if (!mounted || seq != _parseSeq) return;
    setState(() {
      _detecting = false;
      if (result.hasUrl) {
        _applyCandidates(result, candidates);
        _linkState = _LinkState.parsed;
      }
    });
    if (candidates.length > 1) {
      _toast('识别到 ${candidates.length} 个跳转地址，请在下方选一个');
    } else if (candidates.isNotEmpty) {
      _toast('已识别到 App 直达链接：${candidates.first.url}');
    } else if (result.hasAppLink) {
      _toast('当前链接的 App 直达地址：${result.appLink}');
    } else if (VideoPlatforms.lastHint.isNotEmpty) {
      _toast('${VideoPlatforms.lastHint}，点开会用浏览器打开');
    } else {
      _toast('没找到可用的 App 跳转地址；可点「复制诊断」发给开发者排查（不含链接原文）');
    }
  }

  /// 把最近一次页面识别的分层诊断信息复制到剪贴板（只有各层数量/状态，不含链接原文）
  Future<void> _copyDiagnostics() async {
    final text = VideoPlatforms.lastDiagnostics;
    if (text.trim().isEmpty) {
      _toast('还没有诊断信息，先输入链接或点一次「尝试识别跳转地址」');
      return;
    }
    await Clipboard.setData(ClipboardData(text: 'Hyperlink 识别诊断：$text'));
    _toast('诊断信息已复制（不含链接原文），可粘贴发给开发者');
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = (data?.text ?? '').trim();
    if (!mounted) return;
    if (text.isEmpty) {
      _toast('剪贴板里没有文字，先去目标 App 点「分享 → 复制链接」');
      return;
    }
    _linkController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  // ------------------------------------------------------------ 分类选择

  Future<void> _pickCategory() async {
    final provider = context.read<CollectionProvider>();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (sheetContext) {
        final cats = provider.categories;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(sheetContext).size.height * 0.66),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 10),
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(color: const Color(0xFFDDD9EA), borderRadius: BorderRadius.circular(2)),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(22, 14, 22, 6),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text('放到哪个分类', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: AppColors.ink)),
                  ),
                ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.only(bottom: 8),
                    children: [
                      for (final cat in cats)
                        ListTile(
                          leading: Icon(
                            cat.id == _categoryId ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
                            color: cat.id == _categoryId ? AppColors.primary : AppColors.hint,
                            size: 22,
                          ),
                          title: Text(cat.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: AppColors.ink)),
                          trailing: Text('${cat.videoCount} 个', style: const TextStyle(fontSize: 12.5, color: AppColors.sub)),
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 22),
                          onTap: () {
                            setState(() {
                              _categoryId = cat.id;
                              _categoryName = cat.name;
                            });
                            Navigator.pop(sheetContext);
                          },
                        ),
                      const Divider(height: 1, color: AppColors.divider),
                      ListTile(
                        leading: const Icon(Icons.add_circle_outline_rounded, color: AppColors.primary, size: 22),
                        title: const Text('新建分类', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.primary)),
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 22),
                        onTap: () {
                          Navigator.pop(sheetContext);
                          _createCategoryInline();
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _createCategoryInline() async {
    final controller = TextEditingController();
    String? error;
    final provider = context.read<CollectionProvider>();
    final messenger = ScaffoldMessenger.of(context);

    final created = await showDialog<VideoCategory?>(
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
              if (provider.categoryNameExists(name)) {
                setDialogState(() => error = '已经有同名分类了');
                return;
              }
              final id = await provider.addCategory(name);
              if (dialogContext.mounted) {
                Navigator.pop(
                  dialogContext,
                  VideoCategory(id: id, name: name, createdAt: DateTime.now().millisecondsSinceEpoch),
                );
              }
            }

            return AlertDialog(
              backgroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              title: const Text('新建分类', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: AppColors.ink)),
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
                  child: const Text('创建'),
                ),
              ],
            );
          },
        );
      },
    );
    controller.dispose();

    if (created != null && mounted) {
      setState(() {
        _categoryId = created.id;
        _categoryName = created.name;
      });
      messenger.showSnackBar(SnackBar(content: Text('已创建分类「${created.name}」')));
    }
  }

  // ------------------------------------------------------------ 保存 / 离开

  void _close({required bool saved}) {
    setState(() {
      if (saved) {
        _saved = true;
      } else {
        _allowPop = true;
      }
    });
    // 下一帧 canPop 生效后再真正 pop，避免被自己的 PopScope 再拦一次
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop(saved);
    });
  }

  Future<void> _save() async {
    final linkText = _linkController.text.trim();
    final title = _titleController.text.trim();
    final note = _noteController.text.trim();

    if (_linkState == _LinkState.parsing) {
      _toast('还在识别链接，稍等一下');
      return;
    }
    if (linkText.isEmpty) {
      setState(() => _linkError = '把链接粘贴进来');
      return;
    }
    final parsed = _parsed;
    if (_linkState == _LinkState.failed || parsed == null || !parsed.hasUrl) {
      setState(() => _linkError = '没找到可用链接，把整段分享文字或网址粘贴进来');
      return;
    }
    if (title.isEmpty) {
      setState(() => _titleError = '给这条收藏起个标题吧');
      _titleFocus.requestFocus();
      return;
    }
    if (_categoryId < 0) {
      _toast('请先选择要放进的分类');
      return;
    }
    if (_saving) return;

    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _linkError = null;
      _titleError = null;
    });

    final provider = context.read<CollectionProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final rawLink = parsed.rawUrl!;

    try {
      if (widget.video == null) {
        await provider.addVideo(
          categoryId: _categoryId,
          title: title,
          note: note,
          platform: parsed.platform,
          videoId: parsed.videoId,
          appId: parsed.appId,
          appLink: parsed.appLink,
          appPackage: parsed.appPackage,
          appLabel: parsed.appLabel,
          rawLink: rawLink,
          resolvedUrl: parsed.resolvedUrl,
        );
        messenger.showSnackBar(SnackBar(content: Text('已添加到「$_categoryName」')));
      } else {
        await provider.updateVideo(
          widget.video!,
          categoryId: _categoryId,
          title: title,
          note: note,
          platform: parsed.platform,
          videoId: parsed.videoId,
          appId: parsed.appId,
          appLink: parsed.appLink,
          appPackage: parsed.appPackage,
          appLabel: parsed.appLabel,
          rawLink: rawLink,
          resolvedUrl: parsed.resolvedUrl,
        );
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
        title: const Text('放弃这次填写？', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: AppColors.ink)),
        content: const Text('已经填的内容不会保存。', style: TextStyle(fontSize: 14, height: 1.5, color: AppColors.inkSoft)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('继续填写', style: TextStyle(color: AppColors.sub)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('放弃'),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------ 界面

  InputDecoration _inputDecoration({required String hint, String? errorText}) {
    OutlineInputBorder border(Color color, double width) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: color, width: width),
        );
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(fontSize: 13.5, color: AppColors.hint, height: 1.5),
      filled: true,
      fillColor: AppColors.fieldFill,
      errorText: errorText,
      errorStyle: const TextStyle(fontSize: 12),
      counterText: '',
      border: border(AppColors.cardBorder, 1),
      enabledBorder: border(errorText == null ? AppColors.cardBorder : const Color(0xFFE28B6E), 1),
      focusedBorder: border(AppColors.primary, 1.5),
      contentPadding: const EdgeInsets.all(12),
    );
  }

  Widget _card({required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.cardBorder),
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
          decoration: const BoxDecoration(color: AppColors.primary, shape: BoxShape.circle),
          child: Text(step, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white, height: 1.1)),
        ),
        const SizedBox(width: 8),
        Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.ink)),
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
          Expanded(child: Text(text, style: TextStyle(fontSize: 12.5, height: 1.4, color: fg))),
        ],
      ),
    );
  }

  Widget _buildParseBanner() {
    if (_linkState == _LinkState.parsing) {
      return _banner(
        AppColors.amberSoft,
        AppColors.amber,
        const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.amber)),
        '正在识别链接…',
      );
    }
    if (_linkState == _LinkState.failed) {
      return _banner(
        AppColors.amberSoft,
        AppColors.amber,
        const Icon(Icons.info_rounded, size: 16, color: AppColors.amber),
        '没找到链接。把分享文字整段粘贴进来，或直接粘贴网页地址',
      );
    }
    final parsed = _parsed;
    if (parsed == null) return const SizedBox.shrink();

    if (parsed.hasAppLink) {
      final pkg = parsed.appPackage;
      final appName = (parsed.appLabel ?? '').trim();
      final nameTip = appName.isNotEmpty ? '$appName' : '对应 App';
      final pkgTip = (pkg != null && pkg.isNotEmpty) ? '（包名 $pkg）' : '';
      final text = parsed.platform == VideoPlatforms.generic
          ? '已识别到 App 跳转地址：$nameTip$pkgTip，点开直接进$nameTip\n${parsed.appLink}'
          : '已识别：${parsed.label} · 已获取 App 直达链接，点开直接进${parsed.label}\n${parsed.appLink}';
      return _banner(
        AppColors.greenSoft,
        AppColors.green,
        const Icon(Icons.check_circle_rounded, size: 16, color: AppColors.green),
        text,
      );
    }
    if (parsed.platform != VideoPlatforms.generic) {
      return _banner(
        AppColors.infoSoft,
        AppColors.info,
        const Icon(Icons.info_rounded, size: 16, color: AppColors.info),
        '已识别：${parsed.label}链接 · 没取到 App 直达链接，打开时点名交给${parsed.label} App，不行再用浏览器',
      );
    }
    if (VideoPlatforms.lastHint.isNotEmpty) {
      return _banner(
        AppColors.amberSoft,
        AppColors.amber,
        const Icon(Icons.info_rounded, size: 16, color: AppColors.amber),
        '${VideoPlatforms.lastHint} · 点开会用浏览器打开',
      );
    }
    return _banner(
      AppColors.amberSoft,
      AppColors.amber,
      const Icon(Icons.public_rounded, size: 16, color: AppColors.amber),
      '这是普通网页链接 · 点开会优先交给对应 App，没有时用浏览器打开',
    );
  }

  /// 识别到多条候选跳转地址时列出来让用户单选（只有 1 条时不会显示）
  List<Widget> _buildCandidateSection() {
    if (_appCandidates.length < 2) return const <Widget>[];
    return <Widget>[
      const SizedBox(height: 10),
      Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.cardBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 11, 12, 4),
              child: Text(
                '识别到 ${_appCandidates.length} 个跳转地址，选一个要用的',
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.ink),
              ),
            ),
            ...List<Widget>.generate(_appCandidates.length, (i) {
              final c = _appCandidates[i];
              final selected = i == _selectedCandidate;
              return InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => _selectCandidate(i),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 12, 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Icon(
                          selected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                          size: 18,
                          color: selected ? AppColors.primary : AppColors.sub,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              c.source,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: selected ? AppColors.primary : AppColors.ink,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              c.url,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12, height: 1.35, color: AppColors.sub),
                            ),
                            if (c.package != null && c.package!.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  '包名 ${c.package}',
                                  style: const TextStyle(fontSize: 11, color: AppColors.sub),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
            const SizedBox(height: 4),
          ],
        ),
      ),
    ];
  }

  Widget _buildBottomBar(bool isEditing) {
    return Container(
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
              onPressed: _saving ? null : _save,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                disabledBackgroundColor: const Color(0xFFC5C2F8),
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
        appBar: AppBar(title: Text(isEditing ? '编辑链接' : '添加链接')),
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
                      _stepLabel('1', '链接（分享文字或网址都行）'),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _linkController,
                        focusNode: _linkFocus,
                        minLines: 3,
                        maxLines: 5,
                        keyboardType: TextInputType.multiline,
                        style: const TextStyle(fontSize: 14.5, height: 1.5, color: AppColors.ink),
                        decoration: _inputDecoration(
                          hint: '长按粘贴：抖音 / B站 / 小红书 / 知乎 / 微博 / 快手 / YouTube 的分享文字，或者任何网页、帖子地址',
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
                              foregroundColor: AppColors.primary,
                              side: const BorderSide(color: Color(0xFFC9C5FB)),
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
                                foregroundColor: AppColors.sub,
                                textStyle: const TextStyle(fontSize: 13.5),
                              ),
                            ),
                        ],
                      ),
                      if (_linkState != _LinkState.idle) ...[
                        const SizedBox(height: 10),
                        _buildParseBanner(),
                        ..._buildCandidateSection(),
                      ],
                      if (_parsed != null && _parsed!.hasUrl && !_parsed!.hasAppLink) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 4,
                          runSpacing: 2,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            OutlinedButton.icon(
                              onPressed: _detecting ? null : _tryDetectAppLink,
                              icon: _detecting
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary),
                                    )
                                  : const Icon(Icons.travel_explore_rounded, size: 17),
                              label: Text(_detecting ? '正在尝试识别…' : '尝试识别跳转地址'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.primary,
                                side: const BorderSide(color: Color(0xFFC9C5FB)),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                                textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                              ),
                            ),
                            TextButton.icon(
                              onPressed: _detecting ? null : _copyDiagnostics,
                              icon: const Icon(Icons.bug_report_outlined, size: 15),
                              label: const Text('复制诊断'),
                              style: TextButton.styleFrom(
                                foregroundColor: AppColors.sub,
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                minimumSize: const Size(0, 34),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                textStyle: const TextStyle(fontSize: 12.5),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                _card(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _stepLabel('2', '标题（必填）'),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _titleController,
                        focusNode: _titleFocus,
                        maxLength: 60,
                        textInputAction: TextInputAction.next,
                        onChanged: (_) {
                          if (_titleError != null) {
                            setState(() => _titleError = null);
                          }
                        },
                        style: const TextStyle(fontSize: 15.5, color: AppColors.ink),
                        decoration: _inputDecoration(hint: '例如：这个帖子讲得很清楚 / 3 步做出番茄炒蛋', errorText: _titleError),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        '起一个自己记得住的名字，之后在搜索框里搜它就能找到。',
                        style: TextStyle(fontSize: 12.5, height: 1.5, color: AppColors.sub),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                _card(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          _stepLabel('3', '备注（选填）'),
                          const SizedBox(width: 6),
                          const Text('列表里默认只显示一行', style: TextStyle(fontSize: 12, color: AppColors.hint)),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _noteController,
                        minLines: 3,
                        maxLines: 8,
                        maxLength: 500,
                        keyboardType: TextInputType.multiline,
                        style: const TextStyle(fontSize: 14.5, height: 1.5, color: AppColors.ink),
                        decoration: _inputDecoration(
                          hint: '记点什么都行：关键步骤、食材清单、从第几分钟看、为什么收藏…',
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Material(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: _pickCategory,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: AppColors.cardBorder),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.folder_rounded, size: 20, color: AppColors.primary),
                          const SizedBox(width: 8),
                          const Text('所属分类', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.ink)),
                          const Spacer(),
                          Flexible(
                            child: Text(
                              _categoryName.isEmpty ? '请选择分类' : _categoryName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: AppColors.primary),
                            ),
                          ),
                          const Icon(Icons.chevron_right_rounded, color: AppColors.hint),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.lightbulb_outline_rounded, size: 17, color: AppColors.primary),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '保存时会记录一个 App 直达链接（如 bilibili://video/…）和原始分享链接。点「去 xx 看」优先用 App 直达链接，直接进对应 App；原始链接只作兜底。',
                          style: TextStyle(fontSize: 12.5, height: 1.5, color: Color(0xFF5B5578)),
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
