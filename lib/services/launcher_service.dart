import 'package:url_launcher/url_launcher.dart';

import '../models/video_item.dart';
import 'video_platforms.dart';

/// 打开视频的结果
class LaunchOutcome {
  /// 直接成功打开对应 App，不需要额外提示
  const LaunchOutcome.success()
      : ok = true,
        message = null;

  /// 降级打开成功（例如用浏览器打开），给用户一句提示
  const LaunchOutcome.fallback(this.message) : ok = true;

  /// 完全打不开
  const LaunchOutcome.failure(this.message) : ok = false;

  final bool ok;
  final String? message;
}

/// 打开收藏的视频：对应 App 直达 → 平台网页 → 最终地址 → 原始链接（浏览器）
class LauncherService {
  LauncherService._();

  static Future<LaunchOutcome> openVideo(VideoItem video) async {
    final id = video.videoId;
    final platform = video.platform;

    // ① 对应 App 的 scheme，直接进这个视频
    final appUrl = VideoPlatforms.appLink(platform, id);
    if (appUrl != null && await _tryLaunch(appUrl)) {
      return const LaunchOutcome.success();
    }

    // ② 平台网页版（装了对应 App 时，系统一般也会用 App 打开）
    final webUrl = VideoPlatforms.webLink(platform, id);
    if (webUrl != null && await _tryLaunch(webUrl)) {
      return LaunchOutcome.fallback('已为你打开${VideoPlatforms.label(platform)}页面');
    }

    // ③ 短链解析后的最终地址，再不行用原始链接，交给浏览器/系统处理
    final candidates = <String?>[video.resolvedUrl, video.rawLink];
    for (final raw in candidates) {
      final url = _normalizeUrl(raw);
      if (url == null) continue;
      if (await _tryLaunch(url)) {
        return const LaunchOutcome.fallback('已用浏览器打开，如果没跳到视频，可以在浏览器里继续打开');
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
