import '../services/video_platforms.dart';

/// 导入去重键：同一分类 + 同标题 + 同链接 视为同一条视频
String buildVideoDedupeKey(String categoryName, String title, String rawLink) {
  return '${categoryName.trim().toLowerCase()}||${title.trim().toLowerCase()}||${rawLink.trim().toLowerCase()}';
}

/// 一条已保存的视频收藏
class VideoItem {
  const VideoItem({
    this.id,
    required this.categoryId,
    this.categoryName = '',
    required this.title,
    this.note = '',
    required this.platform,
    this.videoId,
    required this.rawLink,
    this.resolvedUrl,
    required this.createdAt,
    required this.updatedAt,
  });

  final int? id;
  final int categoryId;

  /// 所属分类名（联表查询时带出来，导入去重也用得上）
  final String categoryName;

  /// 用户自己起的标题
  final String title;

  /// 备注，可为空
  final String note;

  /// 平台标识，见 [VideoPlatforms]：douyin / bilibili / kuaishou / xiaohongshu / wechat / youtube / generic
  final String platform;

  /// 平台内的视频号，识别不出时为空
  final String? videoId;

  /// 从分享文字里抠出来的原始链接
  final String rawLink;

  /// 短链跟随跳转后的最终地址（可能为空）
  final String? resolvedUrl;

  final int createdAt;
  final int updatedAt;

  bool get hasNote => note.trim().isNotEmpty;
  bool get hasVideoId => videoId != null && videoId!.isNotEmpty;

  String get platformLabel => VideoPlatforms.label(platform);
  String get actionLabel => VideoPlatforms.actionLabel(platform);

  String get dedupeKey => buildVideoDedupeKey(categoryName, title, rawLink);

  DateTime get createdTime => DateTime.fromMillisecondsSinceEpoch(createdAt);

  factory VideoItem.fromMap(Map<String, Object?> map) {
    return VideoItem(
      id: map['id'] as int?,
      categoryId: map['category_id'] as int,
      categoryName: (map['category_name'] as String?) ?? '',
      title: map['title'] as String,
      note: (map['note'] as String?) ?? '',
      platform: (map['platform'] as String?) ?? VideoPlatforms.generic,
      videoId: map['video_id'] as String?,
      rawLink: map['raw_link'] as String,
      resolvedUrl: map['resolved_url'] as String?,
      createdAt: map['created_at'] as int,
      updatedAt: map['updated_at'] as int,
    );
  }

  /// 写库用。不带 id / category_name（自增主键和联表字段）
  Map<String, Object?> toMap() {
    final map = <String, Object?>{
      'category_id': categoryId,
      'title': title,
      'note': note,
      'platform': platform,
      'video_id': videoId,
      'raw_link': rawLink,
      'resolved_url': resolvedUrl,
      'created_at': createdAt,
      'updated_at': updatedAt,
    };
    if (id != null) {
      map['id'] = id;
    }
    return map;
  }
}

/// 备份文件里的一条视频（还没入库，分类只有名字没有 id）
class VideoDraft {
  const VideoDraft({
    required this.categoryName,
    required this.title,
    this.note = '',
    required this.platform,
    this.videoId,
    required this.rawLink,
    this.resolvedUrl,
    required this.createdAt,
  });

  final String categoryName;
  final String title;
  final String note;
  final String platform;
  final String? videoId;
  final String rawLink;
  final String? resolvedUrl;
  final int createdAt;

  String get platformLabel => VideoPlatforms.label(platform);
  String get actionLabel => VideoPlatforms.actionLabel(platform);
  String get dedupeKey => buildVideoDedupeKey(categoryName, title, rawLink);
  DateTime get createdTime => DateTime.fromMillisecondsSinceEpoch(createdAt);
}
