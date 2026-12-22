/// 视频分类（例如：做菜、教程、想看）
class VideoCategory {
  const VideoCategory({
    required this.id,
    required this.name,
    required this.createdAt,
    this.videoCount = 0,
  });

  final int id;
  final String name;
  final int createdAt;

  /// 分类下的视频数量（列表查询时由 SQL 统计出来）
  final int videoCount;

  factory VideoCategory.fromMap(Map<String, Object?> map) {
    return VideoCategory(
      id: map['id'] as int,
      name: map['name'] as String,
      createdAt: map['created_at'] as int,
      videoCount: (map['video_count'] as int?) ?? 0,
    );
  }
}
