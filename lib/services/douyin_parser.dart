import 'package:http/http.dart' as http;

/// 抖音分享文字的解析结果
class DouyinLinkResult {
  const DouyinLinkResult({this.videoId, this.rawUrl});

  /// 抖音视频号（19 位数字），识别失败时为空
  final String? videoId;

  /// 从分享文字里抠出来的第一个链接
  final String? rawUrl;

  bool get resolved => videoId != null && videoId!.isNotEmpty;
}

/// 解析抖音分享文字：
/// 1. 先在文字里直接找视频号（长链接 / 带 modal_id 的链接）
/// 2. 短链（v.douyin.com/xxx）需要联网跟随重定向，从跳转地址里拿视频号
/// 3. 全程失败也没关系，调用方会把原始链接存下来，打开时用浏览器兜底
class DouyinParser {
  DouyinParser._();

  static const String _ua =
      'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36';

  /// 带协议头的链接
  static final RegExp _urlReg = RegExp(
    r'https?://[A-Za-z0-9\-._~:/?#\[\]@!$&()*+,;=%]+',
  );

  /// 不带协议头的裸链接，例如 v.douyin.com/iRNBho6u/
  static final RegExp _bareDouyinReg = RegExp(
    r'(?:v|www|m|www\.iesdouyin)\.(?:douyin|iesdouyin)\.com/[A-Za-z0-9\-._~/?#@!$&()*+,;=%]+',
  );

  static final List<RegExp> _videoIdPatterns = <RegExp>[
    RegExp(r'/(?:video|note|slides)/(\d{6,25})'),
    RegExp(r'[?&](?:modal_id|aweme_id|vid)=(\d{6,25})'),
  ];

  /// 从一段文字里拿出最可能的链接
  static String? extractUrl(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;

    // 优先取抖音相关域名的链接（分享文字里一般只有一个链接，但有的会带话题里的其他链接）
    for (final match in _urlReg.allMatches(trimmed)) {
      final url = _clean(match.group(0)!);
      if (_looksLikeDouyin(url)) return url;
    }
    final first = _urlReg.firstMatch(trimmed);
    if (first != null) return _clean(first.group(0)!);

    final bare = _bareDouyinReg.firstMatch(trimmed);
    if (bare != null) return 'https://${_clean(bare.group(0)!)}';

    return null;
  }

  /// 从任意字符串（分享文字、跳转地址）里提取抖音视频号
  static String? extractVideoId(String text) {
    for (final pattern in _videoIdPatterns) {
      final match = pattern.firstMatch(text);
      if (match != null) return match.group(1);
    }
    return null;
  }

  static Future<DouyinLinkResult> parse(String input) async {
    final text = input.trim();
    if (text.isEmpty) return const DouyinLinkResult();

    final rawUrl = extractUrl(text);

    // 1) 文字里直接带视频号，不用联网
    final directId = extractVideoId(text);
    if (directId != null) {
      return DouyinLinkResult(videoId: directId, rawUrl: rawUrl);
    }
    if (rawUrl == null) return const DouyinLinkResult();

    // 2) 长链接里直接带视频号
    final urlId = extractVideoId(rawUrl);
    if (urlId != null) {
      return DouyinLinkResult(videoId: urlId, rawUrl: rawUrl);
    }

    // 3) 短链：联网跟随重定向拿视频号，最多等 10 秒
    if (_looksLikeDouyin(rawUrl)) {
      String? resolvedId;
      try {
        resolvedId = await _followRedirects(rawUrl).timeout(const Duration(seconds: 10));
      } catch (_) {
        resolvedId = null;
      }
      return DouyinLinkResult(videoId: resolvedId, rawUrl: rawUrl);
    }

    return DouyinLinkResult(rawUrl: rawUrl);
  }

  static Future<String?> _followRedirects(String url) async {
    final client = http.Client();
    try {
      var current = Uri.parse(url);
      for (var hop = 0; hop < 5; hop++) {
        final idInCurrent = extractVideoId(current.toString());
        if (idInCurrent != null) return idInCurrent;

        final request = http.Request('GET', current)
          ..followRedirects = false
          ..headers['User-Agent'] = _ua
          ..headers['Accept'] = 'text/html,application/xhtml+xml,*/*';
        final response = await client.send(request).timeout(const Duration(seconds: 8));
        // 把响应体丢掉，释放连接；这里只关心状态码和 Location
        try {
          await response.stream.drain<void>().timeout(const Duration(seconds: 3));
        } catch (_) {
          // 忽略读取响应体的错误
        }

        final location = response.headers['location'];
        if (response.statusCode >= 300 && response.statusCode < 400 && location != null && location.isNotEmpty) {
          current = current.resolve(location);
          final idInNext = extractVideoId(current.toString());
          if (idInNext != null) return idInNext;
          continue;
        }
        break;
      }
      return null;
    } finally {
      client.close();
    }
  }

  static bool _looksLikeDouyin(String url) {
    final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    return host.endsWith('douyin.com') || host.endsWith('iesdouyin.com');
  }

  static String _clean(String url) {
    // 分享文字里链接后面常带中文标点或右括号，统一去掉
    var result = url.trim();
    while (result.isNotEmpty) {
      final last = result[result.length - 1];
      if ('.,;:!?)]}>'.contains(last)) {
        result = result.substring(0, result.length - 1);
      } else {
        break;
      }
    }
    return result;
  }
}
