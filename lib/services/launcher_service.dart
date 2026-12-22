import 'package:url_launcher/url_launcher.dart';

import '../models/video_item.dart';
import 'video_platforms.dart';

/// 打开链接的结果
class LaunchOutcome {
  /// 成功打开（可能是对应 App 的深链，也可能是系统把网页地址交给了对应 App），不需要提示
  const LaunchOutcome.success()
      : ok = true,
        message = null;

  /// 降级打开成功，给用户一句提示
  const LaunchOutcome.fallback(this.message) : ok = true;

  /// 完全打不开
  const LaunchOutcome.failure(this.message) : ok = false;

  final bool ok;
  final String? message;
}

/// 打开收藏的链接，尽量直达对应 App：
/// ① 平台 App 的 scheme 候选（逐个尝试）
/// ② 平台网页版地址（ACTION_VIEW 发出：装了对应 App 且支持 App Links 时系统会直接用 App 打开）
/// ③ 短链解析后的最终地址 → 原始链接（交给系统 / 浏览器兜底）
class LauncherService {
  LauncherService._();

  static Future<LaunchOutcome> openVideo(VideoItem video) async {
    final platform = video.platform;

    // ① 对应 App 的深链，可能有多个候选（比如 B 站先试 av 号再试 BV 号）
    for (final url in VideoPlatforms.appLinks(platform, video.videoId, appId: video.appId)) {
      if (await _tryLaunch(url)) {
        return const LaunchOutcome.success();
      }
    }

    // ② 平台网页版（系统路由：对应 App 优先，其次浏览器）
    final webUrl = VideoPlatforms.webLink(platform, video.videoId);
    if (webUrl != null && await _tryLaunch(webUrl)) {
      return const LaunchOutcome.success();
    }

    // ③ 解析后的最终地址 / 原始链接
    for (final raw in <String?>[video.resolvedUrl, video.rawLink]) {
      final url = _normalizeUrl(raw);
      if (url == null) continue;
      if (await _tryLaunch(url)) {
        return const LaunchOutcome.fallback('已打开链接；如果没跳到对应 App，可以在打开的页面里继续前往');
      }
    }

    return const LaunchOutcome.failure('手机里没有能打开这个链接的应用（可能没装对应 App，也没有浏览器）');
  }

  static String? _normalizeUrl(String? raw) {
    if (raw == null) return null;
    final url = VideoPlatforms.extractUrl(raw) ?? raw.trim();
    if (url.isEmpty) return null;
    return url.startsWith('http') ? url : 'https://$url';
  }

  static Future<bool> _tryLaunch(String url) async {
    try {
      final uri = Uri.parse(url);
      if (!await canLaunchUrl(uri)) return false;
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }
}
