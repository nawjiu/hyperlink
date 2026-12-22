# Hyperlink（Android）

通用链接收藏：视频、帖子、文章……各种链接按分类收好，点「去 xx 看」尽量直达对应 App。

- **不限于视频**：抖音、B 站、快手、小红书、微信视频号、YouTube、知乎、微博，以及任意网页、帖子、文章地址
- **按分类收纳**：首页是分类列表，点进去就是该分类下的收藏；分类可新建、重命名、删除
- **添加**：粘贴分享文字或网址 → 自动识别平台与内容 id（短链会联网跟跳转）→ **同时算出并保存该平台的 App 直达链接**（如 `bilibili://video/123456`，编辑页会显示出来）→ 填标题 → 备注选填 → 保存。原始分享链接只作兜底
- **备注**：卡片默认只显示一行备注，点整张卡片展开看全部，再点收起
- **点开直达 App**：点卡片右侧的「去抖音看 / 去B站看 / 去知乎看 / 打开链接…」，按下面顺序逐级尝试：
  1. **点名包名 + App 直达链接**：用内置原生通道（`MainActivity.kt` 里的 `hyperlink/launcher`，约 30 行 Kotlin，不依赖三方插件）向 `tv.danmaku.bili` 等目标包发 `Intent.setPackage`，不依赖系统 App Links 校验，也不会被浏览器截走；优先用添加时存下的 `app_link`，老数据没有就现场拼
  2. 不点名包名直接发深链，交给系统
  3. 平台网页地址：先点名交给对应 App（走它自己的 App Links），再交给系统（App 优先、浏览器兜底）
  4. 短链解析后的最终地址 → 原始链接（交给系统 / 浏览器兜底）
- **通用跳转识别（任意链接，不依赖内置规则）**：识别跳转地址时按多层线索依次找：
  1. **系统 App Links 匹配**：原生通道 `resolve` 调 PackageManager，查已安装的非浏览器 App 能否打开这个网址（浏览器「在 App 中打开」的同一套机制），拿到就记为「包名 + 网页地址」候选，点开点名启动该 App；
  2. 页面 HTML：`al:android:url` / `android-app://` 声明 / `intent://` / meta refresh / 内联脚本·JSON 里的自定义 scheme（兼容 `:\/\/` 转义与 `%3A%2F%2F` 编码）/ 京东 skuId 拼接；
  3. 页面引用的同域外部 JS 文件（单页应用的深链常拼在脚本里）；
  4. 仍为空时用微信 UA 再抓一次页面；
  4.5 **WebView 运行时探针**：原生隐藏 WebView 真正加载页面并执行 JS，拦截 `shouldOverrideUrlLoading` 的运行时 `xxx://`/`intent://` 跳转、挂钩 `window.open`、收集渲染后的 DOM，并自动点「打开 App」类按钮后再收集——等价于浏览器「在 App 中打开」的检测方式；
  5. 自定义 scheme 没带包名时，再问系统能否匹配到处理它的 App 并补包名。
- **多规则识别 + 多候选选择**：抓页面时同时按 7 类规则找唤起线索（`al:android:url`、`android-app://` App Links 声明、`intent://`、meta refresh、内联脚本/JSON 里的自定义 scheme、京东 skuId 拼深链、只声明包名时用网页地址兜底），去重后最多保留 8 条候选：
  - **只有 1 条** → 自动填上，直接保存即可；
  - **2 条及以上** → 识别结果下方列出单选列表（每条带来源说明、跳转地址、目标包名），点一下选用哪条，保存时存所选的那条。
  直接把 App 的 `xxx://…` 或 `intent://…` 粘进来也会被当成跳转地址
- **手动「尝试识别跳转地址」**：添加页里如果没取到 App 直达链接（未识别的平台或规则内没拿到深链），会显示「尝试识别跳转地址」按钮，点一下重新解析短链 / 落地页 / 页面里的唤起线索；识别到会提示并显示直达链接
- **规则外的链接也能直达 App**：如果域名不在规则里（或规则里没取到深链），添加时会抓一次该网页，从 HTML 里找唤起 App 的线索：
  `al:android:url` + `al:android:package` 元信息 / `android-app://` App Links 声明 → `intent://…` 链接 → `meta refresh` 跳转 → 内联脚本、按钮、JSON 里的自定义 scheme 链接（`xxx://…`，会跳过 `alipays://` 等支付类 scheme 和 `openApp.jdMobile://virtual?` 这类没带参数的空壳地址），最多返回 8 条候选、由用户选择。
  找到就把 App 直达链接（以及能拿到的目标包名）一并存下来，点开时点名启动；实在找不到才退回系统 / 浏览器
- **搜索**：分类内搜标题 + 备注；首页可跨全部分类搜
- **导入导出**：
  - 导出：全部导出；或**两级勾选**——勾整个分类、展开分类只勾其中几条链接、右上角一键全选
  - 导入：全部导入 / 部分导入 / 完整覆盖；合并类导入先选每个分类**合并到现有分类**还是**按原名新建分类**；部分导入同样是两级勾选 + 全选；按「目标分类 + 标题 + 链接」自动去重
  - 兼容旧版「菜谱本」「片单」的备份（归到「旧版备份」等原分类）
- **体积**：CI 按 ABI 拆分 APK（`arm64-v8a` / `armeabi-v7a` / `x86_64`）+ Dart 混淆，单个安装包约为通用包的一半

> 数据全部保存在手机本地 SQLite 里，不需要注册、不需要服务器。App 只存「标题 + 备注 + 链接」，不下载内容本身。

## 下载安装

到本仓库的 [Releases](../../releases) 页面，下载最新版本里的 `hyperlink-vX.Y.Z-arm64-v8a.apk`（近几年手机都选这个；老 32 位手机选 `armeabi-v7a`；模拟器选 `x86_64`），装一个就行。包名与旧版「片单」相同。

> **签名说明**：从 v3.1.0 起使用固定的发布密钥（存在仓库 Secrets，`tool/patch_android.py` 会改 Gradle 用 release 签名），之后的每个版本都可以直接覆盖安装、数据保留。
> 更早的版本（≤ v3.0.2）用的是每次构建随机生成的调试签名，**从旧版升级到 v3.1.0 需要先卸载旧版再装一次**：先在旧版里「导入导出 → 全部导出」保存备份，卸载、装好 v3.1.0 后再导入恢复。

## 技术栈

| 部分 | 选型 |
|---|---|
| 框架 | Flutter（一套代码，当前只出 Android 包） |
| 本地存储 | sqflite（SQLite：`categories` + `videos` 两张表，db v4：`app_id` 存 B 站 av 号、`app_link` 存 App 直达链接、`app_package` 存规则外网页挖到的目标包名） |
| 状态管理 | provider |
| 链接解析 | `http` 手动跟随短链 302，按平台正则提取内容 id；B 站额外用公开接口把 BV 号换成 av 号 |
| 打开链接 | 内置原生通道 `hyperlink/launcher`（`open` 点名包名发 `ACTION_VIEW`，支持 `intent://`；`resolve` 查询系统里能打开网址的非浏览器 App）+ `url_launcher`（系统路由兜底） |
| 签名 | 固定发布密钥（PKCS12，`alias=hyperlink`），base64 与密码存在 GitHub Actions Secrets，CI 解码到 `android/app/hyperlink-release.p12` |
| 导出 / 分享 | `path_provider` + `share_plus`（调系统分享面板） |
| 选择文件 | `file_picker` |

## 支持的平台跳转

| 平台 | 识别的 id | App 深链 | 网页 / 兜底 |
|---|---|---|---|
| 抖音 | 数字 aweme id | `snssdk1128://aweme/detail/{id}` | `douyin.com/video/{id}` |
| B 站 | `BV` 号 / `av` 号（`b23.tv` 跟跳转），并联网换 av 数字号 | `bilibili://video/{aid}` → `bilibili://video/{bvid}` | `bilibili.com/video/{id}` |
| 快手 | `/short-video/{id}` | `kwai://work/{id}` | `kuaishou.com/short-video/{id}` |
| 小红书 | 24 位笔记 id（`xhslink.com` 跟跳转） | `xhsdiscover://item/{id}` → `xhsdiscover://noteDetail/{id}` | `xiaohongshu.com/explore/{id}` |
| 视频号 | — | — | 原链接用系统 / 浏览器打开（由系统唤起微信） |
| YouTube | 11 位视频 id | `vnd.youtube://{id}` | `youtube.com/watch?v={id}` |
| 知乎 | `question:xx` / `answer:xx` / `article:xx` | `zhihu://questions|answers|articles/{id}` | 原链接交给系统（知乎 App Links） |
| 微博 | — | — | 原链接交给系统（微博 App Links） |
| 什么值得买 | `/p/{数字id}` | `smzdm://detail_haojia?id={id}` → `smzdm://youhui/{id}` | `smzdm.com/p/{id}/`（点名包名 `com.smzdm.client.android`） |
| 淘宝 / 天猫 | `item.htm?id={id}`（`e.tb.cn`、`m.tb.cn` 短链跟跳转并读落地页） | `taobao://item.taobao.com/item.htm?id={id}`（天猫 `taobao://detail.tmall.com/item.htm?id={id}`） | `item.taobao.com/item.htm?id={id}`（点名 `com.taobao.taobao`） |
| 拼多多 | `goods_id=`（`goods2.html?ps=…` 跟 307 跳转） | `pinduoduo://com.xunmeng.pinduoduo/goods.html?goods_id={id}` | `mobile.yangkeduo.com/goods.html?goods_id={id}`（点名 `com.xunmeng.pinduoduo`） |
| 京东 | `/product/{skuId}.html` 或 `skuId=`（`3.cn/…`、`u.jd.com/…` 短链跟 302 跳转） | `openApp.jdMobile://virtual?params=<编码 JSON：category=jump, des=productDetail, skuId={id}>` | `item.m.jd.com/product/{id}.html`（点名 `com.jingdong.app.mall`） |
| 其他网页 | — | — | 原链接交给系统，没有对应 App 时用浏览器 |

> 各 App 的 scheme 可能随版本调整：深链打不开时会自动退到下一级，不会卡住。

## 目录结构

```
lib/
  main.dart                      入口 + 主题
  app_style.dart                 配色 / 分类卡片调色板
  models/
    category.dart                分类模型（VideoCategory）
    video_item.dart              收藏模型 + 导入草稿 + 去重键
  providers/collection_provider.dart  分类 / 链接的状态与增删改、导入导出逻辑
  services/
    database_helper.dart         SQLite 封装（db v2）
    video_platforms.dart         平台识别、内容 id 提取、短链解析、App 深链候选、B 站 aid 查询
    launcher_service.dart        打开链接（App 深链 → 平台网页 → 兜底）
    backup_service.dart          备份 .json 编码 / 解码（兼容旧版）
  pages/
    categories_page.dart         首页：分类列表 + 全局搜索 + 「导入导出」文字按钮
    category_videos_page.dart    分类内收藏列表
    video_edit_page.dart         添加 / 编辑（链接、标题、备注、所属分类）
    data_page.dart               导入导出
    export_pick_page.dart        导出两级勾选（分类 / 具体链接 / 全选）
    import_mapping_page.dart     导入分类映射：合并到现有分类 / 按原名新建
    import_pick_page.dart        部分导入两级勾选（分类 / 具体链接 / 全选）
  widgets/
    video_card.dart              收藏卡片（点卡片展开备注，点按钮跳转）
    action_tile.dart             底部菜单小组件
tool/
  patch_android.py               CI 里改 AndroidManifest（应用名 Hyperlink、权限、queries）、重写 MainActivity.kt（内置 launcher 原生通道）、改 build.gradle 使用 release 签名
  make_icon.py                   生成 assets/icon/icon.png（链环图标，需要 Pillow）
.github/workflows/android.yml    打 tag 自动云编译 APK（按 ABI 拆分）并发布 Release
```

`android/` 目录不入库：CI 每次用当前 Flutter 稳定版模板 `flutter create --platforms=android --org com.piandan --project-name piandan` 现生成，再打补丁。保持 `com.piandan.piandan` 包名是为了让 Hyperlink 能覆盖安装旧版「片单」。

## 发一个新版本

```bash
git tag v3.0.1
git push origin v3.0.1
```

GitHub Actions 会自动：生成 android 工程 → 打补丁 → 生成图标 → `flutter build apk --release --split-per-abi --obfuscate --split-debug-info=build/symbols` → 上传构建产物 → 创建同名 Release 并附上三个架构的 APK。

## 备份文件格式（.json，format 2）

```json
{
  "app": "hyperlink",
  "format": 2,
  "exportedAt": "2026-12-22T13:00:00.000Z",
  "categoryCount": 1,
  "count": 1,
  "categories": [
    {
      "name": "好帖",
      "videos": [
        {
          "title": "这个帖子讲得很清楚",
          "note": "第 3 段有清单",
          "platform": "zhihu",
          "videoId": "answer:456",
          "appId": null,
          "appLink": "zhihu://answers/456",
          "appPackage": null,
          "rawLink": "https://www.zhihu.com/question/123/answer/456",
          "resolvedUrl": null,
          "createdAt": 1766400000000
        }
      ]
    }
  ]
}
```

- 旧版「菜谱本」（顶层 `recipes`）和「片单」（`categories`）备份都能直接导入
- 也接受「纯对象数组」的简化格式，可用 `category` 字段指定分类名
- 去重规则：**目标分类 + 标题 + 链接** 都相同才算重复

## 已知边界

1. 只存标题、备注、链接，内容能否打开取决于原平台。
2. 分享文字格式会变：识别不出内容 id 也能保存（走平台网页或原链接）；一个链接都找不出来时不让保存。
3. 微信视频号、微博没有稳定的内容级深链，统一把原链接交给系统（对应 App 注册了 App Links 时会用 App 打开，否则用浏览器）。
4. Android 11+ 需要 `<queries>` 声明（`tool/patch_android.py` 已处理）才能探测各 App scheme 和浏览器。
