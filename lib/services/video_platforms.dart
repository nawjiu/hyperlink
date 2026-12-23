import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

/// 链接解析结果
class ParsedVideoLink {
  const ParsedVideoLink({
    required this.platform,
    this.videoId,
    this.appId,
    this.appLink,
    this.appPackage,
    this.appLabel,
    this.resolvedUrl,
    this.rawUrl,
  });

  /// 平台标识，见 [VideoPlatforms]
  final String platform;

  /// 平台内的内容 id（抖音 aweme id、B 站 BV 号、知乎 question:xx / answer:xx / article:xx、YouTube 11 位 id…），没认出来为空
  final String? videoId;

  /// 平台 App 深链要用的辅助 id（目前用于 B 站：把 BV 号换成 av 数字号，`bilibili://video/{aid}` 最稳）
  final String? appId;

  /// 添加时就算好的 App 直达链接（如 `bilibili://video/123456`），保存后点开直接用它
  final String? appLink;

  /// 与 appLink 配套的目标 App 包名（规则外网页从页面里挖出来的，或 al:android:package）
  final String? appPackage;

  /// 目标 App 的显示名（从系统已安装应用里查到的应用名称，如「抖省省」）
  final String? appLabel;

  /// 短链跟随跳转后的最终地址
  final String? resolvedUrl;

  /// 从分享文字里抠出来的链接；整段文字里没有链接时为空
  final String? rawUrl;

  bool get hasVideoId => videoId != null && videoId!.isNotEmpty;
  bool get hasUrl => rawUrl != null && rawUrl!.isNotEmpty;
  bool get hasAppLink => appLink != null && appLink!.isNotEmpty;

  String get label => VideoPlatforms.label(platform);
  String get actionLabel => VideoPlatforms.actionLabel(platform);
}


/// 从普通网页 HTML 里找到的"唤起 App"线索
class PageAppLink {
  const PageAppLink({required this.appLink, this.appPackage});

  /// App 直达链接（可能是 xxx://... 或 intent://...#Intent;...;end）
  final String appLink;

  /// 页面声明的目标 App 包名（al:android:package 或 intent 里的 package=），可能为空
  final String? appPackage;
}

/// 一条候选的 App 跳转地址（不同的识别规则挖出来的，用户在添加页里选一个用）
class AppLinkCandidate {
  const AppLinkCandidate({required this.url, this.package, this.label, required this.source});

  /// App 直达链接或 intent:// 地址
  final String url;

  /// 目标 App 包名（有就带着，打开时点名启动）
  final String? package;

  /// 目标 App 的显示名（系统应用名，如「抖省省」；拿不到为空）
  final String? label;

  /// 这条地址的来源说明（展示给用户看，方便判断选哪条）
  final String source;
}

/// 各平台的识别规则、App 深链、网页地址。
///
/// 通用策略（目标：尽量直达对应 App，不行才用浏览器）：
/// 1. 从分享文字里抠出链接，看域名判断平台
/// 2. 长链接 / 文字里直接带内容 id → 不用联网（B 站额外联网把 BV 换成 av 号）
/// 3. 短链（v.douyin.com、b23.tv、xhslink.com…）→ 联网跟随重定向再提取
/// 4. 打开时先逐个尝试平台的 App scheme，再发平台网页地址（装了对应 App 且支持 App Links 时系统会直接用 App 打开），
///    最后才用解析后的最终地址 / 原始链接兜底
class VideoPlatforms {
  VideoPlatforms._();

  static const String douyin = 'douyin';
  static const String bilibili = 'bilibili';
  static const String kuaishou = 'kuaishou';
  static const String xiaohongshu = 'xiaohongshu';
  static const String wechat = 'wechat';
  static const String youtube = 'youtube';
  static const String zhihu = 'zhihu';
  static const String weibo = 'weibo';
  static const String smzdm = 'smzdm';
  static const String taobao = 'taobao';
  static const String pinduoduo = 'pinduoduo';
  static const String jd = 'jd';
  static const String generic = 'generic';

  static const List<String> all = <String>[
    douyin,
    bilibili,
    kuaishou,
    xiaohongshu,
    wechat,
    youtube,
    zhihu,
    weibo,
    smzdm,
    taobao,
    pinduoduo,
    jd,
    generic,
  ];

  static const Map<String, String> _labels = <String, String>{
    douyin: '抖音',
    bilibili: 'B站',
    kuaishou: '快手',
    xiaohongshu: '小红书',
    wechat: '视频号',
    youtube: 'YouTube',
    zhihu: '知乎',
    weibo: '微博',
    smzdm: '什么值得买',
    taobao: '淘宝',
    pinduoduo: '拼多多',
    jd: '京东',
    generic: '网页',
  };

  static String label(String platform) => _labels[platform] ?? '网页';

  /// 卡片上按钮的文字
  static String actionLabel(String platform) {
    if (platform == generic || !_labels.containsKey(platform)) return '打开链接';
    if (platform == smzdm) return '去值得买看';
    return '去${label(platform)}看';
  }

  static bool isKnown(String platform) => _labels.containsKey(platform);

  /// 平台 App 的直达 scheme 候选（按成功率排序，可能为空）。装了对的 App 时可直接落到具体内容页。
  static List<String> appLinks(String platform, String? videoId, {String? appId}) {
    final links = <String>[];
    void add(String url) {
      if (url.isNotEmpty && !links.contains(url)) links.add(url);
    }

    final id = videoId ?? '';
    if (platform == douyin) {
      if (id.isNotEmpty) add('snssdk1128://aweme/detail/$id');
    } else if (platform == bilibili) {
      // ① av 数字号最稳；② 退而用 BV / av 原串
      if (appId != null && appId.isNotEmpty) add('bilibili://video/$appId');
      if (id.startsWith('av')) {
        add('bilibili://video/${id.substring(2)}');
      } else if (id.isNotEmpty) {
        add('bilibili://video/$id');
      }
    } else if (platform == kuaishou) {
      if (id.isNotEmpty) add('kwai://work/$id');
    } else if (platform == xiaohongshu) {
      if (id.isNotEmpty) {
        add('xhsdiscover://item/$id');
        add('xhsdiscover://noteDetail/$id');
      }
    } else if (platform == youtube) {
      if (id.isNotEmpty) add('vnd.youtube://$id');
    } else if (platform == zhihu) {
      // id 形如 question:123 / answer:456 / article:789
      final parts = id.split(':');
      if (parts.length == 2 && parts[1].isNotEmpty) {
        if (parts[0] == 'question') add('zhihu://questions/${parts[1]}');
        if (parts[0] == 'answer') add('zhihu://answers/${parts[1]}');
        if (parts[0] == 'article') add('zhihu://articles/${parts[1]}');
      }
    } else if (platform == smzdm) {
      // 好价 / 发现详情页：App 分享粘贴板里给出的就是 detail_haojia?id=xxx；官方开放接口示例是 youhui/{id}，两个都试
      if (id.isNotEmpty) {
        add('smzdm://detail_haojia?id=$id');
        add('smzdm://youhui/$id');
      }
    } else if (platform == taobao) {
      // 天猫商品 id 带 tmall: 前缀，用 detail.tmall.com 的 scheme；普通淘宝商品用 item.taobao.com
      if (id.startsWith('tmall:')) {
        final numId = id.substring(6);
        if (numId.isNotEmpty) {
          add('taobao://detail.tmall.com/item.htm?id=$numId');
          add('taobao://item.taobao.com/item.htm?id=$numId');
        }
      } else if (id.isNotEmpty) {
        add('taobao://item.taobao.com/item.htm?id=$id');
        add('taobao://detail.tmall.com/item.htm?id=$id');
      }
    } else if (platform == pinduoduo) {
      if (id.isNotEmpty) {
        add('pinduoduo://com.xunmeng.pinduoduo/goods.html?goods_id=$id');
        add('pinduoduo://com.xunmeng.pinduoduo/goods2.html?goods_id=$id');
      }
    } else if (platform == jd) {
      // 京东商品页：App 自己的详情页唤起写法是 openApp.jdMobile://virtual?params=<URL 编码的 JSON>
      // （京东 H5 页面里 inteneUrl 只写了模板，params 是脚本动态拼的，所以必须自己按 skuId 拼全）
      if (id.isNotEmpty) {
        add(jdProductLink(id));
      }
    }
    return links;
  }

  /// 京东商品详情深链：skuId 拼进 params（category=jump / des=productDetail）
  static String jdProductLink(String skuId) {
    final params = jsonEncode(<String, dynamic>{
      'category': 'jump',
      'des': 'productDetail',
      'skuId': skuId,
      'sourceType': 'Item',
      'sourceValue': 'view-ware',
    });
    return 'openApp.jdMobile://virtual?params=${Uri.encodeComponent(params)}';
  }

  /// 各平台 App 的包名候选（用于 Android Intent 点名启动，按主 App → 衍生版排序）
  static List<String> appPackages(String platform) {
    if (platform == douyin) return const <String>['com.ss.android.ugc.aweme', 'com.ss.android.ugc.aweme.lite'];
    if (platform == bilibili) return const <String>['tv.danmaku.bili', 'tv.danmaku.bilibiliHD'];
    if (platform == kuaishou) return const <String>['com.smile.gifmaker'];
    if (platform == xiaohongshu) return const <String>['com.xingin.xhs'];
    if (platform == youtube) return const <String>['com.google.android.youtube'];
    if (platform == zhihu) return const <String>['com.zhihu.android'];
    if (platform == weibo) return const <String>['com.sina.weibo'];
    if (platform == smzdm) return const <String>['com.smzdm.client.android'];
    if (platform == taobao) return const <String>['com.taobao.taobao'];
    if (platform == pinduoduo) return const <String>['com.xunmeng.pinduoduo'];
    if (platform == jd) return const <String>['com.jingdong.app.mall', 'com.jingdong.app.mall.lite'];
    if (platform == wechat) return const <String>['com.tencent.mm'];
    return const <String>[];
  }

  /// 取第一个 App 深链候选（添加时保存到数据库的"App 直达链接"就是它）
  static String? primaryAppLink(String platform, String? videoId, {String? appId}) {
    final links = appLinks(platform, videoId, appId: appId);
    return links.isEmpty ? null : links.first;
  }

  /// 平台网页版地址（用 ACTION_VIEW 发出，装了对应 App 且系统认可 App Links 时会直接用 App 打开）
  static String? webLink(String platform, String? videoId) {
    if (videoId == null || videoId.isEmpty) return null;
    if (platform == douyin) return 'https://www.douyin.com/video/$videoId';
    if (platform == bilibili) return 'https://www.bilibili.com/video/$videoId';
    if (platform == kuaishou) return 'https://www.kuaishou.com/short-video/$videoId';
    if (platform == xiaohongshu) return 'https://www.xiaohongshu.com/explore/$videoId';
    if (platform == youtube) return 'https://www.youtube.com/watch?v=$videoId';
    if (platform == smzdm) return 'https://www.smzdm.com/p/$videoId/';
    if (platform == taobao) {
      if (videoId.startsWith('tmall:')) return 'https://detail.tmall.com/item.htm?id=${videoId.substring(6)}';
      return 'https://item.taobao.com/item.htm?id=$videoId';
    }
    if (platform == pinduoduo) return 'https://mobile.yangkeduo.com/goods.html?goods_id=$videoId';
    if (platform == jd) return 'https://item.m.jd.com/product/$videoId.html';
    return null;
  }

  // ------------------------------------------------------------------ 正则

  static const String _ua =
      'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36';

  /// 带协议头的链接
  static final RegExp _urlReg = RegExp(
    r'https?://[A-Za-z0-9\-._~:/?#\[\]@!$&()*+,;=%]+',
  );

  /// 不带协议头的常见链接
  static final RegExp _bareReg = RegExp(
    r'(?:v\.douyin\.com|b23\.tv|bili2233\.cn|xhslink\.com|v\.kuaishou\.com|youtu\.be|m\.bilibili\.com|www\.bilibili\.com|www\.douyin\.com|www\.xiaohongshu\.com|www\.youtube\.com|www\.zhihu\.com|zhuanlan\.zhihu\.com|m\.weibo\.cn|weibo\.com|www\.smzdm\.com|m\.smzdm\.com|post\.smzdm\.com|e\.tb\.cn|m\.tb\.cn|item\.taobao\.com|www\.taobao\.com|detail\.tmall\.com|mobile\.yangkeduo\.com|mobile\.pinduoduo\.com|3\.cn|u\.jd\.com|item\.m\.jd\.com|item\.jd\.com)/[A-Za-z0-9\-._~/?#@!$&()*+,;=%]+',
  );

  static final RegExp _bvReg = RegExp(r'BV[0-9A-Za-z]{10}');
  static final RegExp _douyinPathReg = RegExp(r'/(?:video|note|slides)/(\d{6,25})');
  static final RegExp _douyinQueryReg = RegExp(r'[?&](?:modal_id|aweme_id|vid)=(\d{6,25})');
  static final RegExp _biliAvReg = RegExp(r'/video/av(\d+)', caseSensitive: false);
  static final RegExp _kuaishouReg = RegExp(r'/(?:short-video|photo)/([A-Za-z0-9_-]{6,})');
  static final RegExp _xhsReg = RegExp(r'/(?:explore|discovery/item|note)/([0-9a-fA-F]{24})');
  static final RegExp _youtuBeReg = RegExp(r'youtu\.be/([A-Za-z0-9_-]{11})');
  static final RegExp _youtuQueryReg = RegExp(r'[?&]v=([A-Za-z0-9_-]{11})');
  static final RegExp _youtuPathReg = RegExp(r'/(?:shorts|live|embed)/([A-Za-z0-9_-]{11})');
  static final RegExp _zhihuAnswerReg = RegExp(r'/question/(\d+)/answer/(\d+)');
  static final RegExp _zhihuQuestionReg = RegExp(r'/question/(\d+)');
  static final RegExp _zhihuArticleReg = RegExp(r'zhuanlan\.zhihu\.com/p/(\d+)');
  static final RegExp _taobaoIdReg = RegExp(r'[?&](?:id|itemId|item_id)=(\d{5,})');
  static final RegExp _pddGoodsIdReg = RegExp(r'[?&]goods_id=(\d{5,})');
  static final RegExp _jdProductReg = RegExp(r'/product/(\d{5,})\.html');
  static final RegExp _jdSkuQueryReg = RegExp(r'[?&](?:sku|skuId|wareId)=(\d{5,})', caseSensitive: false);

  /// 淘宝 / 天猫商品 id；天猫的会带 "tmall:" 前缀，打开时换 detail.tmall.com 的 scheme
  static String? _extractTaobaoId(String text) {
    final m = _taobaoIdReg.firstMatch(text);
    if (m == null) return null;
    final id = m.group(1)!;
    return text.toLowerCase().contains('tmall.') ? 'tmall:$id' : id;
  }

  // ------------------------------------------------------------------ 入口

  /// 从一段文字里拿出最可能的链接
  static String? extractUrl(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;

    // 优先取能认出平台的链接（分享文字里偶尔会夹带别的链接）
    for (final match in _urlReg.allMatches(trimmed)) {
      final url = _clean(match.group(0)!);
      if (_platformOfHost(_hostOf(url)) != generic) return url;
    }
    final first = _urlReg.firstMatch(trimmed);
    if (first != null) return _clean(first.group(0)!);

    final bare = _bareReg.firstMatch(trimmed);
    if (bare != null) return 'https://${_clean(bare.group(0)!)}';

    return null;
  }

  /// 按域名判断平台
  static String platformOfUrl(String url) => _platformOfHost(_hostOf(url));

  static String _hostOf(String url) => Uri.tryParse(url)?.host.toLowerCase() ?? '';

  static String _platformOfHost(String host) {
    final h = host.toLowerCase();
    if (h.endsWith('douyin.com') || h.endsWith('iesdouyin.com')) return douyin;
    if (h.endsWith('bilibili.com') || h == 'b23.tv' || h.endsWith('.b23.tv') || h.endsWith('bili2233.cn')) {
      return bilibili;
    }
    if (h.endsWith('kuaishou.com') || h.endsWith('chenzhongtech.com') || h.endsWith('gifshow.com')) {
      return kuaishou;
    }
    if (h.endsWith('xiaohongshu.com') || h.endsWith('xhslink.com')) return xiaohongshu;
    if (h.endsWith('youtube.com') || h == 'youtu.be' || h.endsWith('.youtu.be')) return youtube;
    if (h.endsWith('channels.weixin.qq.com') || h.endsWith('finder.video.qq.com')) return wechat;
    if (h.endsWith('zhihu.com')) return zhihu;
    if (h.endsWith('weibo.com') || h.endsWith('weibo.cn')) return weibo;
    if (h.endsWith('smzdm.com')) return smzdm;
    if (h.endsWith('taobao.com') || h.endsWith('tb.cn') || h.endsWith('tmall.com') || h.endsWith('tmall.hk')) {
      return taobao;
    }
    if (h.endsWith('yangkeduo.com') || h.endsWith('pinduoduo.com')) return pinduoduo;
    if (h.endsWith('jd.com') || h.endsWith('jd.hk') || h == '3.cn' || h.endsWith('.3.cn')) return jd;
    return generic;
  }

  /// 提取平台内的内容 id；认不出返回 null
  static String? extractVideoId(String platform, String text) {
    if (text.isEmpty) return null;
    if (platform == douyin) {
      final m = _douyinPathReg.firstMatch(text) ?? _douyinQueryReg.firstMatch(text);
      return m?.group(1);
    }
    if (platform == bilibili) {
      final bv = _bvReg.firstMatch(text);
      if (bv != null) return bv.group(0);
      final av = _biliAvReg.firstMatch(text);
      if (av != null) return 'av${av.group(1)}';
      return null;
    }
    if (platform == kuaishou) {
      return _kuaishouReg.firstMatch(text)?.group(1);
    }
    if (platform == xiaohongshu) {
      return _xhsReg.firstMatch(text)?.group(1);
    }
    if (platform == youtube) {
      final m = _youtuBeReg.firstMatch(text) ?? _youtuQueryReg.firstMatch(text) ?? _youtuPathReg.firstMatch(text);
      return m?.group(1);
    }
    if (platform == smzdm) {
      // 好价 / 发现详情页 /p/{数字id}；post.smzdm.com/p/xxxx 这类好文是字母数字 id，不硬套 scheme，走兜底
      final m = RegExp(r'/p/(\d{5,})').firstMatch(text);
      return m?.group(1);
    }
    if (platform == taobao) {
      return _extractTaobaoId(text);
    }
    if (platform == pinduoduo) {
      return _pddGoodsIdReg.firstMatch(text)?.group(1);
    }
    if (platform == jd) {
      // 商品页：item.m.jd.com/product/{sku}.html | item.jd.com/{sku}.html | …?skuId={sku}
      final m = _jdProductReg.firstMatch(text) ?? _jdSkuQueryReg.firstMatch(text);
      return m?.group(1);
    }
    if (platform == zhihu) {
      final answer = _zhihuAnswerReg.firstMatch(text);
      if (answer != null) return 'answer:${answer.group(2)}';
      final article = _zhihuArticleReg.firstMatch(text);
      if (article != null) return 'article:${article.group(1)}';
      final question = _zhihuQuestionReg.firstMatch(text);
      if (question != null) return 'question:${question.group(1)}';
      return null;
    }
    return null;
  }

  /// 主解析流程
  static Future<ParsedVideoLink> parse(String input) async {
    final text = input.trim();
    if (text.isEmpty) return const ParsedVideoLink(platform: generic);

    final rawUrl = extractUrl(text);

    // 只有一串 BV 号、没有任何链接的情况
    if (rawUrl == null) {
      // 输入本身就是 App 自定义 scheme / intent:// 地址（没有 http 链接）
      final direct = _findDirectAppLink(text);
      if (direct != null) {
        return ParsedVideoLink(platform: generic, appLink: direct, rawUrl: direct);
      }
      final bv = _bvReg.firstMatch(text);
      if (bv != null) {
        final id = bv.group(0)!;
        final appId = await _resolveAppId(bilibili, id);
        return ParsedVideoLink(
          platform: bilibili,
          videoId: id,
          appId: appId,
          appLink: primaryAppLink(bilibili, id, appId: appId),
          rawUrl: 'https://www.bilibili.com/video/$id',
        );
      }
      return const ParsedVideoLink(platform: generic);
    }

    final platform = platformOfUrl(rawUrl);

    // 先在分享文字本身里找 id（长链接、带 BV 号的文字都能直接认出来）
    var id = extractVideoId(platform, text);
    if (id == null && platform != generic) id = extractVideoId(platform, rawUrl);
    if (id != null) {
      final appId = await _resolveAppId(platform, id);
      return ParsedVideoLink(
        platform: platform,
        videoId: id,
        appId: appId,
        appLink: primaryAppLink(platform, id, appId: appId),
        rawUrl: rawUrl,
      );
    }

    // 淘宝 / 天猫短链（e.tb.cn / m.tb.cn）：先跟重定向，再抓落地页里的目标商品地址（页面里通常写着 var url = '...'）
    if (platform == taobao) {
      final resolved = await _resolveTaobaoLink(rawUrl);
      if (resolved != null && resolved.isNotEmpty) {
        if (platformOfUrl(resolved) == taobao) {
          final targetId = _extractTaobaoId(resolved);
          return ParsedVideoLink(
            platform: taobao,
            videoId: targetId,
            appLink: primaryAppLink(taobao, targetId),
            resolvedUrl: resolved,
            rawUrl: rawUrl,
          );
        }
        // 淘宝分享短链跳到淘宝/天猫以外的页面（淘宝旗下其它 App 或外站）：不硬套淘宝，
        // 交给通用识别按最终页面判断目标 App
        return ParsedVideoLink(platform: generic, resolvedUrl: resolved, rawUrl: rawUrl);
      }
    }

    // 拼多多分享链接（goods2.html?ps=xxx）：307 跳到带 goods_id 的地址
    if (platform == pinduoduo) {
      String? resolved;
      try {
        resolved = await _followRedirects(rawUrl).timeout(const Duration(seconds: 10));
      } catch (_) {
        resolved = null;
      }
      if (resolved != null && resolved.isNotEmpty) {
        final resolvedId = extractVideoId(pinduoduo, resolved);
        if (resolvedId != null && platformOfUrl(resolved) == pinduoduo) {
          return ParsedVideoLink(
            platform: pinduoduo,
            videoId: resolvedId,
            appLink: primaryAppLink(pinduoduo, resolvedId),
            resolvedUrl: resolved,
            rawUrl: rawUrl,
          );
        }
      }
    }

    // 短链：联网跟随重定向
    if (_isShortHost(_hostOf(rawUrl))) {
      String? resolved;
      try {
        resolved = await _followRedirects(rawUrl).timeout(const Duration(seconds: 10));
      } catch (_) {
        resolved = null;
      }
      if (resolved != null && resolved.isNotEmpty) {
        final resolvedPlatform = platformOfUrl(resolved);
        // 只有最终域名仍属于某个内置平台时才按平台算；短链跳到别的域名
        // （如 v.douyin.com → life.scsjsd.com 抖省省生活页、淘宝客短链 → 淘宝旗下其它 App 的域名）时，
        // 不能继续按原平台（抖音 / 淘宝）硬套，变成普通网页交给通用识别（系统匹配 + 页面/WebView 探针）判断真实目标 App
        final effectivePlatform = resolvedPlatform;
        final resolvedId = extractVideoId(effectivePlatform, resolved);
        final appId = await _resolveAppId(effectivePlatform, resolvedId);
        return ParsedVideoLink(
          platform: effectivePlatform,
          videoId: resolvedId,
          appId: appId,
          appLink: primaryAppLink(effectivePlatform, resolvedId, appId: appId),
          resolvedUrl: resolved,
          rawUrl: rawUrl,
        );
      }
    }

    return ParsedVideoLink(platform: platform, rawUrl: rawUrl);
  }

  /// 解析淘宝 / 天猫短链：先试 3xx，再抓落地页 HTML 找 item.taobao.com / detail.tmall.com 的目标地址
  static Future<String?> _resolveTaobaoLink(String url) async {
    try {
      final hopped = await _followRedirects(url).timeout(const Duration(seconds: 10));
      if (hopped != null && _extractTaobaoId(hopped) != null) return hopped;
    } catch (_) {
      // 继续走抓页面
    }
    final client = http.Client();
    try {
      final page = await _fetchHtml(client, url).timeout(const Duration(seconds: 12));
      if (page == null) return null;
      if (_extractTaobaoId(page.finalUri) != null) return page.finalUri;
      for (final m in _urlReg.allMatches(page.html)) {
        final candidate = _cleanHtmlEntities(_clean(m.group(0)!));
        final lower = candidate.toLowerCase();
        if (!lower.contains('taobao.com') && !lower.contains('tmall.')) continue;
        if (_extractTaobaoId(candidate) == null) continue;
        if (lower.contains('/item.htm') || lower.contains('item.htm')) return candidate;
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  static bool _isShortHost(String host) {
    final h = host.toLowerCase();
    return h == 'v.douyin.com' ||
        h == 'b23.tv' ||
        h.endsWith('.b23.tv') ||
        h == 'bili2233.cn' ||
        h == 'xhslink.com' ||
        h.endsWith('.xhslink.com') ||
        h == 'v.kuaishou.com' ||
        h == 'youtu.be' ||
        h == '3.cn' ||
        h.endsWith('.3.cn') ||
        h == 'u.jd.com';
  }

  /// 补充 App 深链要用的辅助 id
  static Future<String?> _resolveAppId(String platform, String? videoId) async {
    if (videoId == null || videoId.isEmpty) return null;
    if (platform == bilibili) {
      if (videoId.startsWith('av')) return videoId.substring(2);
      if (videoId.startsWith('BV')) return fetchBilibiliAid(videoId);
    }
    // 抖音、YouTube、小红书等直接用 videoId 拼 scheme；知乎的 id 自带类型前缀
    return null;
  }

  /// 用 B 站公开接口把 BV 号换成 av 数字号（失败返回 null，跳转时退回 BV 直链）
  static Future<String?> fetchBilibiliAid(String bvid) async {
    final client = http.Client();
    try {
      final uri = Uri.parse('https://api.bilibili.com/x/web-interface/view?bvid=$bvid');
      final resp = await client.get(
        uri,
        headers: {'User-Agent': _ua, 'Referer': 'https://www.bilibili.com/'},
      ).timeout(const Duration(seconds: 5));
      if (resp.statusCode == 200) {
        final data = jsonDecode(utf8.decode(resp.bodyBytes));
        if (data is Map) {
          final d = data['data'];
          if (d is Map && d['aid'] != null) return d['aid'].toString();
        }
      }
    } catch (_) {
      // 网络不通、接口改版都不影响主流程
    } finally {
      client.close();
    }
    return null;
  }

  /// 手动跟随 3xx（最多 5 跳），返回最终地址
  static Future<String?> _followRedirects(String url) async {
    final client = http.Client();
    try {
      var current = Uri.parse(url);
      var lastUrl = current.toString();
      for (var hop = 0; hop < 5; hop++) {
        final request = http.Request('GET', current)
          ..followRedirects = false
          ..headers['User-Agent'] = _ua
          ..headers['Accept'] = 'text/html,application/xhtml+xml,*/*';
        final response = await client.send(request).timeout(const Duration(seconds: 8));
        // 只关心状态码和 Location，响应体直接丢掉释放连接
        try {
          await response.stream.drain<void>().timeout(const Duration(seconds: 3));
        } catch (_) {
          // 忽略读取响应体的错误
        }
        final location = response.headers['location'];
        if (response.statusCode >= 300 && response.statusCode < 400 && location != null && location.isNotEmpty) {
          final next = current.resolve(location);
          final ns = next.scheme.toLowerCase();
          if (ns != 'http' && ns != 'https') return next.toString();
          current = next;
          lastUrl = next.toString();
          continue;
        }
        break;
      }
      return lastUrl;
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  // ------------------------------------------------------------------ 规则外网页：从页面里找 App 唤起线索

  static const Set<String> _reservedSchemes = <String>{
    'http', 'https', 'javascript', 'mailto', 'tel', 'sms', 'data', 'file', 'content', 'about',
    'blob', 'ftp', 'ftps', 'ws', 'wss', 'intent', 'market', 'android', 'vnd', 'magnet', 'ed2k',
    'thunder', 'urn', 'view-source',
    // 注意：bds（皮皮虾）、nativeapp 等都是真实 App 的深链协议，不能放进通用保留 scheme 里屏蔽，
    // 是否是 JSBridge 假地址只在 _normalizeProbeLink 里按具体形态判断
    // 支付类 scheme 不当作网页的 App 跳转目标（很多购物页里都混着 alipays:// 支付链接）
    'alipays', 'alipay', 'alipayqr', 'alipayhk', 'unionpay',
  };

  static const MethodChannel _launcherChannel = MethodChannel('hyperlink/launcher');

  /// 最近一次页面识别的诊断信息（不含链接原文，只记录每层返回的数量/状态，方便排查）
  static String lastDiagnostics = '';

  /// 最近一次识别失败时给用户的更具体提示（如页面只有下载/体验入口 → 未安装对应 App）；空串表示无额外提示
  static String lastHint = '';

  static const String _wechatUa =
      'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/116.0.0.0 Mobile Safari/537.36 MicroMessenger/8.0.40.2420(0x28002837) WeChat/arm64 Weixin NetType/WIFI Language/zh_CN ABI/arm64';

  /// 问系统：这个网址在手机上能被哪些「非浏览器」App 打开，同时返回系统原始计数（诊断用）。
  /// 浏览器里那句「在 App 中打开 / 用其他应用打开」靠的就是 Android 的 App Links 匹配，这里走同一套机制拿包名。
  static Future<({List<String> packages, Map<String, String> labels, List<String> nameMatches, String diag})> _resolveSystemAppsInfo(String url, {String hint = ''}) async {
    try {
      final res = await _launcherChannel.invokeMethod<Map<Object?, Object?>>('resolve', <String, Object?>{
        'url': url,
        if (hint.isNotEmpty) 'hint': hint,
      });
      if (res == null) {
        return (packages: const <String>[], labels: const <String, String>{}, nameMatches: const <String>[], diag: 'null');
      }
      final raw = res['packages'];
      var packages = const <String>[];
      if (raw is List) {
        packages = raw.whereType<String>().where((e) => e.isNotEmpty).take(6).toList(growable: false);
      }
      final labels = <String, String>{};
      final rawLabels = res['labels'];
      if (rawLabels is Map) {
        rawLabels.forEach((k, v) {
          if (k is String && v is String && v.isNotEmpty) labels[k] = v;
        });
      }
      final nameMatches = <String>[];
      final rawMatches = res['nameMatches'];
      if (rawMatches is List) {
        for (final m in rawMatches) {
          if (m is String && m.isNotEmpty) nameMatches.add(m);
        }
      }
      final diag = 'all:${res['allCount'] ?? '?'},br:${res['browsers'] ?? '?'}${res['error'] != null ? ',err:${res['error']}' : ''}';
      return (packages: packages, labels: labels, nameMatches: nameMatches, diag: diag);
    } catch (e) {
      return (packages: const <String>[], labels: const <String, String>{}, nameMatches: const <String>[], diag: 'err:${e.runtimeType}');
    }
  }

  static Future<List<String>> _resolveSystemApps(String url) async => (await _resolveSystemAppsInfo(url)).packages.take(3).toList(growable: false);

  static List<AppLinkCandidate> _systemCandidates(String url, List<String> packages, [Map<String, String> labels = const <String, String>{}]) {
    return <AppLinkCandidate>[
      for (final pkg in packages)
        AppLinkCandidate(url: url, package: pkg, label: labels[pkg], source: '手机里已安装的 App 可打开该网址（系统匹配）'),
    ];
  }

  /// 隐藏 WebView 探针：真正加载页面并执行 JS，由原生侧拦下运行时触发的 scheme / intent 跳转
  static Future<({List<AppLinkCandidate> candidates, String diag, bool downloadCta, String clickedLabel})> _probePageWithWebView(String url) async {
    try {
      final res = await _launcherChannel
          .invokeMethod<Map<Object?, Object?>>('probe', <String, Object?>{'url': url})
          .timeout(const Duration(seconds: 24));
      if (res == null) return (candidates: const <AppLinkCandidate>[], diag: 'probe=null', downloadCta: false, clickedLabel: '');
      final rawLinks = res['links'];
      final rawStats = res['stats'];
      final clickedLabel = (res['clicked'] is String) ? (res['clicked'] as String) : '';
      final stats = <String, String>{};
      if (rawStats is Map) {
        rawStats.forEach((k, v) => stats['$k'] = '$v');
      }
      final out = <AppLinkCandidate>[];
      final seen = <String>{};
      final schemes = <String>{};
      if (rawLinks is List) {
        for (final raw in rawLinks.whereType<String>()) {
          final link = _normalizeProbeLink(raw);
          if (link == null) continue;
          final key = link.toLowerCase();
          if (!seen.add(key)) continue;
          schemes.add(link.substring(0, link.indexOf('://') + 3));
          out.add(AppLinkCandidate(url: link, source: '页面运行脚本时触发的跳转（WebView 探针）'));
          if (out.length >= 6) break;
        }
      }
      final buffer = StringBuffer('probe=fin:${stats['pageFinished']},clk:${stats['clicks']},cap:${stats['capCount'] ?? 0},lnk:${stats['linksCount'] ?? (rawLinks is List ? rawLinks.length : 0)}');
      if (stats['schemes'] != null) buffer.write(',raw:${stats['schemes']}');
      if (stats['clicked'] != null) {
        final label = stats['clicked']!.replaceAll('|', '/').replaceAll('\n', ' ');
        buffer.write(',lbl:${label.length > 40 ? label.substring(0, 40) : label}');
      }
      if (stats['frames'] != null) buffer.write(',fr:${stats['frames']}');
      final downloadCta = stats['dl'] == '1';
      if (downloadCta) buffer.write(',dl:1');
      buffer.write(',keep:${out.length}');
      if (schemes.isNotEmpty) buffer.write(',sch:${schemes.join('/')}');
      if (stats['error'] != null) buffer.write(',err:${stats['error']}');
      if (stats['busy'] != null) buffer.write(',busy');
      return (candidates: out, diag: buffer.toString(), downloadCta: downloadCta, clickedLabel: clickedLabel);
    } catch (e) {
      return (candidates: const <AppLinkCandidate>[], diag: 'probeErr=${e.runtimeType}', downloadCta: false, clickedLabel: '');
    }
  }

  /// 过滤探针带回来的地址：只保留 App 专属 scheme 或 intent://，排除 http(s) 和支付/系统类 scheme。
  /// 注意：探针抓到的是页面**实际触发**的跳转，可信度高，不再用静态提取那套严格的 payload 校验
  /// （之前 `bytedance://...` 就因为结尾带 `/` 或空查询被误丢，导致 keep:0）。
  static String? _normalizeProbeLink(String raw) {
    var v = raw.trim();
    if (v.length < 5 || v.length > 800) return null;
    if (v.contains('&amp;') || v.contains('&quot;')) v = _cleanHtmlEntities(v);
    if (v.toLowerCase().startsWith('intent://')) {
      return v.contains('#Intent;') ? v : null;
    }
    final lower = v.toLowerCase();
    if (lower.startsWith('http://') || lower.startsWith('https://')) return null;
    // 只剔除 WebView JSBridge 和宿主通信用的假地址（bytedance://dispatch_message/、bytedance://setResult、__jsbridge 等）。
    // 不能按 scheme 名一刀切：bds:// 是皮皮虾等 App 的真实深链，nativeapp:// 也有 App 在用。
    if (lower.contains('dispatch_message') || lower.contains('__jsbridge')) return null;
    if (lower.startsWith('bytedance://') && lower.contains('setresult')) return null;
    final idx = v.indexOf('://');
    if (idx <= 0) return null;
    final scheme = v.substring(0, idx).toLowerCase();
    if (_reservedSchemes.contains(scheme) || scheme.length < 3) return null;
    var tail = v.substring(idx + 3);
    // 去掉从 JS 源码里截到的尾随标点（如 `;`、`,`），但保留路径/参数本身
    while (tail.isNotEmpty && ';,.'.contains(tail[tail.length - 1])) {
      tail = tail.substring(0, tail.length - 1);
    }
    if (tail.isEmpty) return null;
    return '${v.substring(0, idx)}://$tail';
  }

  /// 规则外的普通网页：抓一次页面，按多种规则找"唤起 App"的线索，返回所有候选（已去重、按可信度排序）。
  ///
  /// 识别手段：
  /// 1. 系统级 App Links 匹配：已安装的非浏览器 App 声明可打开该网址（浏览器里「在 App 中打开」就是它）
  /// 2. 页面 HTML：`al:android:url` meta、`android-app://` 声明、京东 skuId、`intent://`、meta refresh、
  ///    内联脚本/JSON 里的自定义 scheme（含 `\/` 转义、URL 编码）、页面里冒出别的站点 App 链接
  /// 3. 页面引用的同域外链 JS 文件（单页应用的深链常常拼在脚本里）
  /// 4. 上面都空时换微信 UA 再抓一次（有些站点只对微信内置浏览器输出唤起脚本）
  static Future<List<AppLinkCandidate>> extractPageAppLinks(String url) async {
    final diag = <String>[];
    lastHint = '';
    final client = http.Client();
    try {
      final page = await _fetchHtml(client, url).timeout(const Duration(seconds: 12));
      final finalUri = page?.finalUri ?? url;
      final sysInfo = await _resolveSystemAppsInfo(finalUri);
      final systemPackages = sysInfo.packages.take(3).toList(growable: false);
      diag.add('http=${page == null ? 'fail' : page.html.length}');
      diag.add('sys=${systemPackages.length}(${sysInfo.diag})${systemPackages.isEmpty ? '' : '[${systemPackages.join(',')}]'}');

      if (page == null) {
        var fallback = _systemCandidates(finalUri, systemPackages, sysInfo.labels);
        var clickedLabel = '';
        if (fallback.isEmpty) {
          final probe = await _probePageWithWebView(finalUri);
          diag.add(probe.diag);
          clickedLabel = probe.clickedLabel;
          fallback = _mergeCandidates(fallback, probe.candidates, max: 8);
          if (fallback.isEmpty && probe.downloadCta) {
            lastHint = '手机上没有检测到对应的 App（页面只提供下载 / 体验入口），已按普通链接处理';
          }
        }
        final checked = await _verifyAndAttachPackages(fallback, clickedLabel, diag);
        if (checked.list.isEmpty && checked.droppedUnopenable) {
          lastHint = '手机上没有安装能打开这个跳转地址的 App（可能未安装对应 App），已按普通链接处理';
        }
        diag.add('final=${checked.list.length}');
        lastDiagnostics = diag.join(' | ');
        return checked.list;
      }

      var list = _parsePageAppLinks(page.html, finalUri, systemPackages, sysInfo.labels);
      diag.add('static=${list.length}');

      // 页面 HTML 里线索不够时，再扫页面引用的外部 JS（很多单页应用的深链拼在脚本文件里）
      if (list.length < 3) {
        final fromScripts = await _scanExternalScripts(client, page.html, finalUri);
        diag.add('scripts=${fromScripts.length}');
        list = _mergeCandidates(list, fromScripts, max: 8);
      }

      // 还是什么都没挖到：换微信内置浏览器的 UA 再抓一次（部分页面只对微信 UA 输出"打开 App"的唤起脚本）
      if (list.isEmpty) {
        final retry = await _fetchHtml(client, url, userAgent: _wechatUa).timeout(const Duration(seconds: 10));
        if (retry != null && retry.html.isNotEmpty) {
          list = _parsePageAppLinks(retry.html, retry.finalUri, systemPackages, sysInfo.labels);
          if (list.length < 3) {
            final fromScripts = await _scanExternalScripts(client, retry.html, retry.finalUri);
            list = _mergeCandidates(list, fromScripts, max: 8);
          }
        }
        diag.add('wechat=${list.length}');
      }

      // 静态 HTML / 脚本里都没找到：用隐藏 WebView 真正跑一遍页面 JS，拦下运行时触发的 xxx:// / intent://
      // （对应浏览器里「在 App 中打开」的场景：深链由脚本动态拼接、或点了“打开 App”按钮才触发）
      var clickedLabel = '';
      if (list.isEmpty) {
        final probe = await _probePageWithWebView(finalUri);
        diag.add(probe.diag);
        clickedLabel = probe.clickedLabel;
        list = _mergeCandidates(list, probe.candidates, max: 8);
        if (list.isEmpty && probe.downloadCta) {
          lastHint = '手机上没有检测到对应的 App（页面只提供下载 / 体验入口），已按普通链接处理';
        }
      }

      // 页面里拿到的自定义 scheme 补包名；如果系统里没有任何已安装 App 能处理这个 scheme，
      // 说明 App 没装：不当作跳转链接（丢弃），提示未安装
      final checked = await _verifyAndAttachPackages(list, clickedLabel, diag);
      list = checked.list;
      if (list.isEmpty && checked.droppedUnopenable) {
        lastHint = '手机上没有安装能打开这个跳转地址的 App（可能未安装对应 App），已按普通链接处理';
      }
      diag.add('final=${list.length}');
      lastDiagnostics = diag.join(' | ');
      return list;
    } catch (e) {
      diag.add('err=${e.runtimeType}');
      lastDiagnostics = diag.join(' | ');
      return const <AppLinkCandidate>[];
    } finally {
      client.close();
    }
  }

  /// 兼容旧调用：只要第一条候选
  static Future<PageAppLink?> extractPageAppLink(String url) async {
    final list = await extractPageAppLinks(url);
    if (list.isEmpty) return null;
    return PageAppLink(appLink: list.first.url, appPackage: list.first.package);
  }

  /// 给没有包名的 scheme 候选问系统要能处理它的已安装 App：
  /// - 有 → 补上包名和 App 名称（点击文字里出现某个 App 名称时优先选它），打开时点名启动，避免多个 App 抢同一个 scheme；
  /// - 没有 → 说明手机里没有 App 能打开这个 scheme，丢弃该候选并标记 droppedUnopenable。
  static Future<({List<AppLinkCandidate> list, bool droppedUnopenable})> _verifyAndAttachPackages(
    List<AppLinkCandidate> list,
    String clickedLabel,
    List<String> diag,
  ) async {
    final out = <AppLinkCandidate>[];
    var dropped = false;
    final clickedLower = clickedLabel.toLowerCase();
    for (final c in list) {
      final isWeb = c.url.startsWith('http://') || c.url.startsWith('https://');
      if (c.package == null && !isWeb) {
        final info = await _resolveSystemAppsInfo(c.url, hint: clickedLabel);
        if (info.packages.isNotEmpty) {
          var chosen = info.packages.first;
          if (clickedLower.isNotEmpty) {
            for (final pkg in info.packages) {
              final label = (info.labels[pkg] ?? '').toLowerCase();
              if (label.isNotEmpty && clickedLower.contains(label)) {
                chosen = pkg;
                break;
              }
            }
          }
          out.add(AppLinkCandidate(url: c.url, package: chosen, label: info.labels[chosen], source: c.source));
          continue;
        }
        dropped = true;
        final uri = Uri.tryParse(c.url);
        final host = uri?.host ?? '';
        final safe = '${c.url.substring(0, c.url.indexOf('://') + 3)}$host';
        diag.add('drop=$safe(len:${c.url.length})${info.nameMatches.isEmpty ? '' : ',installed:${info.nameMatches.join('/')}'}');
        continue;
      }
      out.add(c);
    }
    if (dropped) diag.add('unopenable=1');
    return (list: out, droppedUnopenable: dropped);
  }

  static List<AppLinkCandidate> _mergeCandidates(List<AppLinkCandidate> base, List<AppLinkCandidate> extra, {int max = 8}) {
    final out = <AppLinkCandidate>[];
    final seen = <String>{};
    for (final c in <AppLinkCandidate>[...base, ...extra]) {
      if (out.length >= max) break;
      final key = '${c.url.toLowerCase()}|${c.package?.toLowerCase() ?? ''}';
      if (!seen.add(key)) continue;
      out.add(c);
    }
    return out;
  }

  static Future<({String html, String finalUri})?> _fetchHtml(http.Client client, String url, {String? userAgent}) async {
    final parsed = Uri.tryParse(url.trim());
    if (parsed == null || (parsed.scheme != 'http' && parsed.scheme != 'https')) return null;
    var current = parsed; // 非空 Uri，循环里会跟着重定向更新
    for (var hop = 0; hop < 5; hop++) {
      final request = http.Request('GET', current)
        ..followRedirects = false
        ..headers['User-Agent'] = userAgent ?? _ua
        ..headers['Accept'] = 'text/html,application/xhtml+xml,*/*';
      final response = await client.send(request).timeout(const Duration(seconds: 8));
      final location = response.headers['location'];
      if (response.statusCode >= 300 && response.statusCode < 400 && location != null && location.isNotEmpty) {
        try {
          await response.stream.drain<void>().timeout(const Duration(seconds: 3));
        } catch (_) {}
        final next = current.resolve(location);
        final nextScheme = next.scheme.toLowerCase();
        if (nextScheme != 'http' && nextScheme != 'https') {
          // 服务器直接 302 到 App scheme / intent://（浏览器遇到这种就会弹「打开 App」），
          // 包装成一条 meta refresh 页面交给页面识别规则
          final escaped = next.toString().replaceAll('"', '&quot;');
          return (
            html: '<html><head><meta http-equiv="refresh" content="0;url=$escaped"></head></html>',
            finalUri: current.toString(),
          );
        }
        current = next;
        continue;
      }
      if (response.statusCode != 200) {
        try {
          await response.stream.drain<void>().timeout(const Duration(seconds: 2));
        } catch (_) {}
        return null;
      }
      final contentType = (response.headers['content-type'] ?? '').toLowerCase();
      if (contentType.isNotEmpty && !contentType.contains('html') && !contentType.contains('text')) {
        try {
          await response.stream.drain<void>().timeout(const Duration(seconds: 2));
        } catch (_) {}
        return null;
      }
      // 最多读 500KB（meta / 内联脚本 / 唤起按钮可能分布在页面各处，京东详情页的关键脚本就在 200KB 之后）
      final bytes = <int>[];
      try {
        await for (final chunk in response.stream.timeout(const Duration(seconds: 8))) {
          bytes.addAll(chunk);
          if (bytes.length >= 500 * 1024) break;
        }
      } catch (_) {
        // 读一半超时也用已拿到的内容
      }
      if (bytes.isEmpty) return null;
      return (html: utf8.decode(bytes, allowMalformed: true), finalUri: current.toString());
    }
    return null;
  }

  /// 从页面 HTML 里解析所有可用的 App 跳转候选（最多 8 条，按可信度排序、按 url 去重）
  static List<AppLinkCandidate> _parsePageAppLinks(String html, String baseUri, [List<String> systemPackages = const <String>[], Map<String, String> systemLabels = const <String, String>{}]) {
    final out = <AppLinkCandidate>[];
    final seen = <String>{};
    String? metaPackage;

    void add(String url, String? pkg, String source, {String? label}) {
      if (out.length >= 8) return;
      final u = url.trim();
      if (u.isEmpty || u.length > 800) return;
      final pkgFinal = _sanitizePackage(pkg) ?? metaPackage;
      final key = '${u.toLowerCase()}|${pkgFinal?.toLowerCase() ?? ''}';
      if (!seen.add(key)) return;
      out.add(AppLinkCandidate(url: u, package: pkgFinal, label: label, source: source));
    }

    // 1) <meta> 标签：al:android:url / al:android:package / http-equiv=refresh
    String? metaAppUrl;
    final metaRefreshUrls = <String>[];
    for (final m in RegExp(r'<meta\b[^>]*>', caseSensitive: false).allMatches(html)) {
      final tag = m.group(0)!;
      final attrs = <String, String>{};
      for (final a in RegExp(r"""([a-zA-Z][\w:-]*)\s*=\s*["']([^"']*)["']""").allMatches(tag)) {
        attrs[a.group(1)!.toLowerCase()] = a.group(2)!.trim();
      }
      final prop = (attrs['property'] ?? attrs['name'] ?? '').toLowerCase();
      final content = attrs['content'] ?? '';
      if (prop == 'al:android:url' && _isAppUrl(content)) {
        metaAppUrl ??= _cleanHtmlEntities(content.trim());
      }
      if (prop == 'al:android:package' && metaPackage == null) {
        metaPackage = _sanitizePackage(content);
      }
      if ((attrs['http-equiv'] ?? '').toLowerCase() == 'refresh' && content.isNotEmpty) {
        final rm = RegExp(r'url\s*=\s*([^;\s]+)', caseSensitive: false).firstMatch(content);
        if (rm != null && _isAppUrl(rm.group(1)!)) {
          metaRefreshUrls.add(_cleanHtmlEntities(rm.group(1)!.trim()));
        }
      }
    }
    if (metaAppUrl != null) {
      add(metaAppUrl, metaPackage, '页面 meta 声明（al:android:url）');
    }

    // 2) <link rel="alternate" href="android-app://包名/https/host/path"> App Links 声明
    for (final m in RegExp(r'<link\b[^>]*>', caseSensitive: false).allMatches(html)) {
      final tag = m.group(0)!;
      final rel = RegExp(r"""rel\s*=\s*["']([^"']*)["']""", caseSensitive: false).firstMatch(tag)?.group(1)?.toLowerCase() ?? '';
      if (!rel.contains('alternate')) continue;
      final href = RegExp(r"""href\s*=\s*["']([^"']*)["']""", caseSensitive: false).firstMatch(tag)?.group(1)?.trim();
      if (href == null || !href.toLowerCase().startsWith('android-app://')) continue;
      final parsed = _androidAppUriToLink(_cleanHtmlEntities(href));
      if (parsed != null) {
        add(parsed.url, parsed.package, '页面 App Links 声明（android-app://）');
      }
    }

    // 3) 京东页面：inteneUrl 只写了 openApp.jdMobile://virtual? 模板，params 由脚本拼；
    // 这里从页面里找 skuId 自己拼完整深链，避免拿到空壳地址
    if (RegExp(r'openApp\.jd[Mm]obile://', caseSensitive: false).hasMatch(html)) {
      final skuMatch = RegExp(r"""skuId['"]?\s*[:=]\s*['"]?(\d{5,})""").firstMatch(html);
      if (skuMatch != null) {
        add(jdProductLink(skuMatch.group(1)!), 'com.jingdong.app.mall', '京东商品深链（按页面 skuId 拼出）');
      }
    }

    // 4) intent://...#Intent;scheme=...;package=...;end
    for (final m in RegExp(r'''intent://[^\s"'<>\\]+''', caseSensitive: false).allMatches(html)) {
      final intentUri = _cleanHtmlEntities(m.group(0)!);
      if (!intentUri.contains('#Intent;')) continue;
      final pm = RegExp(r'[;?&]package=([A-Za-z0-9_.]+)').firstMatch(intentUri);
      add(intentUri, pm?.group(1), '页面 intent:// 地址');
    }

    // 4.5) 系统级 App Links 匹配：手机上已安装的非浏览器 App 声明能打开这个网址
    //      （浏览器里的「在 App 中打开」按钮用的就是这套机制，所以不依赖页面里有没有写 scheme）
    if ((baseUri.startsWith('http://') || baseUri.startsWith('https://')) && systemPackages.isNotEmpty) {
      for (final pkg in systemPackages) {
        add(baseUri, pkg, '手机里已安装的 App 可打开该网址（系统匹配）', label: systemLabels[pkg]);
      }
    }

    // 5) meta refresh 里的自定义 scheme
    for (final u in metaRefreshUrls) {
      add(u, metaPackage, '页面 meta refresh 跳转');
    }

    // 6) 页面内联脚本 / 按钮 / JSON 里出现的所有自定义 scheme 链接
    //    （href="xxx://..." / location.href='xxx://...' / "deeplink":"xxx://..." / =xxx://...）
    //    同时兼容 JSON 转义的 `xxx:////...` 和 URL 编码的 `xxx%3A%2F%2F...`
    final normalizedHtml = html.replaceAll(r':\/\/', '://').replaceAll(r'\u0026', '&');
    final schemeReg = RegExp(r"""["'=(,:\s]([a-zA-Z][a-zA-Z0-9+.\-]{1,24})://([^\s"'<>\\)]{2,300})""");
    final lookups = <String>[html];
    if (normalizedHtml != html) lookups.add(normalizedHtml);
    for (final src in lookups) {
      for (final m in schemeReg.allMatches(src)) {
        final schemeRaw = m.group(1)!;
        final schemeLower = schemeRaw.toLowerCase();
        if (_reservedSchemes.contains(schemeLower)) continue;
        if (schemeLower.length < 3) continue;
        final candidate = _cleanHtmlEntities('$schemeRaw://${m.group(2)!}');
        if (candidate.length > 800) continue;
        if (!_hasAppLinkPayload(candidate)) continue;
        add(candidate, metaPackage, '页面里的唤起链接（$schemeRaw://）');
        if (out.length >= 8) break;
      }
      if (out.length >= 8) break;
    }

    // 6.2) 被 URL 编码在参数里的 scheme：redirect=xxx%3A%2F%2F...
    final encodedReg = RegExp(r'([a-zA-Z][a-zA-Z0-9+.\-]{1,24})%3[Aa]%2[Ff]%2[Ff]([^"&\s<>]{2,400})');
    for (final m in encodedReg.allMatches(html)) {
      final schemeRaw = m.group(1)!;
      final schemeLower = schemeRaw.toLowerCase();
      if (_reservedSchemes.contains(schemeLower) || schemeLower.length < 3) continue;
      String tail;
      try {
        tail = Uri.decodeComponent(m.group(2)!);
      } catch (_) {
        continue;
      }
      final candidate = '$schemeRaw://$tail';
      if (candidate.length > 800 || !_hasAppLinkPayload(candidate)) continue;
      add(candidate, metaPackage, '页面参数里 URL 编码的唤起链接（$schemeRaw://）');
      if (out.length >= 8) break;
    }

    // 7) 页面只声明了目标包名（al:android:package）但没给出深链：把当前网页地址作为候选，点名包名打开
    if (out.isEmpty && metaPackage != null) {
      final base = baseUri.trim();
      if (base.startsWith('http://') || base.startsWith('https://')) {
        add(base, metaPackage, '页面声明了目标 App 包名，用当前网页地址点名打开');
      }
    }
    return out;
  }

  /// 把 `android-app://包名/https/example.com/path?x=1` 或 `android-app://包名/自定义scheme/path` 还原成普通链接 + 包名
  static ({String url, String? package})? _androidAppUriToLink(String raw) {
    const prefix = 'android-app://';
    if (raw.length <= prefix.length || !raw.toLowerCase().startsWith(prefix)) return null;
    final rest = raw.substring(prefix.length);
    final slash = rest.indexOf('/');
    if (slash <= 0) return null;
    final pkg = _sanitizePackage(rest.substring(0, slash));
    final after = rest.substring(slash + 1);
    final second = after.indexOf('/');
    if (second <= 0) return null;
    final targetScheme = after.substring(0, second).toLowerCase();
    final tail = after.substring(second + 1);
    if (tail.isEmpty) return null;
    if (targetScheme == 'http' || targetScheme == 'https') {
      return (url: '$targetScheme://$tail', package: pkg);
    }
    final url = '$targetScheme://$tail';
    if (!_hasAppLinkPayload(url)) return null;
    return (url: url, package: pkg);
  }

  /// 用户直接把 App 自定义 scheme / intent:// 地址粘进来（没有 http 链接）时，从文字里揪出来
  static String? _findDirectAppLink(String text) {
    final reg = RegExp(r'''intent://[^\s"'<>]+|[a-zA-Z][a-zA-Z0-9+.\-]{1,24}://[^\s"'<>]+''');
    for (final m in reg.allMatches(text)) {
      final raw = _cleanHtmlEntities(m.group(0)!);
      final lower = raw.toLowerCase();
      if (lower.startsWith('intent://')) {
        if (raw.contains('#Intent;')) return raw;
        continue;
      }
      final scheme = raw.substring(0, raw.indexOf('://')).toLowerCase();
      if (_reservedSchemes.contains(scheme)) continue;
      if (!_hasAppLinkPayload(raw)) continue;
      return raw;
    }
    return null;
  }

  /// 扫页面引用的同域外部 JS 文件（最多 4 个、每个最多 300KB），从里面找自定义 scheme / intent 唤起链接
  static Future<List<AppLinkCandidate>> _scanExternalScripts(http.Client client, String html, String baseUri) async {
    final out = <AppLinkCandidate>[];
    final base = Uri.tryParse(baseUri);
    if (base == null || base.host.isEmpty) return out;
    final seenSrc = <String>{};
    final srcReg = RegExp(r"""<script\b[^>]*\bsrc\s*=\s*["']([^"']+)["']""", caseSensitive: false);
    var fetched = 0;
    for (final m in srcReg.allMatches(html)) {
      if (out.length >= 4 || fetched >= 4) break;
      final rawSrc = _cleanHtmlEntities(m.group(1)!.trim());
      if (rawSrc.isEmpty || rawSrc.startsWith('data:') || rawSrc.startsWith('blob:')) continue;
      Uri? scriptUri;
      try {
        scriptUri = base.resolve(rawSrc);
      } catch (_) {
        continue;
      }
      if (scriptUri.scheme != 'http' && scriptUri.scheme != 'https') continue;
      if (scriptUri.host != base.host) continue; // 只扫同域脚本，不去下载 CDN 上的大库
      final key = scriptUri.toString();
      if (!seenSrc.add(key)) continue;
      fetched++;
      try {
        final request = http.Request('GET', scriptUri)
          ..followRedirects = true
          ..headers['User-Agent'] = _ua
          ..headers['Accept'] = '*/*';
        final response = await client.send(request).timeout(const Duration(seconds: 6));
        if (response.statusCode != 200) {
          try {
            await response.stream.drain<void>().timeout(const Duration(seconds: 2));
          } catch (_) {}
          continue;
        }
        final bytes = <int>[];
        try {
          await for (final chunk in response.stream.timeout(const Duration(seconds: 6))) {
            bytes.addAll(chunk);
            if (bytes.length >= 300 * 1024) break;
          }
        } catch (_) {
          // 读一半超时也用已拿到的内容
        }
        if (bytes.isEmpty) continue;
        final name = scriptUri.pathSegments.isNotEmpty ? scriptUri.pathSegments.last : scriptUri.host;
        final found = _scanTextForAppLinks(utf8.decode(bytes, allowMalformed: true), name);
        for (final c in found) {
          if (out.length >= 4) break;
          out.add(c);
        }
      } catch (_) {
        continue;
      }
    }
    return out;
  }

  /// 从一段 JS 文本里找自定义 scheme / intent:// 唤起链接
  static List<AppLinkCandidate> _scanTextForAppLinks(String text, String sourceName) {
    final out = <AppLinkCandidate>[];
    final seen = <String>{};
    final normalized = text.replaceAll(r':\/\/', '://').replaceAll(r'\u0026', '&');
    final reg = RegExp(r"""["'=(,:\s]([a-zA-Z][a-zA-Z0-9+.\-]{1,24})://([^\s"'<>\\)]{2,400})""");
    for (final m in reg.allMatches(normalized)) {
      final schemeRaw = m.group(1)!;
      final schemeLower = schemeRaw.toLowerCase();
      if (_reservedSchemes.contains(schemeLower) || schemeLower.length < 3) continue;
      final candidate = _cleanHtmlEntities('$schemeRaw://${m.group(2)!}');
      if (candidate.length > 800 || !_hasAppLinkPayload(candidate)) continue;
      final key = candidate.toLowerCase();
      if (!seen.add(key)) continue;
      out.add(AppLinkCandidate(url: candidate, source: '页面脚本 $sourceName 里的唤起链接（$schemeRaw://）'));
      if (out.length >= 4) break;
    }
    for (final m in RegExp(r'''intent://[^\s"'<>\\]+''', caseSensitive: false).allMatches(normalized)) {
      final intentUri = _cleanHtmlEntities(m.group(0)!);
      if (!intentUri.contains('#Intent;')) continue;
      final pm = RegExp(r'[;?&]package=([A-Za-z0-9_.]+)').firstMatch(intentUri);
      final key = intentUri.toLowerCase();
      if (!seen.add(key)) continue;
      out.add(AppLinkCandidate(
        url: intentUri,
        package: _sanitizePackage(pm?.group(1)),
        source: '页面脚本 $sourceName 里的 intent 地址',
      ));
      if (out.length >= 4) break;
    }
    return out;
  }

  /// 过滤空壳地址（如京东页面里的 `openApp.jdMobile://virtual?`）：冒号后既没有路径也没有非空查询参数，跳了也没用
  static bool _hasAppLinkPayload(String url) {
    final idx = url.indexOf('://');
    if (idx < 0) return false;
    var tail = url.substring(idx + 3).trim();
    if (tail.length < 3) return false;
    if (RegExp(r'[?&=#/]$').hasMatch(tail)) return false;
    final q = tail.indexOf('?');
    if (q >= 0) {
      final query = tail.substring(q + 1);
      if (query.isEmpty || !query.contains('=')) return false;
    }
    return true;
  }

  static bool _isAppUrl(String value) {
    final v = value.trim();
    final m = RegExp(r'^([a-zA-Z][a-zA-Z0-9+.\-]{1,24})://').firstMatch(v);
    if (m == null || v.length > 500) return false;
    return !_reservedSchemes.contains(m.group(1)!.toLowerCase());
  }

  static String? _sanitizePackage(String? value) {
    if (value == null) return null;
    final v = value.trim();
    return RegExp(r'^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z][A-Za-z0-9_]*)+$').hasMatch(v) ? v : null;
  }

  static String _cleanHtmlEntities(String input) {
    return input
        .replaceAll('&amp;', '&')
        .replaceAll('&#38;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#x2F;', '/')
        .replaceAll('&#47;', '/')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>');
  }

  static String _clean(String url) {
    var result = url.trim();
    while (result.isNotEmpty) {
      final last = result[result.length - 1];
      if ('.,;:!?)]}>\'"'.contains(last)) {
        result = result.substring(0, result.length - 1);
      } else {
        break;
      }
    }
    return result;
  }
}
