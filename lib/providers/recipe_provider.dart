import 'package:flutter/foundation.dart';

import '../models/recipe.dart';
import '../services/database_helper.dart';

/// 一次导入的结果
class ImportOutcome {
  const ImportOutcome({required this.imported, required this.skipped});

  final int imported;
  final int skipped;
}

/// 全局菜谱状态：列表、搜索词、增删改、导入导出
class RecipeProvider extends ChangeNotifier {
  final DatabaseHelper _db = DatabaseHelper.instance;

  List<Recipe> _recipes = <Recipe>[];
  String _keyword = '';
  bool _loading = true;
  int _totalCount = 0;
  int _reloadSeq = 0;

  List<Recipe> get recipes => _recipes;
  String get keyword => _keyword;
  bool get loading => _loading;
  int get totalCount => _totalCount;

  Future<void> init() async {
    await _reload();
    _loading = false;
    notifyListeners();
  }

  Future<void> setKeyword(String value) async {
    if (value == _keyword) return;
    _keyword = value;
    await _reload();
  }

  /// 强制刷新（从备份页返回、导入了数据之后用）
  Future<void> reload() => _reload();

  Future<void> _reload() async {
    final seq = ++_reloadSeq;
    try {
      final rows = await _db.queryRecipes(keyword: _keyword);
      final total = await _db.countRecipes();
      if (seq != _reloadSeq) return; // 输入太快时丢弃过期结果，避免列表来回闪
      _recipes = rows;
      _totalCount = total;
      notifyListeners();
    } catch (e) {
      debugPrint('加载菜谱失败: $e');
    }
  }

  Future<void> add({
    required String name,
    String? videoId,
    required String rawLink,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.insertRecipe(
      Recipe(
        name: name,
        videoId: videoId,
        rawLink: rawLink,
        createdAt: now,
        updatedAt: now,
      ),
    );
    await _reload();
  }

  Future<void> update(
    Recipe old, {
    required String name,
    String? videoId,
    required String rawLink,
  }) async {
    await _db.updateRecipe(
      Recipe(
        id: old.id,
        name: name,
        videoId: videoId,
        rawLink: rawLink,
        createdAt: old.createdAt,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    await _reload();
  }

  Future<void> remove(int id) async {
    await _db.deleteRecipe(id);
    await _reload();
  }

  /// 导出用：拿全部菜谱（不受当前搜索词影响）
  Future<List<Recipe>> allRecipes() => _db.queryRecipes();

  /// 全部导入 / 部分导入：合并进现有数据，同名同链接的视为重复自动跳过
  Future<ImportOutcome> importMerge(List<Recipe> incoming) async {
    final existing = await _db.queryRecipes();
    final keys = existing.map((r) => r.dedupeKey).toSet();
    final now = DateTime.now().millisecondsSinceEpoch;
    final toInsert = <Recipe>[];
    var skipped = 0;

    for (final r in incoming) {
      final key = r.dedupeKey;
      if (keys.contains(key)) {
        skipped++;
        continue;
      }
      keys.add(key);
      toInsert.add(
        Recipe(
          name: r.name.trim(),
          videoId: r.videoId,
          rawLink: r.rawLink.trim(),
          createdAt: r.createdAt,
          updatedAt: now,
        ),
      );
    }

    if (toInsert.isNotEmpty) {
      await _db.insertMany(toInsert);
    }
    await _reload();
    return ImportOutcome(imported: toInsert.length, skipped: skipped);
  }

  /// 完整覆盖：清空现有数据，只保留文件里的
  Future<ImportOutcome> importReplace(List<Recipe> incoming) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final rows = incoming
        .map(
          (r) => Recipe(
            name: r.name.trim(),
            videoId: r.videoId,
            rawLink: r.rawLink.trim(),
            createdAt: r.createdAt,
            updatedAt: now,
          ),
        )
        .toList();
    await _db.replaceAll(rows);
    await _reload();
    return ImportOutcome(imported: rows.length, skipped: 0);
  }
}
