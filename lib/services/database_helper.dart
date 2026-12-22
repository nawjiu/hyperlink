import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/category.dart';
import '../models/video_item.dart';

/// 本地 SQLite 封装：categories（分类）+ videos（收藏的视频）两张表，数据只存在本机。
class DatabaseHelper {
  DatabaseHelper._();

  static final DatabaseHelper instance = DatabaseHelper._();

  static const String _dbName = 'piandan.db';
  static const int _dbVersion = 5;
  static const String _catTable = 'categories';
  static const String _videoTable = 'videos';

  /// 查视频时统一联表带上分类名
  static const String _videoSelect = '''
    SELECT v.id, v.category_id, c.name AS category_name, v.title, v.note, v.platform,
           v.video_id, v.app_id, v.app_link, v.app_package, v.app_label, v.raw_link, v.resolved_url, v.created_at, v.updated_at
    FROM videos v
    JOIN categories c ON c.id = v.category_id
  ''';

  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    _db = await _open();
    return _db!;
  }

  Future<Database> _open() async {
    final dir = await getDatabasesPath();
    return openDatabase(
      p.join(dir, _dbName),
      version: _dbVersion,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE $_catTable (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            created_at INTEGER NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE $_videoTable (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            category_id INTEGER NOT NULL,
            title TEXT NOT NULL,
            note TEXT NOT NULL DEFAULT '',
            platform TEXT NOT NULL DEFAULT 'generic',
            video_id TEXT,
            app_id TEXT,
            app_link TEXT,
            app_package TEXT,
            app_label TEXT,
            raw_link TEXT NOT NULL,
            resolved_url TEXT,
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL
          )
        ''');
        await db.execute('CREATE INDEX idx_videos_category ON $_videoTable(category_id)');
        await db.execute('CREATE INDEX idx_videos_title ON $_videoTable(title)');
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          // v3.0 新增：App 深链辅助 id（B 站 av 号）
          try {
            await db.execute('ALTER TABLE $_videoTable ADD COLUMN app_id TEXT');
          } catch (_) {
            // 列已存在等情况直接忽略
          }
        }
        if (oldVersion < 3) {
          // v3.0.2 新增：添加时算好的 App 直达链接
          try {
            await db.execute('ALTER TABLE $_videoTable ADD COLUMN app_link TEXT');
          } catch (_) {
            // 列已存在等情况直接忽略
          }
        }
        if (oldVersion < 4) {
          // v3.1.0 新增：规则外网页挖到的目标 App 包名
          try {
            await db.execute('ALTER TABLE $_videoTable ADD COLUMN app_package TEXT');
          } catch (_) {
            // 列已存在等情况直接忽略
          }
        }
        if (oldVersion < 5) {
          // v3.10.0 新增：目标 App 显示名（卡片上「去抖省省看」之类）
          try {
            await db.execute('ALTER TABLE $_videoTable ADD COLUMN app_label TEXT');
          } catch (_) {
            // 列已存在等情况直接忽略
          }
        }
      },
    );
  }

  // ------------------------------------------------------------ 分类

  /// 全部分类（带各自视频数量），按创建顺序排
  Future<List<VideoCategory>> queryCategories() async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT c.id, c.name, c.created_at,
             (SELECT COUNT(*) FROM $_videoTable v WHERE v.category_id = c.id) AS video_count
      FROM $_catTable c
      ORDER BY c.created_at ASC, c.id ASC
    ''');
    return rows.map(VideoCategory.fromMap).toList();
  }

  Future<int> insertCategory(String name, {int? createdAt}) async {
    final db = await database;
    return db.insert(_catTable, <String, Object?>{
      'name': name,
      'created_at': createdAt ?? DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<int> updateCategoryName(int id, String name) async {
    final db = await database;
    return db.update(_catTable, {'name': name}, where: 'id = ?', whereArgs: [id]);
  }

  /// 删除分类，同时删掉分类下的全部视频
  Future<void> deleteCategory(int id) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete(_videoTable, where: 'category_id = ?', whereArgs: [id]);
      await txn.delete(_catTable, where: 'id = ?', whereArgs: [id]);
    });
  }

  // ------------------------------------------------------------ 视频

  /// 查视频：categoryId 为空表示全部分类；keyword 同时匹配标题和备注
  Future<List<VideoItem>> queryVideos({int? categoryId, String keyword = ''}) async {
    final db = await database;
    final where = <String>[];
    final args = <Object?>[];

    if (categoryId != null) {
      where.add('v.category_id = ?');
      args.add(categoryId);
    }
    final kw = keyword.trim();
    if (kw.isNotEmpty) {
      final escaped = _escapeLike(kw);
      where.add(r"(v.title LIKE ? ESCAPE '\' OR v.note LIKE ? ESCAPE '\')");
      args.add('%$escaped%');
      args.add('%$escaped%');
    }

    final sql = '$_videoSelect ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'} '
        'ORDER BY v.created_at DESC, v.id DESC';
    final rows = await db.rawQuery(sql, args);
    return rows.map(VideoItem.fromMap).toList();
  }

  Future<int> insertVideo(VideoItem video) async {
    final db = await database;
    return db.insert(_videoTable, video.toMap());
  }

  Future<int> updateVideo(VideoItem video) async {
    final db = await database;
    return db.update(_videoTable, video.toMap(), where: 'id = ?', whereArgs: [video.id]);
  }

  Future<int> deleteVideo(int id) async {
    final db = await database;
    return db.delete(_videoTable, where: 'id = ?', whereArgs: [id]);
  }

  static String _escapeLike(String keyword) {
    return keyword.replaceAll(r'\', r'\\').replaceAll('%', r'\%').replaceAll('_', r'\_');
  }
}
