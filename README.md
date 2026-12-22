# 片单（Android）

通用型视频收藏：把各平台想看的视频，按分类收好，点一下直达原 App。

- **不限平台**：抖音、B 站、快手、小红书、微信视频号、YouTube 的分享文字 / 链接都能存，其他平台的普通网页链接也能存
- **按分类收纳**：首页是分类列表，点进去就是该分类下的视频；分类可新建、重命名、删除
- **添加视频**：粘贴分享文字或网址 → 自动识别平台（短链会联网跟跳转）→ 填标题 → 备注选填 → 保存
- **备注**：列表卡片默认只显示一行备注，点整张卡片展开看全部，再点收起
- **去 xx 看**：点卡片右侧的「去抖音看 / 去B站看 / …」直接跳到对应 App 里的那个视频；识别不出视频号时退回平台网页，再不行用浏览器打开原链接
- **搜索**：分类内搜标题 + 备注；首页可跨全部分类搜
- **导入导出**：
  - 导出全部，或勾选部分分类导出为 `.json`
  - 导入支持「全部导入 / 部分导入 / 完整覆盖」
  - 全部导入 / 部分导入时，可以给文件里的每个分类单独选择：**合并到现有分类** 或 **按文件里的名字新建分类**
  - 合并时自动去重：目标分类里已有「相同标题 + 相同链接」的视频会跳过
  - 兼容旧版「菜谱本」的备份文件（会导入到「旧版备份」分类）

> 数据全部保存在手机本地 SQLite 里，不需要注册、不需要服务器。App 只存「标题 + 备注 + 链接」，不下载视频本身。

## 下载安装

到本仓库的 [Releases](../../releases) 页面，下载最新版本里的 `piandan-vX.Y.Z.apk`，传到安卓手机上点击安装（首次需要允许「安装未知来源应用」）。

## 技术栈

| 部分 | 选型 |
|---|---|
| 框架 | Flutter（一套代码，当前只出 Android 包） |
| 本地存储 | sqflite（SQLite：`categories` + `videos` 两张表） |
| 状态管理 | provider |
| 链接解析 | `http` 手动跟随短链 302，按平台正则提取视频号 |
| 打开视频 | `url_launcher`：对应 App scheme → 平台网页 → 跳转后地址 → 原始链接 |
| 导出 / 分享 | `path_provider` + `share_plus`（调系统分享面板） |
| 选择文件 | `file_picker` |

## 支持的平台跳转

| 平台 | 识别的视频号 | App 直达 | 网页兜底 |
|---|---|---|---|
| 抖音 | 数字 aweme id（`/video/{id}`、`modal_id=`） | `snssdk1128://aweme/detail/{id}` | `douyin.com/video/{id}` |
| B 站 | `BV` 号 / `av` 号（`b23.tv` 短链会跟跳转） | `bilibili://video/{id}` | `bilibili.com/video/{id}` |
| 快手 | `/short-video/{id}` | — | `kuaishou.com/short-video/{id}` |
| 小红书 | 24 位笔记 id（`xhslink.com` 短链会跟跳转） | — | `xiaohongshu.com/explore/{id}` |
| 视频号 | — | — | 用浏览器打开原链接（由系统唤起微信） |
| YouTube | 11 位视频 id | `vnd.youtube://{id}` | `youtube.com/watch?v={id}` |
| 其他网页 | — | — | 浏览器打开 |

## 目录结构

```
lib/
  main.dart                      入口 + 主题
  app_style.dart                 配色 / 分类卡片调色板
  models/
    category.dart                分类模型
    video_item.dart              视频模型 + 导入草稿 + 去重键
  providers/collection_provider.dart  分类 / 视频的状态与增删改、导入导出逻辑
  services/
    database_helper.dart         SQLite 封装
    video_platforms.dart         各平台识别规则、视频号提取、短链解析、跳转地址
    launcher_service.dart        打开视频（App → 网页 → 原始链接）
    backup_service.dart          备份 .json 编码 / 解码（兼容旧版菜谱本备份）
  pages/
    categories_page.dart         首页：分类列表 + 全局搜索 + 「导入导出」文字按钮
    category_videos_page.dart    分类内视频列表
    video_edit_page.dart         添加 / 编辑视频（链接、标题、备注、所属分类）
    data_page.dart               导入导出
    export_pick_page.dart        部分导出：勾选分类
    import_mapping_page.dart     导入分类映射：合并到现有分类 / 按原名新建
    import_pick_page.dart        部分导入：勾选视频
  widgets/
    video_card.dart              视频卡片（点卡片展开备注，点按钮跳转）
    action_tile.dart             底部菜单小组件
tool/
  patch_android.py               CI 里给生成的 AndroidManifest 打补丁
  make_icon.py                   生成 assets/icon/icon.png（需要 Pillow）
.github/workflows/android.yml    打 tag 自动云编译 APK 并发布 Release
```

`android/` 目录不入库：CI 每次用当前 Flutter 稳定版模板 `flutter create --platforms=android` 现生成，再打补丁，避免 Gradle / AGP 版本写死。

## 发一个新版本

```bash
git tag v2.0.1
git push origin v2.0.1
```

GitHub Actions 会自动：生成 android 工程 → 打补丁 → 生成图标 → `flutter build apk --release` → 上传构建产物 → 创建同名 Release 并附上 `piandan-v2.0.1.apk`。

## 备份文件格式（.json，format 2）

```json
{
  "app": "piandan",
  "format": 2,
  "exportedAt": "2026-12-22T12:00:00.000Z",
  "categoryCount": 1,
  "count": 1,
  "categories": [
    {
      "name": "做菜",
      "videos": [
        {
          "title": "番茄炒蛋",
          "note": "先炒蛋再炒番茄，最后放糖",
          "platform": "douyin",
          "videoId": "7123456789012345678",
          "rawLink": "https://v.douyin.com/xxxxx/",
          "resolvedUrl": null,
          "createdAt": 1766400000000
        }
      ]
    }
  ]
}
```

- 旧版「菜谱本」备份（顶层 `recipes` 数组）也能导入，归到「旧版备份」分类
- 也接受「直接是视频对象数组」的简化格式，可用 `category` 字段指定分类名
- 去重规则：**目标分类 + 标题 + 链接** 都相同才算重复

## 已知边界

1. 只存标题、备注、链接，视频能不能看取决于原平台。
2. 分享文字格式会变：识别失败时仍可保存（点开用浏览器兜底）；一个链接都找不出来时不让保存。
3. 微信视频号没有公开的 App 直达 scheme，统一走浏览器打开原链接。
4. Android 11+ 需要 `<queries>` 声明（`tool/patch_android.py` 已处理）才能探测各 App scheme 和浏览器。
