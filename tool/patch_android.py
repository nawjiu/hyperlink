#!/usr/bin/env python3
"""CI 里生成 android/ 之后，把模板改造成 Hyperlink 需要的样子。

做的事情：
1. AndroidManifest.xml：应用名改成「Hyperlink」、加网络权限、<queries> 声明各 App scheme 与 http(s)（不带 host，才能匹配具体域名的 App Links）
2. MainActivity.kt：写入一个极小原生通道 `hyperlink/launcher`，供 Dart 侧点名包名打开 App 深链
"""
import pathlib
import re
import sys

MANIFEST = pathlib.Path("android/app/src/main/AndroidManifest.xml")

APP_LABEL = "Hyperlink"
EXTRA = """    <uses-permission android:name="android.permission.INTERNET"/>
    <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE"/>
    <uses-permission android:name="android.permission.QUERY_ALL_PACKAGES"/>
    <queries>
        <intent>
            <action android:name="android.intent.action.VIEW"/>
            <data android:scheme="snssdk1128"/>
        </intent>
        <intent>
            <action android:name="android.intent.action.VIEW"/>
            <data android:scheme="bilibili"/>
        </intent>
        <intent>
            <action android:name="android.intent.action.VIEW"/>
            <data android:scheme="vnd.youtube"/>
        </intent>
        <intent>
            <action android:name="android.intent.action.VIEW"/>
            <data android:scheme="kwai"/>
        </intent>
        <intent>
            <action android:name="android.intent.action.VIEW"/>
            <data android:scheme="xhsdiscover"/>
        </intent>
        <intent>
            <action android:name="android.intent.action.VIEW"/>
            <data android:scheme="zhihu"/>
        </intent>
        <intent>
            <action android:name="android.intent.action.VIEW"/>
            <data android:scheme="smzdm"/>
        </intent>
        <intent>
            <action android:name="android.intent.action.VIEW"/>
            <data android:scheme="openApp.jdMobile"/>
        </intent>
        <intent>
            <action android:name="android.intent.action.VIEW"/>
            <data android:scheme="openapp.jdmobile"/>
        </intent>
        <intent>
            <action android:name="android.intent.action.VIEW"/>
            <data android:scheme="https"/>
        </intent>
        <intent>
            <action android:name="android.intent.action.VIEW"/>
            <data android:scheme="http"/>
        </intent>
    </queries>
"""

MAIN_ACTIVITY_TEMPLATE = r"""package __PACKAGE__

import android.annotation.SuppressLint
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import org.json.JSONTokener

/**
 * Hyperlink：自带一个极小的原生通道 hyperlink/launcher。
 * - open(url, package?)：ACTION_VIEW 发 Intent；传 package 就 setPackage 点名目标 App；支持 intent://。
 * - resolve(url)：返回系统里能打开该网址/深链的「非浏览器」App 包名（浏览器「在 App 中打开」用的同一套 App Links 匹配）。
 * - probe(url)：隐藏 WebView 真正加载页面、执行 JS，拦截运行时产生的 xxx:// / intent:// 跳转，返回 {links, stats}。
 */
class MainActivity : FlutterActivity() {
    private val channelName = "hyperlink/launcher"
    private var probing = false

    private val probeReg = Regex("intent://[^\\s\"'<>\\\\]+|[a-zA-Z][a-zA-Z0-9+.\\-]{1,24}://[^\\s\"'<>\\\\]{2,460}")

    private val browserPackages = setOf(
        "com.android.chrome", "com.chrome.beta", "com.chrome.dev", "com.chrome.canary",
        "com.microsoft.emmx", "org.mozilla.firefox", "org.mozilla.firefox_beta",
        "com.android.browser", "com.android.htmlviewer", "com.sec.android.app.sbrowser",
        "com.kiwibrowser.browser", "com.brave.browser", "com.opera.browser",
        "com.opera.mini.native", "com.ucmobile", "com.ucmobile.intl",
        "com.tencent.mtt", "com.tencent.mtt.hw", "com.quark.browser",
        "com.quark.browser.hl", "com.baidu.browser.apps", "com.baidu.searchbox",
        "com.sogou.browser", "com.sogou.mobile.explorer", "com.miui.browser",
        "com.miui.browser.global", "com.huawei.browser", "com.huawei.browser.com",
        "com.coloros.browser", "com.heytap.browser", "com.vivo.browser",
        "com.bbk.browser", "com.android.vending", "com.ecosia.android",
        "com.vivaldi.browser", "com.duckduckgo.mobile.android", "com.yandex.browser"
    )

    private fun isBrowserPackage(pkg: String): Boolean {
        val p = pkg.lowercase()
        if (p in browserPackages) return true
        return p.contains("browser") || p.contains("chrome") || p.contains("opera") ||
            p.contains("firefox") || p == "com.tencent.mtt" || p == "com.ucmobile"
    }

    private fun extractHintTokens(hint: String): List<String> {
        val stop = listOf("打开", "立即", "前往", "登录", "注册", "下载", "体验", "客户端", "应用", "官方", "网页", "一键", "快速", "安全", "去", "在", "中", "内", "看", "版", "端", "app", "App", "APP", "the", "open", "in", "to", "or", "and")
        var s = hint
        for (w in stop) s = s.replace(w, " ")
        return s.split(Regex("[^A-Za-z0-9\\u4e00-\\u9fa5]+"))
            .map { it.trim() }
            .filter { it.length in 2..12 }
            .distinct()
    }

    private fun resolveDetailed(url: String, hint: String?): Map<String, Any?> {
        val out = LinkedHashMap<String, Any?>()
        val apps = LinkedHashSet<String>()
        val browsers = LinkedHashSet<String>()
        val all = LinkedHashSet<String>()
        try {
            val base = if (url.startsWith("intent:")) {
                Intent.parseUri(url, Intent.URI_INTENT_SCHEME)
            } else {
                Intent(Intent.ACTION_VIEW, Uri.parse(url))
            }
            val variants = listOf(
                Intent(base).addCategory(Intent.CATEGORY_BROWSABLE),
                Intent(base),
                Intent(base).addCategory(Intent.CATEGORY_DEFAULT).addCategory(Intent.CATEGORY_BROWSABLE)
            )
            for (probeIntent in variants) {
                val list = packageManager.queryIntentActivities(probeIntent, 0)
                for (ri in list) {
                    val pkg = ri.activityInfo?.packageName ?: continue
                    all.add(pkg)
                    if (pkg == packageName) continue
                    if (isBrowserPackage(pkg)) browsers.add(pkg) else apps.add(pkg)
                }
            }
            out["packages"] = apps.toList()
            val labels = LinkedHashMap<String, String>()
            for (pkg in apps) {
                try {
                    val ai = packageManager.getApplicationInfo(pkg, 0)
                    labels[pkg] = packageManager.getApplicationLabel(ai).toString()
                } catch (_: Exception) {
                }
            }
            out["labels"] = labels
            out["allCount"] = all.size
            out["browsers"] = browsers.size
            // 诊断：没有 App 能处理该地址时，用按钮文字里的 App 名搜一下已安装应用，判断是不是"装了但 scheme 对不上"
            if (apps.isEmpty() && !hint.isNullOrEmpty()) {
                val tokens = extractHintTokens(hint)
                if (tokens.isNotEmpty()) {
                    val matches = ArrayList<String>()
                    try {
                        for (ai in packageManager.getInstalledApplications(0)) {
                            val label = packageManager.getApplicationLabel(ai).toString()
                            if (tokens.any { label.contains(it, ignoreCase = true) }) {
                                matches.add(ai.packageName + "(" + label + ")")
                                if (matches.size >= 5) break
                            }
                        }
                    } catch (_: Exception) {
                    }
                    out["nameMatches"] = matches
                }
            }
        } catch (e: Exception) {
            out["packages"] = emptyList<String>()
            out["allCount"] = 0
            out["browsers"] = 0
            out["error"] = e.javaClass.simpleName
        }
        return out
    }

    private val paramSchemeReg = Regex("[?&](?:android_scheme|ios_scheme|scheme|schema|deeplink|deep_link|appurl|app_url|url|redirect_url|redirect_uri)=([^&\"'\\s<>]+)", RegexOption.IGNORE_CASE)

    private fun isNoisyBridgeLink(lower: String): Boolean {
        return lower.startsWith("nativeapp://") ||
            lower.startsWith("bds://") ||
            lower.contains("dispatch_message") ||
            lower.contains("setresult") ||
            lower.contains("__jsbridge")
    }

    private fun isAppSchemeLink(raw: String): Boolean {
        val lower = raw.lowercase()
        if (lower.startsWith("http://") || lower.startsWith("https://") ||
            lower.startsWith("about:fail:") || lower.startsWith("about:") || lower.startsWith("javascript:") ||
            lower.startsWith("data:") || lower.startsWith("blob:") || lower.startsWith("file:")) return false
        if (isNoisyBridgeLink(lower)) return false
        return lower.contains("://")
    }

    private fun decodeRepeated(value: String): String {
        var s = value
        for (i in 0 until 3) {
            try {
                val d = java.net.URLDecoder.decode(s, "UTF-8")
                if (d == s) break
                s = d
            } catch (_: Exception) {
                break
            }
        }
        return s
    }

    private fun extractProbeLinks(text: String?, out: MutableSet<String>) {
        if (text.isNullOrEmpty()) return
        val cleaned = text.replace("&amp;", "&").replace("\\/", "/")
        for (m in probeReg.findAll(cleaned)) {
            val raw = m.value.trim()
            if (raw.length in 5..800 && isAppSchemeLink(raw)) out.add(raw)
        }
        // Redirector pages often carry the real app address inside a parameter:
        // ...?scheme=snssdk905678%3A%2F%2Fpoi%2F... or android_scheme=... ; decode and extract again.
        if (cleaned.contains("scheme=", ignoreCase = true) || cleaned.contains("schema=", ignoreCase = true) || cleaned.contains("url=", ignoreCase = true)) {
            for (m in paramSchemeReg.findAll(cleaned)) {
                val decoded = decodeRepeated(m.groupValues[1]).trim()
                if (decoded.length !in 5..800) continue
                if (probeReg.matches(decoded) && isAppSchemeLink(decoded)) {
                    out.add(decoded)
                } else {
                    for (mm in probeReg.findAll(decoded)) {
                        val raw = mm.value.trim()
                        if (raw.length in 5..800 && isAppSchemeLink(raw)) out.add(raw)
                    }
                }
            }
        }
    }

    private fun harvestJsPayload(json: String?, out: MutableSet<String>, stats: MutableMap<String, Any?>) {
        if (json.isNullOrEmpty() || json == "null") return
        try {
            val outer = JSONTokener(json).nextValue()
            if (outer !is String) return
            val obj = JSONTokener(outer).nextValue()
            if (obj is JSONObject) {
                val clicks = obj.optInt("clicks", -1)
                if (clicks >= 0) stats["clicks"] = clicks
                val added = obj.optInt("added", -1)
                if (added > 0) stats["lastAdded"] = added
                val frames = obj.optInt("frames", -1)
                if (frames >= 0) stats["frames"] = frames
                val dl = obj.optInt("dl", 0)
                if (dl > 0) stats["dl"] = 1
                val clicked = obj.optJSONArray("clicked")
                if (clicked != null && clicked.length() > 0) {
                    val labels = ArrayList<String>()
                    for (i in 0 until clicked.length()) {
                        val label = clicked.optString(i)
                        if (label.isNotEmpty()) labels.add(label.take(24))
                    }
                    if (labels.isNotEmpty()) {
                        val prev = stats["clicked"] as? String
                        val merged = (prev ?: "") + (if (prev != null) "," else "") + labels.joinToString("/")
                        stats["clicked"] = merged.take(120)
                    }
                }
                val cap = obj.optJSONArray("cap")
                if (cap != null) {
                    stats["capCount"] = (stats["capCount"] as? Int ?: 0) + cap.length()
                    for (i in 0 until cap.length()) extractProbeLinks(cap.optString(i), out)
                }
                val items = obj.optJSONArray("items")
                if (items != null) {
                    stats["itemsCount"] = items.length()
                    for (i in 0 until items.length()) extractProbeLinks(items.optString(i), out)
                }
            } else if (obj is JSONArray) {
                for (i in 0 until obj.length()) extractProbeLinks(obj.optString(i), out)
            }
        } catch (_: Exception) {
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun probePage(url: String, result: MethodChannel.Result) {
        if (probing) {
            result.success(mapOf("links" to emptyList<String>(), "stats" to mapOf("busy" to true)))
            return
        }
        probing = true
        val main = Handler(Looper.getMainLooper())
        val captured = LinkedHashSet<String>()
        val stats = LinkedHashMap<String, Any?>()
        stats["pageFinished"] = false
        stats["clicks"] = 0
        var finished = false
        var web: WebView? = null
        var softPosted = false

        fun finish() {
            if (finished) return
            finished = true
            try { web?.stopLoading() } catch (_: Exception) {}
            try { (web?.parent as? android.view.ViewGroup)?.removeView(web) } catch (_: Exception) {}
            try { web?.destroy() } catch (_: Exception) {}
            web = null
            probing = false
            stats["linksCount"] = captured.size
            val schemeCounts = LinkedHashMap<String, Int>()
            for (u in captured) {
                val idx = u.indexOf("://")
                if (idx > 0) {
                    val sc = u.substring(0, idx).lowercase()
                    schemeCounts[sc] = (schemeCounts[sc] ?: 0) + 1
                }
            }
            stats["schemes"] = if (schemeCounts.isEmpty()) "-" else schemeCounts.entries.joinToString(",") { it.key + ":" + it.value }
            result.success(mapOf("links" to captured.toList(), "stats" to stats, "clicked" to (stats["clicked"] ?: "")))
        }

        // 页面一开始就挂钩：window.open、location.assign/replace、DOM 变化监听，记录脚本动态拼/插的跳转地址
        val hookJs = "(function(){try{if(window.__hlHooked)return;window.__hlHooked=true;window.__hlCap=window.__hlCap||[];window.__hlRec=function(u){try{if(typeof u==='string'&&u.length>2&&window.__hlCap.length<200)window.__hlCap.push(u);}catch(e){}};var _o=window.open;window.open=function(u){window.__hlRec(String(u));try{return _o?_o.apply(window,arguments):null;}catch(e){return null;}};try{var _a=Location.prototype.assign;Location.prototype.assign=function(u){window.__hlRec(String(u));return _a.call(this,u);};}catch(e){}try{var _r=Location.prototype.replace;Location.prototype.replace=function(u){window.__hlRec(String(u));return _r.call(this,u);};}catch(e){}try{var mo=new MutationObserver(function(ms){for(var i=0;i<ms.length&&i<60;i++){var m=ms[i];if(m.type==='attributes'&&m.target&&m.target.getAttribute){var v=m.target.getAttribute(m.attributeName);if(v)window.__hlRec(String(v).substring(0,500));}else if(m.addedNodes){for(var j=0;j<m.addedNodes.length;j++){var n=m.addedNodes[j];if(n&&n.nodeType===1&&n.outerHTML)window.__hlRec(String(n.outerHTML).substring(0,1500));}}}});var start=function(){try{mo.observe(document.documentElement||document,{subtree:true,childList:true,attributes:true,attributeFilter:['href','src','data-url','data-href','data-scheme','data-deeplink','onclick']});}catch(e){}};if(document.documentElement)start();else document.addEventListener('DOMContentLoaded',start);}catch(e){}}catch(e){}})()"

        // 点一下页面里“打开App / 在App中打开 / 立即打开”之类的按钮，返回期间抓到的地址
        val clickJs = "(function(){try{var re=/(打开|前往|启动|跳转|去|进入|立即).{0,8}(app|客户端|应用)|在.{0,6}(app|应用).{0,6}打开|立即打开|app.{0,4}(内|中)?打开|open\\s+in\\s+app|open\\s+app|get\\s+the\\s+app/i;var idre=/(open.?app|openapp|open_app|launch.?app|go.?app|app.?open|open.?client|openbtn|open-btn|jumpapp|jump_app)/i;var docs=[];try{docs.push(document);}catch(e){}try{for(var f=0;f<window.frames.length&&f<6;f++){try{var d=window.frames[f].document;if(d&&d.documentElement)docs.push(d);}catch(e){}}}catch(e){}function lbl(el){var t=(el.innerText||el.textContent||'').replace(/\\s+/g,' ').trim();if(t)return t.substring(0,24);var a=(el.getAttribute&&(el.getAttribute('aria-label')||el.getAttribute('alt')||el.getAttribute('title')||el.id||''))||'';return String(a).replace(/\\s+/g,' ').substring(0,24);}var cands=[];for(var di=0;di<docs.length;di++){var doc=docs[di];try{var ii=doc.querySelectorAll('a,button,[role=button],[onclick],input[type=button],input[type=submit]');var i;var el,t,attr;for(i=0;i<ii.length&&i<1200;i++){el=ii[i];if(!el||el.__hlClicked)continue;t=(el.innerText||el.textContent||'').replace(/\\s+/g,' ').trim();attr=(el.id||'')+' '+(typeof el.className==='string'?el.className:'')+' '+(el.getAttribute('aria-label')||'')+' '+(el.getAttribute('alt')||'')+' '+(el.getAttribute('title')||'')+' '+(el.getAttribute('data-action')||'');if((t.length>0&&t.length<=28&&re.test(t))||re.test(attr)||idre.test(attr))cands.push({el:el,label:lbl(el),score:3});}var gg=doc.querySelectorAll('div,span,p,img,li');for(i=0;i<gg.length&&i<2500;i++){el=gg[i];if(!el||el.__hlClicked)continue;if(el.children&&el.children.length>6)continue;t=(el.innerText||el.textContent||'').replace(/\\s+/g,' ').trim();if(t.length===0||t.length>28||!re.test(t))continue;cands.push({el:el,label:lbl(el),score:1});}}catch(e){}}cands.sort(function(a,b){return b.score-a.score;});var clicked=[];var count=0;for(var c=0;c<cands.length&&count<12;c++){var e2=cands[c].el;if(e2.__hlClicked)continue;e2.__hlClicked=true;try{e2.dispatchEvent(new MouseEvent('mousedown',{bubbles:true,cancelable:true}));}catch(e){}try{e2.dispatchEvent(new MouseEvent('mouseup',{bubbles:true,cancelable:true}));}catch(e){}try{if(typeof e2.click==='function')e2.click();}catch(e){}clicked.push(cands[c].label);count++;try{var inner=e2.querySelector&&e2.querySelector('a,button,[role=button],[onclick]');if(inner&&!inner.__hlClicked){inner.__hlClicked=true;try{inner.click();}catch(e){}}}catch(e){}}window.__hlClickCount=(window.__hlClickCount||0)+count;var cap=window.__hlCap||[];window.__hlCap=[];return JSON.stringify({cap:cap,clicks:window.__hlClickCount||0,added:count,clicked:clicked});}catch(e){return JSON.stringify({cap:[],clicks:0,added:0,clicked:[]});}})()"

        // 收集渲染后的 DOM 属性 / 整段 HTML（最多 300KB），交给 Kotlin 正则再筛
        val collectJs = "(function(){try{var out=[];var attrs=['href','src','data-href','data-url','data-scheme','data-deeplink','data-link','data-appurl','data-action','onclick'];var docs=[];try{docs.push(document);}catch(e){}try{for(var f=0;f<window.frames.length&&f<6;f++){try{var d=window.frames[f].document;if(d&&d.documentElement)docs.push(d);}catch(e){}}}catch(e){}for(var di=0;di<docs.length;di++){var doc=docs[di];try{var els=doc.querySelectorAll('[href],[src],[data-href],[data-url],[data-scheme],[data-deeplink],[data-link],[data-appurl],[data-action],[onclick]');for(var i=0;i<els.length&&i<900;i++){var e=els[i];for(var j=0;j<attrs.length;j++){var v=e.getAttribute&&e.getAttribute(attrs[j]);if(v)out.push(String(v).substring(0,500));}}var html=doc.documentElement?doc.documentElement.innerHTML:'';if(html)out.push(html.length>300000?html.substring(0,300000):html);}catch(e){}}var frames=0;try{frames=window.frames.length;}catch(e){}var dl=0;try{var bt=(document.body&&document.body.innerText)||'';if(/(下载|安装).{0,8}(app|客户端|应用|体验)|立即体验|去应用商店|前往应用商店|应用商店下载|download.{0,8}app/i.test(String(bt).substring(0,20000)))dl=1;}catch(e){}var c=window.__hlCap||[];window.__hlCap=[];return JSON.stringify({cap:c,clicks:window.__hlClickCount||0,items:out,frames:frames,dl:dl});}catch(e){return JSON.stringify({cap:[],clicks:0,items:[],frames:0});}})()"

        main.postDelayed({ finish() }, 20000)
        stats["started"] = true
        main.post {
            try {
                val wv = WebView(this@MainActivity)
                val settings = wv.settings
                settings.javaScriptEnabled = true
                settings.domStorageEnabled = true
                settings.loadsImagesAutomatically = false
                settings.blockNetworkImage = true
                settings.userAgentString = "Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36"
                wv.webViewClient = object : WebViewClient() {
                    override fun shouldOverrideUrlLoading(view: WebView?, request: WebResourceRequest?): Boolean {
                        val u = request?.url?.toString() ?: return false
                        if (u.startsWith("http://") || u.startsWith("https://")) {
                            // 中间跳转页（zlink 等）常把真正的 App 地址放在 scheme= / android_scheme= 参数里，顺手提取
                            extractProbeLinks(u, captured)
                            return false
                        }
                        if (u.startsWith("about:") || u.startsWith("javascript:") || u.startsWith("data:") || u.startsWith("blob:")) return true
                        extractProbeLinks(u, captured)
                        return true
                    }

                    @Deprecated("Deprecated in Java")
                    override fun shouldOverrideUrlLoading(view: WebView?, u: String?): Boolean {
                        if (u.isNullOrEmpty()) return false
                        if (u.startsWith("http://") || u.startsWith("https://")) {
                            extractProbeLinks(u, captured)
                            return false
                        }
                        if (u.startsWith("about:") || u.startsWith("javascript:") || u.startsWith("data:") || u.startsWith("blob:")) return true
                        extractProbeLinks(u, captured)
                        return true
                    }

                    override fun onPageStarted(view: WebView?, u: String?, favicon: Bitmap?) {
                        super.onPageStarted(view, u, favicon)
                        if (!u.isNullOrEmpty()) extractProbeLinks(u, captured)
                        try {
                            view?.evaluateJavascript(hookJs, null)
                        } catch (_: Exception) {
                        }
                    }

                    override fun onPageFinished(view: WebView?, u: String?) {
                        super.onPageFinished(view, u)
                        stats["pageFinished"] = true
                        if (softPosted || finished) return
                        softPosted = true
                        // 多轮：收集 → 点击 → 再点击 → 再点击 → 收集后结束
                        main.postDelayed({
                            if (finished) return@postDelayed
                            try {
                                view?.evaluateJavascript(collectJs) { json -> harvestJsPayload(json, captured, stats) }
                            } catch (_: Exception) {
                            }
                        }, 900)
                        main.postDelayed({
                            if (finished) return@postDelayed
                            try {
                                view?.evaluateJavascript(clickJs) { json -> harvestJsPayload(json, captured, stats) }
                            } catch (_: Exception) {
                            }
                        }, 1600)
                        main.postDelayed({
                            if (finished) return@postDelayed
                            try {
                                view?.evaluateJavascript(clickJs) { json -> harvestJsPayload(json, captured, stats) }
                            } catch (_: Exception) {
                            }
                        }, 2900)
                        main.postDelayed({
                            if (finished) return@postDelayed
                            try {
                                view?.evaluateJavascript(clickJs) { json -> harvestJsPayload(json, captured, stats) }
                            } catch (_: Exception) {
                            }
                        }, 4100)
                        main.postDelayed({
                            if (finished) return@postDelayed
                            try {
                                view?.evaluateJavascript(collectJs) { json ->
                                    harvestJsPayload(json, captured, stats)
                                    finish()
                                }
                            } catch (_: Exception) {
                                finish()
                            }
                        }, 6500)
                    }
                }
                wv.webChromeClient = WebChromeClient()
                // 挂一个 1x1 透明视图，避免部分 ROM 对“未挂载 WebView”暂停脚本 / 定时器
                try {
                    val container = findViewById<android.view.ViewGroup>(android.R.id.content)
                    if (container != null) {
                        wv.layoutParams = android.view.ViewGroup.LayoutParams(1, 1)
                        wv.alpha = 0f
                        container.addView(wv)
                    }
                } catch (_: Exception) {
                }
                web = wv
                wv.loadUrl(url)
            } catch (e: Exception) {
                stats["error"] = e.javaClass.simpleName
                finish()
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "open" -> {
                        val url = call.argument<String>("url")
                        val pkg = call.argument<String>("package")
                        if (url.isNullOrEmpty()) {
                            result.success(false)
                        } else {
                            try {
                                val intent = if (url.startsWith("intent:")) {
                                    Intent.parseUri(url, Intent.URI_INTENT_SCHEME)
                                } else {
                                    Intent(Intent.ACTION_VIEW, Uri.parse(url))
                                }
                                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                if (!pkg.isNullOrEmpty()) {
                                    intent.setPackage(pkg)
                                }
                                startActivity(intent)
                                result.success(true)
                            } catch (e: Exception) {
                                result.success(false)
                            }
                        }
                    }
                    "resolve" -> {
                        val url = call.argument<String>("url")
                        val hint = call.argument<String>("hint")
                        if (url.isNullOrEmpty()) {
                            result.success(mapOf("packages" to emptyList<String>(), "labels" to emptyMap<String, String>(), "allCount" to 0, "browsers" to 0))
                        } else {
                            result.success(resolveDetailed(url, hint))
                        }
                    }
                    "probe" -> {
                        val url = call.argument<String>("url")
                        if (url.isNullOrEmpty() || (!url.startsWith("http://") && !url.startsWith("https://"))) {
                            result.success(mapOf("links" to emptyList<String>(), "stats" to mapOf("skipped" to true)))
                        } else {
                            probePage(url, result)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
"""


def patch_manifest() -> int:
    if not MANIFEST.exists():
        print(f"找不到 {MANIFEST}，是不是先跑 flutter create 失败了？", file=sys.stderr)
        return 1

    text = MANIFEST.read_text(encoding="utf-8")

    if "android.permission.INTERNET" not in text:
        text, n = re.subn(r"(\n\s*)<application", "\n" + EXTRA + r"\1<application", text, count=1)
        if n != 1:
            print("没有找到 <application 节点，manifest 结构可能变了", file=sys.stderr)
            return 1

    text, n = re.subn(r'android:label="[^"]*"', f'android:label="{APP_LABEL}"', text, count=1)
    if n != 1:
        print("没有找到 android:label，manifest 结构可能变了", file=sys.stderr)
        return 1

    MANIFEST.write_text(text, encoding="utf-8", newline="\n")
    print("---- patched manifest ----")
    print(text)
    return 0


def patch_main_activity() -> int:
    candidates = list(pathlib.Path("android/app/src/main").rglob("MainActivity.kt"))
    if not candidates:
        print("找不到 MainActivity.kt，模板结构可能变了", file=sys.stderr)
        return 1
    target = candidates[0]
    original = target.read_text(encoding="utf-8")
    m = re.search(r"^package\s+([\w.]+)", original, re.M)
    if not m:
        print("MainActivity.kt 里没有 package 声明", file=sys.stderr)
        return 1
    target.write_text(MAIN_ACTIVITY_TEMPLATE.replace("__PACKAGE__", m.group(1)), encoding="utf-8", newline="\n")
    print(f"---- patched {target} (package {m.group(1)}) ----")
    return 0


def patch_gradle() -> int:
    """把 release 构建改成用固定发布密钥签名（密码/别名从环境变量读，密钥文件由 CI 解密出来）。

    模板默认是 signingConfigs.getByName("debug")，每次 CI 新机器生成的调试签名都不一样，
    会导致新版覆盖安装时报"软件包与现有软件包存在冲突"。换成固定密钥后以后都能直接覆盖安装。
    """
    candidates = list(pathlib.Path("android/app").glob("build.gradle*"))
    if not candidates:
        print("找不到 android/app/build.gradle(.kts)", file=sys.stderr)
        return 1
    target = candidates[0]
    text = target.read_text(encoding="utf-8")
    original = text
    kts = target.name.endswith(".kts")

    if kts:
        block = """    signingConfigs {
        create("release") {
            storeFile = file(System.getenv("HYPERLINK_KEYSTORE_FILE") ?: "hyperlink-release.p12")
            storePassword = System.getenv("HYPERLINK_KEYSTORE_PASSWORD")
            keyAlias = System.getenv("HYPERLINK_KEY_ALIAS")
            keyPassword = System.getenv("HYPERLINK_KEY_PASSWORD")
        }
    }
"""
        text, n = re.subn(
            r'signingConfig\s*=\s*signingConfigs\.getByName\("debug"\)',
            'signingConfig = signingConfigs.getByName("release")',
            text, count=1, flags=re.IGNORECASE)
    else:
        block = """    signingConfigs {
        release {
            storeFile file(System.getenv("HYPERLINK_KEYSTORE_FILE") ?: "hyperlink-release.p12")
            storePassword System.getenv("HYPERLINK_KEYSTORE_PASSWORD")
            keyAlias System.getenv("HYPERLINK_KEY_ALIAS")
            keyPassword System.getenv("HYPERLINK_KEY_PASSWORD")
        }
    }
"""
        text, n = re.subn(
            r'signingConfig\s+signingConfigs\.debug',
            'signingConfig signingConfigs.release',
            text, count=1)

    if n == 0:
        print("!! 没有在 build.gradle 里找到 release 的 debug 签名配置，模板可能变了：", file=sys.stderr)
        print(original, file=sys.stderr)
        return 1

    m = re.search(r"\n([ \t]*)buildTypes\s*\{", text)
    if not m:
        print("!! 没有找到 buildTypes 块", file=sys.stderr)
        print(original, file=sys.stderr)
        return 1
    text = text[:m.start() + 1] + block + "\n" + text[m.start() + 1:]

    target.write_text(text, encoding="utf-8", newline="\n")
    print(f"---- patched {target} (release signing) ----")
    return 0


def main() -> int:
    rc = patch_manifest()
    if rc != 0:
        return rc
    rc = patch_main_activity()
    if rc != 0:
        return rc
    return patch_gradle()


if __name__ == "__main__":
    raise SystemExit(main())
