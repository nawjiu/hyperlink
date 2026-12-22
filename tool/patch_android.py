#!/usr/bin/env python3
"""CI 里生成 android/ 之后，把模板改造成 Hyperlink 需要的样子。

做的事情：
1. AndroidManifest.xml：应用名改成「Hyperlink」、加网络权限、<queries> 声明各 App scheme（带 host="*"）
2. MainActivity.kt：写入一个极小原生通道 `hyperlink/launcher`，供 Dart 侧点名包名打开 App 深链
"""
import pathlib
import re
import sys

MANIFEST = pathlib.Path("android/app/src/main/AndroidManifest.xml")

APP_LABEL = "Hyperlink"
EXTRA = """    <uses-permission android:name="android.permission.INTERNET"/>
    <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE"/>
    <queries>
        <intent>
            <action android:name="android.intent.action.VIEW"/>
            <data android:scheme="snssdk1128" android:host="*"/>
        </intent>
        <intent>
            <action android:name="android.intent.action.VIEW"/>
            <data android:scheme="bilibili" android:host="*"/>
        </intent>
        <intent>
            <action android:name="android.intent.action.VIEW"/>
            <data android:scheme="vnd.youtube" android:host="*"/>
        </intent>
        <intent>
            <action android:name="android.intent.action.VIEW"/>
            <data android:scheme="kwai" android:host="*"/>
        </intent>
        <intent>
            <action android:name="android.intent.action.VIEW"/>
            <data android:scheme="xhsdiscover" android:host="*"/>
        </intent>
        <intent>
            <action android:name="android.intent.action.VIEW"/>
            <data android:scheme="zhihu" android:host="*"/>
        </intent>
        <intent>
            <action android:name="android.intent.action.VIEW"/>
            <data android:scheme="smzdm" android:host="*"/>
        </intent>
        <intent>
            <action android:name="android.intent.action.VIEW"/>
            <data android:scheme="openApp.jdMobile" android:host="*"/>
        </intent>
        <intent>
            <action android:name="android.intent.action.VIEW"/>
            <data android:scheme="openapp.jdmobile" android:host="*"/>
        </intent>
        <intent>
            <action android:name="android.intent.action.VIEW"/>
            <data android:scheme="https" android:host="*"/>
        </intent>
        <intent>
            <action android:name="android.intent.action.VIEW"/>
            <data android:scheme="http" android:host="*"/>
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
import org.json.JSONTokener

/**
 * Hyperlink：自带一个极小的原生通道 hyperlink/launcher。
 * - open(url, package?)：ACTION_VIEW 发 Intent；传 package 就 setPackage 点名目标 App；支持 intent://。
 * - resolve(url)：返回系统里能打开该网址/深链的「非浏览器」App 包名（浏览器「在 App 中打开」用的同一套 App Links 匹配）。
 * - probe(url)：用隐藏 WebView 真正加载页面、执行 JS，拦截运行时产生的 xxx:// / intent:// 跳转。
 *   静态 HTML 里找不到线索的页面（深链由脚本动态拼接 / 点按钮才触发）靠它兜底。
 */
class MainActivity : FlutterActivity() {
    private val channelName = "hyperlink/launcher"
    private var probing = false

    private val probeReg = Regex("intent://[^\\s\"'<>\\\\]+|[a-zA-Z][a-zA-Z0-9+.\\-]{1,24}://[^\\s\"'<>\\\\]{2,460}")

    // 浏览器类包名（识别「能打开网址的 App」时排除掉）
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

    private fun resolvePackages(url: String): List<String> {
        return try {
            val intent = if (url.startsWith("intent:")) {
                Intent.parseUri(url, Intent.URI_INTENT_SCHEME)
            } else {
                Intent(Intent.ACTION_VIEW, Uri.parse(url))
            }
            intent.addCategory(Intent.CATEGORY_BROWSABLE)
            val list = packageManager.queryIntentActivities(intent, PackageManager.MATCH_DEFAULT_ONLY)
            val seen = LinkedHashSet<String>()
            for (ri in list) {
                val pkg = ri.activityInfo?.packageName ?: continue
                if (pkg == packageName) continue
                if (isBrowserPackage(pkg)) continue
                seen.add(pkg)
            }
            seen.toList()
        } catch (e: Exception) {
            emptyList()
        }
    }

    private fun extractProbeLinks(text: String?, out: MutableSet<String>) {
        if (text.isNullOrEmpty()) return
        val cleaned = text.replace("&amp;", "&").replace("\\/", "/")
        for (m in probeReg.findAll(cleaned)) {
            val raw = m.value.trim()
            if (raw.length in 5..800) out.add(raw)
        }
    }

    private fun harvestJsPayload(json: String?, out: MutableSet<String>) {
        if (json.isNullOrEmpty() || json == "null") return
        try {
            val decoded = JSONTokener(json).nextValue()
            if (decoded !is String) return
            val arr = JSONArray(decoded)
            for (i in 0 until arr.length()) {
                extractProbeLinks(arr.optString(i), out)
            }
        } catch (_: Exception) {
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun probePage(url: String, result: MethodChannel.Result) {
        if (probing) {
            result.success(emptyList<String>())
            return
        }
        probing = true
        val main = Handler(Looper.getMainLooper())
        val captured = LinkedHashSet<String>()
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
            result.success(captured.toList())
        }

        // 点一下页面里“打开App / 在App中打开”之类的按钮，再返回脚本钩子攒到的地址
        val clickJs = "(function(){try{var re=/(打开|前往|启动|跳转|去).{0,6}(app|客户端|应用)|在.{0,4}(app|应用).{0,4}打开|立即打开|open\\s+in\\s+app|open\\s+app/i;var all=document.querySelectorAll('a,button,div,span');var clicked=0;for(var i=0;i<all.length&&clicked<3;i++){var el=all[i];if(el.children&&el.children.length>2)continue;var t=(el.innerText||el.textContent||'').trim();if(t.length>0&&t.length<=16&&re.test(t)){try{el.click();clicked++;}catch(e){}}}var c=window.__hlCap||[];window.__hlCap=[];return JSON.stringify(c);}catch(e){return '[]';}})()"
        // 把渲染后的 DOM 属性 / 整段 HTML 收集回来，交给原生正则再筛一遍
        val collectJs = "(function(){try{var out=[];function rec(v){if(v&&typeof v==='string')out.push(v);}var attrs=['href','data-href','data-url','data-scheme','data-deeplink','data-link','onclick'];var els=document.querySelectorAll('a[href],[data-href],[data-url],[data-scheme],[data-deeplink],[data-link],[onclick]');for(var i=0;i<els.length&&i<600;i++){var e=els[i];for(var j=0;j<attrs.length;j++){var v=e.getAttribute(attrs[j]);if(v)rec(v);}}var html=document.documentElement?document.documentElement.innerHTML:'';if(html)out.push(html.length>300000?html.substring(0,300000):html);return JSON.stringify(out);}catch(e){return '[]';}})()"
        // 页面一开始就挂钩 window.open 等，记下脚本动态拼出来的跳转地址
        val hookJs = "(function(){try{if(window.__hlHooked)return;window.__hlHooked=true;window.__hlCap=window.__hlCap||[];window.__hlRec=function(u){try{if(typeof u==='string'&&u.length>2)window.__hlCap.push(u);}catch(e){}};var _o=window.open;window.open=function(u){window.__hlRec(String(u));try{return _o?_o.apply(window,arguments):null;}catch(e){return null;}};}catch(e){}})()"

        main.postDelayed({ finish() }, 15000)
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
                        if (u.startsWith("http://") || u.startsWith("https://")) return false
                        if (u.startsWith("about:") || u.startsWith("javascript:") || u.startsWith("data:") || u.startsWith("blob:")) return true
                        extractProbeLinks(u, captured)
                        return true
                    }

                    @Deprecated("Deprecated in Java")
                    override fun shouldOverrideUrlLoading(view: WebView?, u: String?): Boolean {
                        if (u.isNullOrEmpty()) return false
                        if (u.startsWith("http://") || u.startsWith("https://")) return false
                        if (u.startsWith("about:") || u.startsWith("javascript:") || u.startsWith("data:") || u.startsWith("blob:")) return true
                        extractProbeLinks(u, captured)
                        return true
                    }

                    override fun onPageStarted(view: WebView?, u: String?, favicon: Bitmap?) {
                        super.onPageStarted(view, u, favicon)
                        try {
                            view?.evaluateJavascript(hookJs, null)
                        } catch (_: Exception) {
                        }
                    }

                    override fun onPageFinished(view: WebView?, u: String?) {
                        super.onPageFinished(view, u)
                        if (softPosted || finished) return
                        softPosted = true
                        main.postDelayed({
                            if (finished) return@postDelayed
                            try {
                                view?.evaluateJavascript(collectJs) { json -> harvestJsPayload(json, captured) }
                            } catch (_: Exception) {
                            }
                        }, 700)
                        main.postDelayed({
                            if (finished) return@postDelayed
                            try {
                                view?.evaluateJavascript(clickJs) { json -> harvestJsPayload(json, captured) }
                            } catch (_: Exception) {
                            }
                        }, 1400)
                        main.postDelayed({
                            if (finished) return@postDelayed
                            try {
                                view?.evaluateJavascript(collectJs) { json ->
                                    harvestJsPayload(json, captured)
                                    finish()
                                }
                            } catch (_: Exception) {
                                finish()
                            }
                        }, 3000)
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
                        if (url.isNullOrEmpty()) {
                            result.success(emptyList<String>())
                        } else {
                            result.success(resolvePackages(url))
                        }
                    }
                    "probe" -> {
                        val url = call.argument<String>("url")
                        if (url.isNullOrEmpty() || (!url.startsWith("http://") && !url.startsWith("https://"))) {
                            result.success(emptyList<String>())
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
