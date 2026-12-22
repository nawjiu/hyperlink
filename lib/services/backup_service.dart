import 'dart:convert';

import '../models/video_item.dart';
import 'video_platforms.dart';

/// 备份文件解析结果
class BackupData {
  const BackupData({
    required this.drafts,
    required this.invalidCount,
    this.error,
  });

  final List<VideoDraft> drafts;

  /// 文件里格式不对、被忽略的条目数
  final int invalidCount;

  /// 不为空时表示整个文件都不能用
  final String? error;

  bool get ok => error == null;
  int get videoCount => drafts.length;

  int get categoryCount =>
      drafts.map((d) => d.categoryName.trim().toLowerCase()).toSet().length;
}

/// 备份文件的编码 / 解码。
///
/// 当前格式（format 2，.json）：
/// {
///   "app": "hyperlink",
///   "format": 2,
///   "exportedAt": "2026-12-22T12:00:00.000Z",
///   "categoryCount": 2,
///   "count": 3,
///   "categories": [
///     {
///       "name": "做菜",
///       "videos": [
///         {"title": "番茄炒蛋", "note": "先炒蛋再炒番茄", "platform": "douyin",
///          "videoId": "7123...", "rawLink": "https://v.douyin.com/xxx/", "resolvedUrl": null, "createdAt": 1766400000000}
///       ]
///     }
///   ]
/// }
///
/// 同时兼容旧版「菜谱本」「片单」的备份（顶层是 recipes 数组 / categories 数组）以及「纯对象数组」的简化格式。
class BackupService {
  BackupService._();

  static const int formatVersion = 2;
  static const String defaultCategory = '导入的收藏';
  static const String legacyCategory = '旧版备份';

  static String encode(Map<String, List<VideoItem>> groupedByCategory) {
    final categories = <Map<String, Object?>>[];
    var total = 0;

    groupedByCategory.forEach((name, videos) {
      total += videos.length;
      categories.add(<String, Object?>{
        'name': name,
        'videos': videos
            .map(
              (v) => <String, Object?>{
                'title': v.title,
                'note': v.note,
                'platform': v.platform,
                'videoId': v.videoId,
                'appId': v.appId,
                'appLink': v.appLink,
                'appPackage': v.appPackage,
                'appLabel': v.appLabel,
                'rawLink': v.rawLink,
                'resolvedUrl': v.resolvedUrl,
                'createdAt': v.createdAt,
              },
            )
            .toList(),
      });
    });

    final payload = <String, Object?>{
      'app': 'hyperlink',
      'format': formatVersion,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'categoryCount': categories.length,
      'count': total,
      'categories': categories,
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  static BackupData decode(String text) {
    var source = text.trim();
    if (source.startsWith('\uFEFF')) source = source.substring(1).trim();
    if (source.isEmpty) {
      return const BackupData(drafts: [], invalidCount: 0, error: '文件是空的');
    }

    Object? data;
    try {
      data = jsonDecode(source);
    } catch (_) {
      return const BackupData(
        drafts: [],
        invalidCount: 0,
        error: '这个文件不是 Hyperlink 的备份文件（内容解析失败）',
      );
    }

    final drafts = <VideoDraft>[];
    var invalid = 0;
    final now = DateTime.now().millisecondsSinceEpoch;

    if (data is Map && data['categories'] is List) {
      // 新版格式：分类分组
      for (final catRaw in data['categories'] as List) {
        var categoryName = defaultCategory;
        List<Object?> videos = const <Object?>[];
        if (catRaw is Map) {
          final n = catRaw['name'];
          if (n is String && n.trim().isNotEmpty) categoryName = n.trim();
          if (catRaw['videos'] is List) videos = catRaw['videos'] as List;
        } else if (catRaw is List) {
          videos = catRaw;
        } else {
          invalid++;
          continue;
        }
        for (final v in videos) {
          final draft = _parseVideo(v, categoryName, now);
          if (draft == null) {
            invalid++;
          } else {
            drafts.add(draft);
          }
        }
      }
    } else if (data is Map && data['recipes'] is List) {
      // 旧版菜谱本备份
      for (final r in data['recipes'] as List) {
        if (r is! Map) {
          invalid++;
          continue;
        }
        final map = Map<String, Object?>.from(r);
        map['title'] ??= map['name'];
        map['note'] ??= '';
        if (map['platform'] == null) {
          final link = (map['rawLink'] ?? '').toString();
          map['platform'] = link.contains('douyin') ? VideoPlatforms.douyin : VideoPlatforms.generic;
        }
        final draft = _parseVideo(map, legacyCategory, now);
        if (draft == null) {
          invalid++;
        } else {
          drafts.add(draft);
        }
      }
    } else if (data is List) {
      // 纯视频数组的简化格式
      for (final r in data) {
        if (r is! Map) {
          invalid++;
          continue;
        }
        final cat = r['category'];
        final categoryName = cat is String && cat.trim().isNotEmpty ? cat.trim() : defaultCategory;
        final draft = _parseVideo(r, categoryName, now);
        if (draft == null) {
          invalid++;
        } else {
          drafts.add(draft);
        }
      }
    } else {
      return const BackupData(
        drafts: [],
        invalidCount: 0,
        error: '这个文件里没有列表数据，请选择 Hyperlink 导出的 .json 备份文件',
      );
    }

    if (drafts.isEmpty) {
      return BackupData(
        drafts: const [],
        invalidCount: invalid,
        error: invalid > 0 ? '文件里没有一条格式正确的收藏（至少要有标题和链接）' : '文件里没有收藏内容',
      );
    }

    return BackupData(drafts: drafts, invalidCount: invalid);
  }

  static VideoDraft? _parseVideo(Object? raw, String categoryName, int now) {
    if (raw is! Map) return null;

    final titleRaw = raw['title'] ?? raw['name'];
    final linkRaw = raw['rawLink'] ?? raw['link'] ?? raw['url'];
    final title = titleRaw is String ? titleRaw.trim() : '';
    final rawLink = linkRaw is String ? linkRaw.trim() : '';
    if (title.isEmpty || rawLink.isEmpty) return null;

    final noteRaw = raw['note'];
    final note = noteRaw is String ? noteRaw.trim() : '';

    final platformRaw = raw['platform'];
    var platform = platformRaw is String && VideoPlatforms.isKnown(platformRaw)
        ? platformRaw
        : VideoPlatforms.generic;
    if (platform == VideoPlatforms.generic && rawLink.toLowerCase().startsWith('http')) {
      final detected = VideoPlatforms.platformOfUrl(rawLink);
      if (detected != VideoPlatforms.generic) platform = detected;
    }

    final videoIdRaw = raw['videoId'] ?? raw['video_id'];
    final videoId = videoIdRaw is String && videoIdRaw.trim().isNotEmpty ? videoIdRaw.trim() : null;

    final appIdRaw = raw['appId'] ?? raw['app_id'];
    final appId = appIdRaw is String && appIdRaw.trim().isNotEmpty ? appIdRaw.trim() : null;

    final appLinkRaw = raw['appLink'] ?? raw['app_link'];
    final appLink = appLinkRaw is String && appLinkRaw.trim().isNotEmpty ? appLinkRaw.trim() : null;

    final appPackageRaw = raw['appPackage'] ?? raw['app_package'];
    final appPackage = appPackageRaw is String && appPackageRaw.trim().isNotEmpty ? appPackageRaw.trim() : null;

    final appLabelRaw = raw['appLabel'] ?? raw['app_label'];
    final appLabel = appLabelRaw is String && appLabelRaw.trim().isNotEmpty ? appLabelRaw.trim() : null;

    final resolvedRaw = raw['resolvedUrl'] ?? raw['resolved_url'];
    final resolvedUrl = resolvedRaw is String && resolvedRaw.trim().isNotEmpty ? resolvedRaw.trim() : null;

    final createdRaw = raw['createdAt'] ?? raw['created_at'];
    var createdAt = now;
    if (createdRaw is int && createdRaw > 0) {
      createdAt = createdRaw;
    } else if (createdRaw is String) {
      final parsed = DateTime.tryParse(createdRaw);
      if (parsed != null) createdAt = parsed.millisecondsSinceEpoch;
    }

    return VideoDraft(
      categoryName: categoryName,
      title: title.length > 80 ? title.substring(0, 80) : title,
      note: note.length > 1000 ? note.substring(0, 1000) : note,
      platform: platform,
      videoId: videoId,
      appId: appId,
      appLink: appLink,
      appPackage: appPackage,
      appLabel: appLabel,
      rawLink: rawLink,
      resolvedUrl: resolvedUrl,
      createdAt: createdAt,
    );
  }
}
