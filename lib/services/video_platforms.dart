import 'package:http/http.dart' as http;

/// 链接解析结果
class ParsedVideoLink {
  const ParsedVideoLink({
    required this.platform,
    this.videoId,
    this.resolvedUrl,
    this.rawUrl,
  });

  /// 平台标识，见 [VideoPlatforms]
  final String platform;

  /// 平台内视频号（抖音 aweme id、B 站 BV 号、YouTube 11 位 id…），没认出来为空
  final String? videoId;

  /// 短链跟随跳转后的最终地址
  final String? resolvedUrl;

  /// 从分享文字里抠出来的链接；整段文字里没有链接时为空
  final String? rawUrl;

  bool get hasVideoId => videoId != null && videoId!.isNotEmpty;
  bool get hasUrl => rawUrl != null && rawUrl!.isNotEmpty;

  String get label => VideoPlatforms.label(platform);
  String get actionLabel => VideoPlatforms.actionLabel(platform);
}

/// 各视频平台的识别规则、跳转地址。
///
/// 通用策略：
/// 1. 从分享文字里抠出链接，看域名判断平台
/// 2. 长链接 / 文字里直接带视频号 → 不用联网
/// 3. 短链（v.douyin.com、b23.tv、xhslink.com…）→ 联网跟随重定向再提取
/// 4. 认不出视频号也没关系：平台已知就用它的网页版，完全未知就当普通网页链接，交给浏览器
class VideoPlatforms {
  VideoPlatforms._();

  static const String douyin = 'douyin';
  static const String bilibili = 'bilibili';
  static const String kuaishou = 'kuaishou';
  static const String xiaohongshu = 'xiaohongshu';
  static const String wechat = 'wechat';
  static const String youtube = 'youtube';
  static const String generic = 'generic';

  static const List<String> all = <String>[
    douyin,
    bilibili,
    kuaishou,
    xiaohongshu,
    wechat,
    youtube,
    generic,
  ];

  static const Map<String, String> _labels = <String, String>{
    douyin: '抖音',
    bilibili: 'B站',
    kuaishou: '快手',
    xiaohongshu: '小红书',
    wechat: '视频号',
    youtube: 'YouTube',
    generic: '网页',
  };

  static String label(String platform) => _labels[platform] ?? '网页';

  /// 卡片上"去 xx 看"按钮的文字
  static String actionLabel(String platform) {
    if (platform == generic || !_labels.containsKey(platform)) return '打开链接';
    return '去${label(platform)}看';
  }

  static bool isKnown(String platform) => _labels.containsKey(platform);

  /// 平台 App 的直达 scheme（只对确认可用的平台配置，其余走网页/浏览器）
  static String? appLink(String platform, String? videoId) {
    if (videoId == null || videoId.isEmpty) return null;
    switch (platform) {
      case douyin:
        return 'snssdk1128://aweme/detail/$videoId';
      case bilibili:
        return 'bilibili://video/$videoId';
      case youtube:
        return 'vnd.youtube://$videoId';
      default:
        return null;
    }
  }

  /// 平台网页版地址（装了对应 App 时系统通常也会用 App 打开）
  static String? webLink(String platform, String? videoId) {
    if (videoId == null || videoId.isEmpty) return null;
    switch (platform) {
      case douyin:
        return 'https://www.douyin.com/video/$videoId';
      case bilibili:
        return 'https://www.bilibili.com/video/$videoId';
      case kuaishou:
        return 'https://www.kuaishou.com/short-video/$videoId';
      case xiaohongshu:
        return 'https://www.xiaohongshu.com/explore/$videoId';
      case youtube:
        return 'https://www.youtube.com/watch?v=$videoId';
      default:
        return null;
    }
  }

  // ------------------------------------------------------------------ 正则

  static const String _ua =
      'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36';

  /// 带协议头的链接
  static final RegExp _urlReg = RegExp(
    r'https?://[A-Za-z0-9\-._~:/?#\[\]@!$&()*+,;=%]+',
  );

  /// 不带协议头的常见短链 / 分享链接
  static final RegExp _bareReg = RegExp(
    r'(?:v\.douyin\.com|b23\.tv|bili2233\.cn|xhslink\.com|v\.kuaishou\.com|youtu\.be|m\.bilibili\.com|www\.bilibili\.com|www\.douyin\.com|www\.xiaohongshu\.com|www\.youtube\.com)/[A-Za-z0-9\-._~/?#@!$&()*+,;=%]+',
  );

  static final RegExp _bvReg = RegExp(r'BV[0-9A-Za-z]{10}');
  static final RegExp _douyinPathReg = RegExp(r'/(?:video|note|slides)/(\d{6,25})');
  static final RegExp _douyinQueryReg = RegExp(r'[?&](?:modal_id|aweme_id|vid)=(\d{6,25})');
  static final RegExp _biliAvReg = RegExp(r'/video/av(\d+)', caseSensitive: false);
  static final RegExp _kuaishouReg = RegExp(r'/(?:short-video|photo)/([A-Za-z0-9_-]{6,})');
  static final RegExp _xhsReg = RegExp(r'/(?:explore|discovery/item|note)/([0-9a-fA-F]{24})');
  static final RegExp _youtuBeReg = RegExp(r'youtu\.be/([A-Za-z0-9_-]{11})');
  static final RegExp _youtuQueryReg = RegExp(r'[?&]v=([A-Za-z0-9_-]{11})');
  static final RegExp _youtuPathReg = RegExp(r'/(?:shorts|live|embed)/([A-Za-z0-9_-]{11})');

  // ------------------------------------------------------------------ 入口

  /// 从一段文字里拿出最可能的链接
  static String? extractUrl(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;

    // 优先取能认出平台的链接（分享文字里偶尔会夹带别的链接）
    for (final match in _urlReg.allMatches(trimmed)) {
      final url = _clean(match.group(0)!);
      if (_platformOfHost(_hostOf(url)) != generic) return url;
    }
    final first = _urlReg.firstMatch(trimmed);
    if (first != null) return _clean(first.group(0)!);

    final bare = _bareReg.firstMatch(trimmed);
    if (bare != null) return 'https://${_clean(bare.group(0)!)}';

    return null;
  }

  /// 按域名判断平台
  static String platformOfUrl(String url) => _platformOfHost(_hostOf(url));

  static String _hostOf(String url) => Uri.tryParse(url)?.host.toLowerCase() ?? '';

  static String _platformOfHost(String host) {
    final h = host.toLowerCase();
    if (h.endsWith('douyin.com') || h.endsWith('iesdouyin.com')) return douyin;
    if (h.endsWith('bilibili.com') || h == 'b23.tv' || h.endsWith('.b23.tv') || h.endsWith('bili2233.cn')) {
      return bilibili;
    }
    if (h.endsWith('kuaishou.com') || h.endsWith('chenzhongtech.com') || h.endsWith('gifshow.com')) {
      return kuaishou;
    }
    if (h.endsWith('xiaohongshu.com') || h.endsWith('xhslink.com')) return xiaohongshu;
    if (h.endsWith('youtube.com') || h == 'youtu.be' || h.endsWith('.youtu.be')) return youtube;
    if (h.endsWith('channels.weixin.qq.com') || h.endsWith('finder.video.qq.com')) return wechat;
    return generic;
  }

  /// 提取平台视频号；认不出返回 null
  static String? extractVideoId(String platform, String text) {
    if (text.isEmpty) return null;
    switch (platform) {
      case douyin:
        final m = _douyinPathReg.firstMatch(text) ?? _douyinQueryReg.firstMatch(text);
        return m?.group(1);
      case bilibili:
        final bv = _bvReg.firstMatch(text);
        if (bv != null) return bv.group(0);
        final av = _biliAvReg.firstMatch(text);
        if (av != null) return 'av${av.group(1)}';
        return null;
      case kuaishou:
        return _kuaishouReg.firstMatch(text)?.group(1);
      case xiaohongshu:
        return _xhsReg.firstMatch(text)?.group(1);
      case youtube:
        final m = _youtuBeReg.firstMatch(text) ??
            _youtuQueryReg.firstMatch(text) ??
            _youtuPathReg.firstMatch(text);
        return m?.group(1);
      default:
        return null;
    }
  }

  /// 主解析流程
  static Future<ParsedVideoLink> parse(String input) async {
    final text = input.trim();
    if (text.isEmpty) return const ParsedVideoLink(platform: generic);

    final rawUrl = extractUrl(text);

    // 只有一串 BV 号、没有任何链接的情况
    if (rawUrl == null) {
      final bv = _bvReg.firstMatch(text);
      if (bv != null) {
        final id = bv.group(0)!;
        return ParsedVideoLink(
          platform: bilibili,
          videoId: id,
          rawUrl: 'https://www.bilibili.com/video/$id',
        );
      }
      return const ParsedVideoLink(platform: generic);
    }

    final urlPlatform = platformOfUrl(rawUrl);
    var platform = urlPlatform;

    // 先看分享文字本身（长链接、带 BV 号的文字都能直接认出来）
    var id = extractVideoId(platform, text);
    if (id == null && platform != generic) id = extractVideoId(platform, rawUrl);
    if (id != null) {
      return ParsedVideoLink(platform: platform, videoId: id, rawUrl: rawUrl);
    }

    // 短链：联网跟随重定向
    if (_isShortHost(_hostOf(rawUrl))) {
      String? resolved;
      try {
        resolved = await _followRedirects(rawUrl).timeout(const Duration(seconds: 10));
      } catch (_) {
        resolved = null;
      }
      if (resolved != null && resolved.isNotEmpty) {
        final resolvedPlatform = platformOfUrl(resolved);
        final resolvedId = extractVideoId(
          resolvedPlatform == generic ? platform : resolvedPlatform,
          resolved,
        );
        if (resolvedPlatform != generic) platform = resolvedPlatform;
        return ParsedVideoLink(
          platform: platform,
          videoId: resolvedId,
          resolvedUrl: resolved,
          rawUrl: rawUrl,
        );
      }
    }

    return ParsedVideoLink(platform: platform, rawUrl: rawUrl);
  }

  static bool _isShortHost(String host) {
    final h = host.toLowerCase();
    return h == 'v.douyin.com' ||
        h == 'b23.tv' ||
        h.endsWith('.b23.tv') ||
        h == 'bili2233.cn' ||
        h == 'xhslink.com' ||
        h.endsWith('.xhslink.com') ||
        h == 'v.kuaishou.com' ||
        h == 'youtu.be';
  }

  /// 手动跟随 3xx（最多 5 跳），返回最终地址；中途失败返回最后拿到的地址
  static Future<String?> _followRedirects(String url) async {
    final client = http.Client();
    try {
      var current = Uri.parse(url);
      var lastUrl = current.toString();
      for (var hop = 0; hop < 5; hop++) {
        final request = http.Request('GET', current)
          ..followRedirects = false
          ..headers['User-Agent'] = _ua
          ..headers['Accept'] = 'text/html,application/xhtml+xml,*/*';
        final response = await client.send(request).timeout(const Duration(seconds: 8));
        // 只关心状态码和 Location，响应体直接丢掉释放连接
        try {
          await response.stream.drain<void>().timeout(const Duration(seconds: 3));
        } catch (_) {
          // 忽略读取响应体的错误
        }
        final location = response.headers['location'];
        if (response.statusCode >= 300 && response.statusCode < 400 && location != null && location.isNotEmpty) {
          final next = current.resolve(location);
          current = next;
          lastUrl = next.toString();
          continue;
        }
        break;
      }
      return lastUrl;
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  static String _clean(String url) {
    var result = url.trim();
    while (result.isNotEmpty) {
      final last = result[result.length - 1];
      if ('.,;:!?)]}>\'"'.contains(last)) {
        result = result.substring(0, result.length - 1);
      } else {
        break;
      }
    }
    return result;
  }
}
