/// 一条菜谱记录：菜名 + 抖音视频信息，全部存在手机本地 SQLite 里。
class Recipe {
  const Recipe({
    this.id,
    required this.name,
    this.videoId,
    required this.rawLink,
    required this.createdAt,
    required this.updatedAt,
  });

  /// 本地自增主键；导入时还没入库，所以可为空
  final int? id;

  /// 用户自己起的菜名，也是搜索用的关键词
  final String name;

  /// 从抖音链接里解析出来的视频号；没识别出来时为空，打开时走浏览器兜底
  final String? videoId;

  /// 用户粘贴的原始抖音分享内容（或其中的链接）
  final String rawLink;

  final int createdAt;
  final int updatedAt;

  bool get hasVideoId => videoId != null && videoId!.isNotEmpty;

  DateTime get createdTime => DateTime.fromMillisecondsSinceEpoch(createdAt);

  /// 导入去重用的键：同名 + 同链接视为同一道菜
  String get dedupeKey => '${name.trim()}||${rawLink.trim().toLowerCase()}';

  factory Recipe.fromMap(Map<String, Object?> map) {
    return Recipe(
      id: map['id'] as int?,
      name: map['name'] as String,
      videoId: map['video_id'] as String?,
      rawLink: map['raw_link'] as String,
      createdAt: map['created_at'] as int,
      updatedAt: map['updated_at'] as int,
    );
  }

  Map<String, Object?> toMap() {
    final map = <String, Object?>{
      'name': name,
      'video_id': videoId,
      'raw_link': rawLink,
      'created_at': createdAt,
      'updated_at': updatedAt,
    };
    if (id != null) {
      map['id'] = id;
    }
    return map;
  }
}
