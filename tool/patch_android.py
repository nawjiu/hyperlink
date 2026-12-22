#!/usr/bin/env python3
"""CI 里生成 android/ 之后，把模板的 AndroidManifest.xml 改成片单需要的配置。

做的事情：
1. 应用名改成中文「片单」
2. 加上 INTERNET / ACCESS_NETWORK_STATE 权限
3. 加上 <queries>，让 Android 11+ 的 canLaunchUrl 能探测各视频 App 的 scheme 和浏览器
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
            <data android:scheme="https" android:host="*"/>
        </intent>
        <intent>
            <action android:name="android.intent.action.VIEW"/>
            <data android:scheme="http" android:host="*"/>
        </intent>
    </queries>
"""


def main() -> int:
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


if __name__ == "__main__":
    raise SystemExit(main())
