import 'package:url_launcher/url_launcher.dart';

import '../models/recipe.dart';
import 'douyin_parser.dart';

/// 打开一条菜谱对应的抖音视频的结果
class LaunchOutcome {
  /// 直接成功打开抖音，不需要额外提示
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

/// 三级兜底跳转：抖音 App 直达 → 抖音网页 → 原始分享链接（浏览器）
class LauncherService {
  LauncherService._();

  /// 抖音 App 里视频详情页的 scheme
  static const String _douyinScheme = 'snssdk1128://aweme/detail/';

  static Future<LaunchOutcome> openRecipe(Recipe recipe) async {
    if (recipe.hasVideoId) {
      final id = recipe.videoId!;

      // ① 抖音 App，直接进这个视频
      if (await _tryLaunch('$_douyinScheme$id')) {
        return const LaunchOutcome.success();
      }

      // ② 抖音视频网页（手机装了抖音时，系统通常会用抖音打开）
      if (await _tryLaunch('https://www.douyin.com/video/$id')) {
        return const LaunchOutcome.fallback('已为你打开视频页面');
      }
    }

    // ③ 原始分享链接，交给浏览器/系统处理
    final raw = DouyinParser.extractUrl(recipe.rawLink) ?? recipe.rawLink.trim();
    if (raw.isNotEmpty) {
      final url = raw.startsWith('http') ? raw : 'https://$raw';
      if (await _tryLaunch(url)) {
        return const LaunchOutcome.fallback('已用浏览器打开，如果没跳到视频，可以在浏览器里继续打开');
      }
    }

    return const LaunchOutcome.failure('手机里没有能打开这个链接的应用（可能没装抖音，也没有浏览器）');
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
