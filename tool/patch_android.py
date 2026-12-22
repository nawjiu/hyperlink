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

MAIN_ACTIVITY_TEMPLATE = """package __PACKAGE__

import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Hyperlink：自带一个极小的原生通道 hyperlink/launcher。
 * - open(url, package?)：用 ACTION_VIEW 发 Intent；传了 package 就 setPackage 点名目标 App，
 *   也支持 intent:// 形式的地址（Intent.parseUri）。不依赖系统可见性 / App Links 校验，不会被浏览器截走。
 * - resolve(url)：返回系统里能打开该网址/深链的「非浏览器」App 包名列表。
 *   浏览器里「在 App 中打开」用的就是这套 App Links 匹配，解析页面时拿来当通用跳转线索。
 */
class MainActivity : FlutterActivity() {
    private val channelName = "hyperlink/launcher"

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
