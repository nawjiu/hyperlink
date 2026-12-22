import 'package:flutter/foundation.dart';

import '../models/category.dart';
import '../models/video_item.dart';
import '../services/database_helper.dart';

/// 一次导入的结果
class ImportOutcome {
  const ImportOutcome({
    required this.importedVideos,
    required this.skippedVideos,
    required this.addedCategories,
  });

  final int importedVideos;
  final int skippedVideos;
  final int addedCategories;
}

/// 全局数据状态：分类列表 + 视频的增删改 + 导入导出
class CollectionProvider extends ChangeNotifier {
  final DatabaseHelper _db = DatabaseHelper.instance;

  List<VideoCategory> _categories = <VideoCategory>[];
  bool _loading = true;
  int _categorySeq = 0;

  List<VideoCategory> get categories => _categories;
  bool get loading => _loading;

  int get totalVideos => _categories.fold<int>(0, (sum, c) => sum + c.videoCount);

  /// 分类名是否已存在（忽略大小写和首尾空格），exceptId 用于重命名时排除自己
  bool categoryNameExists(String name, {int? exceptId}) {
    final key = name.trim().toLowerCase();
    return _categories.any((c) => c.id != exceptId && c.name.trim().toLowerCase() == key);
  }

  Future<void> init() async {
    await reloadCategories();
    _loading = false;
    notifyListeners();
  }

  Future<void> reloadCategories() async {
    final seq = ++_categorySeq;
    try {
      final rows = await _db.queryCategories();
      if (seq != _categorySeq) return; // 丢弃过期结果
      _categories = rows;
      notifyListeners();
    } catch (e) {
      debugPrint('加载分类失败: $e');
    }
  }

  VideoCategory? categoryById(int id) {
    for (final c in _categories) {
      if (c.id == id) return c;
    }
    return null;
  }

  // ------------------------------------------------------------ 分类增删改

  Future<int> addCategory(String name) async {
    final id = await _db.insertCategory(name.trim());
    await reloadCategories();
    return id;
  }

  Future<void> renameCategory(int id, String name) async {
    await _db.updateCategoryName(id, name.trim());
    await reloadCategories();
  }

  Future<void> deleteCategory(int id) async {
    await _db.deleteCategory(id);
    await reloadCategories();
  }

  // ------------------------------------------------------------ 视频查询

  Future<List<VideoItem>> videosOf(int categoryId, {String keyword = ''}) {
    return _db.queryVideos(categoryId: categoryId, keyword: keyword);
  }

  /// 全部分类一起搜（标题 / 备注）
  Future<List<VideoItem>> searchAll(String keyword) {
    return _db.queryVideos(keyword: keyword);
  }

  Future<List<VideoItem>> allVideos() => _db.queryVideos();

  /// 按分类 id 分组（导出勾选用）
  Future<Map<int, List<VideoItem>>> videosGroupedByCategoryId() async {
    final all = await _db.queryVideos();
    final map = <int, List<VideoItem>>{};
    for (final v in all) {
      map.putIfAbsent(v.categoryId, () => <VideoItem>[]).add(v);
    }
    return map;
  }

  // ------------------------------------------------------------ 视频增删改

  Future<int> addVideo({
    required int categoryId,
    required String title,
    required String note,
    required String platform,
    String? videoId,
    String? appId,
    String? appLink,
    String? appPackage,
    String? appLabel,
    required String rawLink,
    String? resolvedUrl,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final id = await _db.insertVideo(
      VideoItem(
        categoryId: categoryId,
        title: title.trim(),
        note: note.trim(),
        platform: platform,
        videoId: videoId,
        appId: appId,
        appLink: appLink,
        appPackage: appPackage,
        appLabel: appLabel,
        rawLink: rawLink.trim(),
        resolvedUrl: resolvedUrl,
        createdAt: now,
        updatedAt: now,
      ),
    );
    await reloadCategories(); // 刷新分类里的视频数量
    return id;
  }

  Future<void> updateVideo(
    VideoItem old, {
    required int categoryId,
    required String title,
    required String note,
    required String platform,
    String? videoId,
    String? appId,
    String? appLink,
    String? appPackage,
    String? appLabel,
    required String rawLink,
    String? resolvedUrl,
  }) async {
    await _db.updateVideo(
      VideoItem(
        id: old.id,
        categoryId: categoryId,
        title: title.trim(),
        note: note.trim(),
        platform: platform,
        videoId: videoId,
        appId: appId,
        appLink: appLink,
        appPackage: appPackage,
        appLabel: appLabel,
        rawLink: rawLink.trim(),
        resolvedUrl: resolvedUrl,
        createdAt: old.createdAt,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    await reloadCategories(); // 可能换了分类，两边的数量都要刷新
  }

  Future<void> deleteVideo(int id) async {
    await _db.deleteVideo(id);
    await reloadCategories();
  }

  // ------------------------------------------------------------ 导出 / 导入

  /// 导出用：按分类分组（没有视频的空分类也保留）
  Future<Map<String, List<VideoItem>>> exportGrouped() async {
    final cats = await _db.queryCategories();
    final all = await _db.queryVideos();
    final map = <String, List<VideoItem>>{
      for (final c in cats) c.name: <VideoItem>[],
    };
    for (final v in all) {
      map.putIfAbsent(v.categoryName, () => <VideoItem>[]).add(v);
    }
    return map;
  }

  /// 全部导入 / 部分导入：按分类合并进现有数据；同分类、同标题、同链接的视为重复自动跳过；
  /// 文件里出现但手机里没有的分类会自动创建。
  Future<ImportOutcome> importMerge(List<VideoDraft> drafts) async {
    final db = await _db.database;
    var imported = 0;
    var skipped = 0;
    var addedCategories = 0;

    await db.transaction((txn) async {
      final catRows = await txn.query('categories', columns: ['id', 'name']);
      final nameToId = <String, int>{};
      for (final r in catRows) {
        nameToId[(r['name'] as String).trim().toLowerCase()] = r['id'] as int;
      }

      final existingRows = await txn.rawQuery('''
        SELECT c.name AS category_name, v.title AS title, v.raw_link AS raw_link
        FROM videos v JOIN categories c ON c.id = v.category_id
      ''');
      final keys = existingRows
          .map(
            (r) => buildVideoDedupeKey(
              (r['category_name'] as String?) ?? '',
              (r['title'] as String?) ?? '',
              (r['raw_link'] as String?) ?? '',
            ),
          )
          .toSet();

      final now = DateTime.now().millisecondsSinceEpoch;
      for (final d in drafts) {
        final catName = d.categoryName.trim().isEmpty ? '未分类' : d.categoryName.trim();
        final catKey = catName.toLowerCase();
        var categoryId = nameToId[catKey];
        if (categoryId == null) {
          categoryId = await txn.insert('categories', <String, Object?>{
            'name': catName,
            'created_at': now,
          });
          nameToId[catKey] = categoryId;
          addedCategories++;
        }

        final key = buildVideoDedupeKey(catName, d.title, d.rawLink);
        if (keys.contains(key)) {
          skipped++;
          continue;
        }
        keys.add(key);
        await txn.insert('videos', <String, Object?>{
          'category_id': categoryId,
          'title': d.title.trim(),
          'note': d.note.trim(),
          'platform': d.platform,
          'video_id': d.videoId,
          'app_id': d.appId,
          'app_link': d.appLink,
          'app_package': d.appPackage,
          'app_label': d.appLabel,
          'raw_link': d.rawLink.trim(),
          'resolved_url': d.resolvedUrl,
          'created_at': d.createdAt,
          'updated_at': now,
        });
        imported++;
      }
    });

    await reloadCategories();
    return ImportOutcome(
      importedVideos: imported,
      skippedVideos: skipped,
      addedCategories: addedCategories,
    );
  }

  /// 完整覆盖：清空现有全部分类和视频，只保留文件里的
  Future<ImportOutcome> importReplace(List<VideoDraft> drafts) async {
    final db = await _db.database;
    var imported = 0;
    var addedCategories = 0;
    final now = DateTime.now().millisecondsSinceEpoch;

    await db.transaction((txn) async {
      await txn.delete('videos');
      await txn.delete('categories');

      final nameToId = <String, int>{};
      for (final d in drafts) {
        final catName = d.categoryName.trim().isEmpty ? '未分类' : d.categoryName.trim();
        final catKey = catName.toLowerCase();
        var categoryId = nameToId[catKey];
        if (categoryId == null) {
          categoryId = await txn.insert('categories', <String, Object?>{
            'name': catName,
            'created_at': now,
          });
          nameToId[catKey] = categoryId;
          addedCategories++;
        }
        await txn.insert('videos', <String, Object?>{
          'category_id': categoryId,
          'title': d.title.trim(),
          'note': d.note.trim(),
          'platform': d.platform,
          'video_id': d.videoId,
          'app_id': d.appId,
          'app_link': d.appLink,
          'app_package': d.appPackage,
          'app_label': d.appLabel,
          'raw_link': d.rawLink.trim(),
          'resolved_url': d.resolvedUrl,
          'created_at': d.createdAt,
          'updated_at': now,
        });
        imported++;
      }
    });

    await reloadCategories();
    return ImportOutcome(
      importedVideos: imported,
      skippedVideos: 0,
      addedCategories: addedCategories,
    );
  }
}
