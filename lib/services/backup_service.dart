import 'dart:convert';

import '../models/recipe.dart';

/// 备份文件解析结果
class BackupParseResult {
  const BackupParseResult({
    required this.items,
    required this.invalidCount,
    this.error,
  });

  final List<Recipe> items;

  /// 文件里格式不对、被忽略的条目数
  final int invalidCount;

  /// 不为空时表示整个文件都不能用
  final String? error;

  bool get ok => error == null;
}

/// 备份文件的编码 / 解码。
///
/// 文件格式（.json）：
/// {
///   "app": "caipuben",
///   "format": 1,
///   "exportedAt": "2026-12-22T11:00:00.000Z",
///   "count": 2,
///   "recipes": [
///     {"name": "番茄炒蛋", "videoId": "7123...", "rawLink": "https://v.douyin.com/xxx/", "createdAt": 1766400000000}
///   ]
/// }
class BackupService {
  BackupService._();

  static const int formatVersion = 1;

  static String encode(List<Recipe> recipes) {
    final payload = <String, Object?>{
      'app': 'caipuben',
      'format': formatVersion,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'count': recipes.length,
      'recipes': recipes
          .map(
            (r) => <String, Object?>{
              'name': r.name,
              'videoId': r.videoId,
              'rawLink': r.rawLink,
              'createdAt': r.createdAt,
            },
          )
          .toList(),
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  /// 宽松解析：既认菜谱本导出的完整格式，也认「只有对象数组」的简化格式，
  /// 方便别人手工做一份清单或者用别的工具拼出来。
  static BackupParseResult decode(String text) {
    var source = text.trim();
    if (source.startsWith('\uFEFF')) {
      source = source.substring(1).trim();
    }
    if (source.isEmpty) {
      return const BackupParseResult(items: [], invalidCount: 0, error: '文件是空的');
    }

    Object? data;
    try {
      data = jsonDecode(source);
    } catch (_) {
      return const BackupParseResult(
        items: [],
        invalidCount: 0,
        error: '这个文件不是菜谱本的备份文件（内容解析失败）',
      );
    }

    Object? list;
    if (data is Map) {
      list = data['recipes'];
    } else if (data is List) {
      list = data;
    }
    if (list is! List) {
      return const BackupParseResult(
        items: [],
        invalidCount: 0,
        error: '这个文件里没有菜谱列表，请选择菜谱本导出的 .json 备份文件',
      );
    }

    final items = <Recipe>[];
    var invalid = 0;
    final now = DateTime.now().millisecondsSinceEpoch;

    for (final raw in list) {
      if (raw is! Map) {
        invalid++;
        continue;
      }
      final nameRaw = raw['name'];
      final linkRaw = raw['rawLink'] ?? raw['link'] ?? raw['url'];
      final name = nameRaw is String ? nameRaw.trim() : '';
      final rawLink = linkRaw is String ? linkRaw.trim() : '';
      if (name.isEmpty || rawLink.isEmpty) {
        invalid++;
        continue;
      }

      final videoIdRaw = raw['videoId'] ?? raw['video_id'];
      final videoId = videoIdRaw is String && videoIdRaw.trim().isNotEmpty ? videoIdRaw.trim() : null;

      final createdAtRaw = raw['createdAt'] ?? raw['created_at'];
      var createdAt = now;
      if (createdAtRaw is int && createdAtRaw > 0) {
        createdAt = createdAtRaw;
      } else if (createdAtRaw is String) {
        final parsed = DateTime.tryParse(createdAtRaw);
        if (parsed != null) createdAt = parsed.millisecondsSinceEpoch;
      }

      items.add(
        Recipe(
          name: name.length > 60 ? name.substring(0, 60) : name,
          videoId: videoId,
          rawLink: rawLink,
          createdAt: createdAt,
          updatedAt: now,
        ),
      );
    }

    if (items.isEmpty) {
      return BackupParseResult(
        items: const [],
        invalidCount: invalid,
        error: invalid > 0 ? '文件里没有一条格式正确的菜谱（需要包含菜名和链接）' : '文件里没有菜谱',
      );
    }

    return BackupParseResult(items: items, invalidCount: invalid);
  }
}
