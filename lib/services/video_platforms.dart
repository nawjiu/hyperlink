import 'dart:convert';

import 'package:http/http.dart' as http;

/// 链接解析结果
class ParsedVideoLink {
  const ParsedVideoLink({
    required this.platform,
    this.videoId,
    this.appId,
    this.appLink,
    this.appPackage,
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
        final targetId = _extractTaobaoId(resolved);
        return ParsedVideoLink(
          platform: taobao,
          videoId: targetId,
          appLink: primaryAppLink(taobao, targetId),
          resolvedUrl: resolved,
          rawUrl: rawUrl,
        );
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
        if (resolvedId != null) {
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
        final effectivePlatform = resolvedPlatform != generic ? resolvedPlatform : platform;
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
    // 支付类 scheme 不当作网页的 App 跳转目标（很多购物页里都混着 alipays:// 支付链接）
    'alipays', 'alipay', 'alipayqr', 'alipayhk', 'unionpay',
  };

  /// 规则外的普通网页：抓一次页面，从 HTML 里找"唤起 App"的线索。
  /// 依次看：al:android:url 元信息 → intent:// 地址 → meta refresh → 页面里的自定义 scheme 链接。
  static Future<PageAppLink?> extractPageAppLink(String url) async {
    final client = http.Client();
    try {
      final page = await _fetchHtml(client, url).timeout(const Duration(seconds: 12));
      if (page == null) return null;
      return _parsePageAppLink(page.html, page.finalUri);
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  static Future<({String html, String finalUri})?> _fetchHtml(http.Client client, String url) async {
    final parsed = Uri.tryParse(url.trim());
    if (parsed == null || (parsed.scheme != 'http' && parsed.scheme != 'https')) return null;
    var current = parsed; // 非空 Uri，循环里会跟着重定向更新
    for (var hop = 0; hop < 5; hop++) {
      final request = http.Request('GET', current)
        ..followRedirects = false
        ..headers['User-Agent'] = _ua
        ..headers['Accept'] = 'text/html,application/xhtml+xml,*/*';
      final response = await client.send(request).timeout(const Duration(seconds: 8));
      final location = response.headers['location'];
      if (response.statusCode >= 300 && response.statusCode < 400 && location != null && location.isNotEmpty) {
        try {
          await response.stream.drain<void>().timeout(const Duration(seconds: 3));
        } catch (_) {}
        current = current.resolve(location);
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
      // 只看前 200KB 就够了（meta / 内联脚本 / 唤起按钮都在头部区域）
      final bytes = <int>[];
      try {
        await for (final chunk in response.stream.timeout(const Duration(seconds: 8))) {
          bytes.addAll(chunk);
          if (bytes.length >= 200 * 1024) break;
        }
      } catch (_) {
        // 读一半超时也用已拿到的内容
      }
      if (bytes.isEmpty) return null;
      return (html: utf8.decode(bytes, allowMalformed: true), finalUri: current.toString());
    }
    return null;
  }

  static PageAppLink? _parsePageAppLink(String html, String baseUri) {
    // 1) <meta> 标签：al:android:url / al:android:package / http-equiv=refresh
    String? metaAppUrl;
    String? metaPackage;
    String? metaRefreshUrl;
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
      if (prop == 'al:android:package') {
        metaPackage ??= _sanitizePackage(content);
      }
      if ((attrs['http-equiv'] ?? '').toLowerCase() == 'refresh' && content.isNotEmpty) {
        final rm = RegExp(r'url\s*=\s*([^;\s]+)', caseSensitive: false).firstMatch(content);
        if (rm != null && _isAppUrl(rm.group(1)!)) {
          metaRefreshUrl ??= _cleanHtmlEntities(rm.group(1)!);
        }
      }
    }
    if (metaAppUrl != null) {
      return PageAppLink(appLink: metaAppUrl, appPackage: metaPackage);
    }

    // 1.5) 京东页面：inteneUrl 只写了 openApp.jdMobile://virtual? 模板，params 由脚本拼；
    // 这里从页面里找 skuId 自己拼完整深链，避免拿到空壳地址
    if (RegExp(r'openApp\.jd[Mm]obile://', caseSensitive: false).hasMatch(html)) {
      final skuMatch = RegExp(r'''skuId['"]?\s*[:=]\s*['"]?(\d{5,})''').firstMatch(html);
      if (skuMatch != null) {
        return PageAppLink(
          appLink: jdProductLink(skuMatch.group(1)!),
          appPackage: 'com.jingdong.app.mall',
        );
      }
    }

    // 2) intent://...#Intent;scheme=...;package=...;end
    final intentMatch = RegExp(r"""intent://[^\s"'<>\\]+""", caseSensitive: false).firstMatch(html);
    if (intentMatch != null) {
      final intentUri = _cleanHtmlEntities(intentMatch.group(0)!);
      if (intentUri.contains('#Intent;')) {
        final pm = RegExp(r'[;?&]package=([A-Za-z0-9_.]+)').firstMatch(intentUri);
        return PageAppLink(appLink: intentUri, appPackage: _sanitizePackage(pm?.group(1)));
      }
    }

    // 3) meta refresh 里的自定义 scheme
    if (metaRefreshUrl != null) return PageAppLink(appLink: metaRefreshUrl);

    // 4) 页面里出现的自定义 scheme 链接（href="xxx://..." / location.href='xxx://...' / =xxx://...）
    final schemeReg = RegExp(r"""["'=(]\s*([a-zA-Z][a-zA-Z0-9+.\-]{1,24})://([^\s"'<>\\)]{2,300})""");
    for (final m in schemeReg.allMatches(html)) {
      final scheme = m.group(1)!.toLowerCase();
      if (_reservedSchemes.contains(scheme)) continue;
      if (scheme.length < 3) continue;
      final candidate = _cleanHtmlEntities('$scheme://${m.group(2)!}');
      if (candidate.length > 500) continue;
      if (!_hasAppLinkPayload(candidate)) continue;
      return PageAppLink(appLink: candidate);
    }
    return null;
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
