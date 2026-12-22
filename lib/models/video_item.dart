import '../services/video_platforms.dart';

/// 导入去重键：同一分类 + 同标题 + 同链接 视为同一条收藏
String buildVideoDedupeKey(String categoryName, String title, String rawLink) {
  return '${categoryName.trim().toLowerCase()}||${title.trim().toLowerCase()}||${rawLink.trim().toLowerCase()}';
}

/// 一条已保存的链接收藏（视频、帖子、文章都行）
class VideoItem {
  const VideoItem({
    this.id,
    required this.categoryId,
    this.categoryName = '',
    required this.title,
    this.note = '',
    required this.platform,
    this.videoId,
    this.appId,
    this.appLink,
    this.appPackage,
    this.appLabel,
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

  /// 平台标识，见 [VideoPlatforms]：douyin / bilibili / kuaishou / xiaohongshu / wechat / youtube / zhihu / weibo / generic
  final String platform;

  /// 平台内内容 id（抖音 aweme id、B 站 BV 号、知乎 answer:xx、YouTube 11 位 id…），识别不出时为空
  final String? videoId;

  /// App 深链要用的辅助 id（B 站：av 数字号）
  final String? appId;

  /// 添加时保存下来的 App 直达链接（如 `bilibili://video/123456`），点开时优先用它
  final String? appLink;

  /// 与 appLink 配套的目标 App 包名（规则外网页从页面里挖到的）
  final String? appPackage;

  /// 目标 App 显示名（系统应用名，如「抖省省」）；用来在卡片上显示「去抖省省看」
  final String? appLabel;

  /// 从分享文字里抠出来的原始链接
  final String rawLink;

  /// 短链跟随跳转后的最终地址（可能为空）
  final String? resolvedUrl;

  final int createdAt;
  final int updatedAt;

  bool get hasNote => note.trim().isNotEmpty;
  bool get hasVideoId => videoId != null && videoId!.isNotEmpty;

  String get platformLabel {
    final l = appLabel?.trim() ?? '';
    if (platform == VideoPlatforms.generic && l.isNotEmpty) return l;
    if (platform == VideoPlatforms.generic && appPackage != null && appPackage!.isNotEmpty) return 'App';
    return VideoPlatforms.label(platform);
  }

  String get actionLabel {
    final l = appLabel?.trim() ?? '';
    if (platform == VideoPlatforms.generic && l.isNotEmpty) return '去${l}看';
    if (platform == VideoPlatforms.generic && appLink != null && appLink!.isNotEmpty) return '打开 App';
    return VideoPlatforms.actionLabel(platform);
  }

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
      appId: map['app_id'] as String?,
      appLink: map['app_link'] as String?,
      appPackage: map['app_package'] as String?,
      appLabel: map['app_label'] as String?,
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
      'app_id': appId,
      'app_link': appLink,
      'app_package': appPackage,
      'app_label': appLabel,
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

/// 备份文件里的一条收藏（还没入库，分类只有名字没有 id）
class VideoDraft {
  const VideoDraft({
    required this.categoryName,
    required this.title,
    this.note = '',
    required this.platform,
    this.videoId,
    this.appId,
    this.appLink,
    this.appPackage,
    this.appLabel,
    required this.rawLink,
    this.resolvedUrl,
    required this.createdAt,
  });

  final String categoryName;
  final String title;
  final String note;
  final String platform;
  final String? videoId;
  final String? appId;
  final String? appLink;
  final String? appPackage;
  final String? appLabel;
  final String rawLink;
  final String? resolvedUrl;
  final int createdAt;

  String get platformLabel {
    final l = appLabel?.trim() ?? '';
    if (platform == VideoPlatforms.generic && l.isNotEmpty) return l;
    if (platform == VideoPlatforms.generic && appPackage != null && appPackage!.isNotEmpty) return 'App';
    return VideoPlatforms.label(platform);
  }

  String get actionLabel {
    final l = appLabel?.trim() ?? '';
    if (platform == VideoPlatforms.generic && l.isNotEmpty) return '去${l}看';
    if (platform == VideoPlatforms.generic && appLink != null && appLink!.isNotEmpty) return '打开 App';
    return VideoPlatforms.actionLabel(platform);
  }
  String get dedupeKey => buildVideoDedupeKey(categoryName, title, rawLink);
  DateTime get createdTime => DateTime.fromMillisecondsSinceEpoch(createdAt);
}
