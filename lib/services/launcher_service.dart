import 'dart:io';

import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/video_item.dart';
import 'video_platforms.dart';

/// 打开链接的结果
class LaunchOutcome {
  /// 成功打开（对应 App 深链或系统路由成功），不需要提示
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
/// ① 点名包名 + App 深链（走 MainActivity 里自带的原生通道直接向目标 App 发 Intent，
///    不依赖 canLaunchUrl 的可见性判断，也不会被浏览器截走）
/// ② 不点名包名，直接发深链，交给系统
/// ③ 平台网页地址：先点名交给对应 App（走它自己的 App Links 逻辑），再交给系统（App 优先、浏览器兜底）
/// ④ 解析后的最终地址 / 原始链接：先按平台包名试，再交给系统
class LauncherService {
  LauncherService._();

  /// 与 android/.../MainActivity.kt 里注册的通道对应
  static const MethodChannel _channel = MethodChannel('hyperlink/launcher');

  static Future<LaunchOutcome> openVideo(VideoItem video) async {
    final platform = video.platform;
    final videoId = video.videoId;
    var appId = video.appId;

    // 老数据里可能没存 B 站 av 号，这里现场补一次（失败就继续用 BV 号试）
    if (platform == VideoPlatforms.bilibili &&
        (appId == null || appId.isEmpty) &&
        videoId != null &&
        videoId.startsWith('BV')) {
      appId = await VideoPlatforms.fetchBilibiliAid(videoId);
    }

    // 深链候选：优先用添加时已经保存下来的 App 直达链接；老数据没有就现场拼
    final appLinks = <String>[];
    final storedLink = video.appLink;
    if (storedLink != null && storedLink.isNotEmpty) {
      appLinks.add(storedLink);
    }
    for (final link in VideoPlatforms.appLinks(platform, videoId, appId: appId)) {
      if (!appLinks.contains(link)) appLinks.add(link);
    }
    final packages = <String>[];
    final storedPackage = video.appPackage;
    if (storedPackage != null && storedPackage.isNotEmpty) {
      packages.add(storedPackage);
    }
    for (final pkg in VideoPlatforms.appPackages(platform)) {
      if (!packages.contains(pkg)) packages.add(pkg);
    }

    // ① 点名包名 + App 深链
    for (final pkg in packages) {
      for (final link in appLinks) {
        if (await _openWithPackage(pkg, link)) {
          return const LaunchOutcome.success();
        }
      }
    }

    // ② 不点名包名，直接发深链
    for (final link in appLinks) {
      if (await _openUrl(link)) {
        return const LaunchOutcome.success();
      }
    }

    // ③ 平台网页地址：先点名交给对应 App，再交给系统
    final webUrl = VideoPlatforms.webLink(platform, videoId);
    if (webUrl != null) {
      for (final pkg in packages) {
        if (await _openWithPackage(pkg, webUrl)) {
          return const LaunchOutcome.success();
        }
      }
      if (await _openUrl(webUrl)) {
        return const LaunchOutcome.success();
      }
    }

    // ④ 解析后的最终地址 / 原始链接
    for (final raw in <String?>[video.resolvedUrl, video.rawLink]) {
      final url = _normalizeUrl(raw);
      if (url == null) continue;
      for (final pkg in packages) {
        if (await _openWithPackage(pkg, url)) {
          return const LaunchOutcome.success();
        }
      }
      if (await _openUrl(url)) {
        if (appLinks.isNotEmpty) {
          return const LaunchOutcome.fallback('手机上没有能打开该 App 跳转地址的应用（可能未安装对应 App），已用浏览器打开');
        }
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

  /// 点名包名打开：原生侧用 Intent.setPackage(pkg) 启动，App 没装或不认这个地址会返回 false
  static Future<bool> _openWithPackage(String package, String url) async {
    if (!Platform.isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('open', <String, Object?>{
        'url': url,
        'package': package,
      });
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  /// 不指定包名打开（系统 ACTION_VIEW：App 优先，浏览器兜底）；原生通道不行再退回 url_launcher
  static Future<bool> _openUrl(String url) async {
    if (Platform.isAndroid) {
      try {
        final ok = await _channel.invokeMethod<bool>('open', <String, Object?>{'url': url});
        if (ok == true) return true;
      } catch (_) {
        // 走下面的兜底
      }
    }
    try {
      return await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }
}
