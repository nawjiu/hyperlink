import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/recipe.dart';

/// 本地 SQLite 封装。表结构简单，只有一张 recipes 表，数据只存在本机。
class DatabaseHelper {
  DatabaseHelper._();

  static final DatabaseHelper instance = DatabaseHelper._();

  static const String _dbName = 'recipe_book.db';
  static const int _dbVersion = 1;
  static const String _table = 'recipes';

  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    _db = await _open();
    return _db!;
  }

  Future<Database> _open() async {
    final dir = await getDatabasesPath();
    final path = p.join(dir, _dbName);
    return openDatabase(
      path,
      version: _dbVersion,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE $_table (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            video_id TEXT,
            raw_link TEXT NOT NULL,
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL
          )
        ''');
        await db.execute('CREATE INDEX idx_recipes_name ON $_table(name)');
      },
    );
  }

  /// 按菜名模糊搜索；keyword 为空时返回全部，最近添加的排最前
  Future<List<Recipe>> queryRecipes({String keyword = ''}) async {
    final db = await database;
    final kw = keyword.trim();
    List<Map<String, Object?>> rows;
    if (kw.isEmpty) {
      rows = await db.query(_table, orderBy: 'created_at DESC, id DESC');
    } else {
      // 用户输入的 % 和 _ 当作普通字符处理，不当通配符
      final escaped = kw.replaceAll(r'\', r'\\').replaceAll('%', r'\%').replaceAll('_', r'\_');
      rows = await db.query(
        _table,
        where: r"name LIKE ? ESCAPE '\'",
        whereArgs: ['%$escaped%'],
        orderBy: 'created_at DESC, id DESC',
      );
    }
    return rows.map(Recipe.fromMap).toList();
  }

  Future<int> countRecipes() async {
    final db = await database;
    final value = Sqflite.firstIntValue(
      await db.rawQuery('SELECT COUNT(*) FROM $_table'),
    );
    return value ?? 0;
  }

  Future<int> insertRecipe(Recipe recipe) async {
    final db = await database;
    return db.insert(_table, recipe.toMap());
  }

  /// 批量插入（导入用），放在一个事务里，要么全成功要么全不写
  Future<void> insertMany(List<Recipe> recipes) async {
    if (recipes.isEmpty) return;
    final db = await database;
    await db.transaction((txn) async {
      final batch = txn.batch();
      for (final recipe in recipes) {
        batch.insert(_table, recipe.toMap());
      }
      await batch.commit(noResult: true);
    });
  }

  /// 清空后整表换成新的（完整覆盖导入用）
  Future<void> replaceAll(List<Recipe> recipes) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete(_table);
      final batch = txn.batch();
      for (final recipe in recipes) {
        batch.insert(_table, recipe.toMap());
      }
      await batch.commit(noResult: true);
    });
  }

  Future<int> updateRecipe(Recipe recipe) async {
    final db = await database;
    return db.update(
      _table,
      recipe.toMap(),
      where: 'id = ?',
      whereArgs: [recipe.id],
    );
  }

  Future<int> deleteRecipe(int id) async {
    final db = await database;
    return db.delete(_table, where: 'id = ?', whereArgs: [id]);
  }
}
