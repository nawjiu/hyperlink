# 菜谱本（Android）

把抖音里看到的做菜视频，变成**搜得到、点开就跳**的菜谱。

- 在抖音点「分享 → 复制链接」，回到菜谱本粘贴，自己起个菜名保存
- 首页按菜名实时搜索
- 点菜谱卡片直接跳到抖音里对应的视频（没装抖音时用浏览器打开）
- 长按卡片：修改菜名 / 更换链接 / 复制原链接 / 删除
- 备份：把全部菜谱导出成一个 `.json` 文件，发给朋友或存网盘
- 恢复：选择 `.json` 文件导入，支持 **全部导入（合并去重）/ 部分导入（勾选）/ 完整覆盖（清空后替换）**

> 数据全部保存在手机本地 SQLite 里，不需要注册、不需要服务器。App 只存「菜名 + 抖音链接」，不下载视频本身。

## 下载安装

到本仓库的 [Releases](../../releases) 页面，下载最新版本里的 `caipuben-vX.Y.Z.apk`，传到安卓手机上点击安装（首次需要允许「安装未知来源应用」）。

## 技术栈

| 部分 | 选型 |
|---|---|
| 框架 | Flutter（一套代码，当前只出 Android 包） |
| 本地存储 | sqflite（SQLite，单表 `recipes`） |
| 状态管理 | provider |
| 链接解析 | `http` 手动跟随短链 302，正则提取抖音视频号 |
| 打开抖音 | `url_launcher`：`snssdk1128://aweme/detail/{id}` → `https://www.douyin.com/video/{id}` → 原始分享链接 |
| 导出 / 分享 | `path_provider` + `share_plus`（调系统分享面板） |
| 选择导入文件 | `file_picker` |

## 目录结构

```
lib/
  main.dart                     入口 + 主题
  models/recipe.dart            菜谱数据模型
  providers/recipe_provider.dart 列表 / 搜索 / 增删改 / 导入导出逻辑
  services/
    database_helper.dart        SQLite 封装（查询、批量插入、覆盖）
    douyin_parser.dart          抖音分享文字解析、短链重定向、视频号提取
    launcher_service.dart       三级兜底跳转抖音
    backup_service.dart         备份 .json 的编码 / 解码 / 校验
  pages/
    home_page.dart              首页：搜索框 + 列表 + 空状态 / 无结果引导
    recipe_edit_page.dart       添加 / 编辑菜谱（粘贴、识别、命名）
    data_page.dart              备份与恢复（导出、导入三种方式）
    import_pick_page.dart       部分导入：勾选列表
  widgets/recipe_card.dart      菜谱卡片
tool/
  patch_android.py              CI 里给生成的 AndroidManifest 打补丁（权限、应用名、queries）
  make_icon.py                  生成 assets/icon/icon.png（需要 Pillow）
.github/workflows/android.yml   打 tag 自动云编译 APK 并发布 Release
```

`android/` 目录不入库：CI 每次用当前 Flutter 稳定版模板 `flutter create --platforms=android` 现生成，再打补丁，避免 Gradle / AGP 版本写死。

## 发一个新版本

```bash
git tag v1.0.1
git push origin v1.0.1
```

GitHub Actions 会自动：生成 android 工程 → 打补丁 → 生成图标 → `flutter build apk --release` → 上传构建产物 → 创建同名 Release 并附上 `caipuben-v1.0.1.apk`。

也可以在 Actions 页面手动点 `Run workflow`，只出构建产物、不发 Release。

## 本地开发（可选）

```bash
flutter pub get
flutter create --platforms=android --org com.caipuben --project-name recipe_book /tmp/tpl
cp -r /tmp/tpl/android ./android
python tool/patch_android.py
dart run flutter_launcher_icons
flutter run            # 连上安卓手机调试
flutter build apk --release
```

## 备份文件格式（.json）

```json
{
  "app": "caipuben",
  "format": 1,
  "exportedAt": "2026-12-22T11:00:00.000Z",
  "count": 2,
  "recipes": [
    {
      "name": "番茄炒蛋",
      "videoId": "7123456789012345678",
      "rawLink": "https://v.douyin.com/xxxxx/",
      "createdAt": 1766400000000
    }
  ]
}
```

- 导入时也接受「直接是菜谱对象数组」的简化格式，方便手工整理清单
- 「全部导入 / 部分导入」：**同名且同链接**的菜谱视为已存在，自动跳过
- 「完整覆盖」：先清空本机所有菜谱，再写入文件里的全部条目

## 已知边界

1. 只存链接不存视频，视频能否播放取决于抖音。
2. 抖音分享文字格式偶尔会变，识别可能失败；失败时照样能保存，打开时会用浏览器跳转。
3. Android 11+ 需要 `<queries>` 声明（`tool/patch_android.py` 已处理）才能探测抖音 scheme 和浏览器。
