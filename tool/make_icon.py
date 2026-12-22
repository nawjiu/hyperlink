"""生成 App 图标 assets/icon/icon.png（1024x1024，圆角方形 + 白色碗和热气）。

本地跑一次即可：python tool/make_icon.py
需要 Pillow：pip install pillow
"""
import math
import os

from PIL import Image, ImageDraw

S = 3  # 3 倍超采样，最后缩回 1024 抗锯齿
BASE = 1024
W = BASE * S

BG = (255, 90, 60, 255)       # 番茄红 #FF5A3C
WHITE = (255, 255, 255, 255)


def sc(v: float) -> int:
    return int(round(v * S))


def main() -> None:
    img = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)

    # 圆角方形底色（四角透明；自适应图标下层用同色背景，看起来就是一块整色）
    d.rounded_rectangle([0, 0, W - 1, W - 1], radius=sc(230), fill=BG)

    # 蒸汽：三条向上飘的波浪线
    stroke = sc(34)
    for cx in (416, 512, 608):
        pts = []
        y0, y1 = 505, 330
        steps = 64
        for i in range(steps + 1):
            t = i / steps
            y = y0 + (y1 - y0) * t
            x = cx + 22 * math.sin(t * math.pi * 2)
            pts.append((sc(x), sc(y)))
        d.line(pts, fill=WHITE, width=stroke, joint="curve")
        for p in (pts[0], pts[-1]):
            r = stroke / 2
            d.ellipse([p[0] - r, p[1] - r, p[0] + r, p[1] + r], fill=WHITE)

    # 碗身：下半椭圆
    cx, cy, rx, ry = 512, 600, 250, 190
    pts = [
        (sc(cx + rx * math.cos(math.pi * i / 120)), sc(cy + ry * math.sin(math.pi * i / 120)))
        for i in range(121)
    ]
    pts.append((sc(cx - rx), sc(cy)))
    d.polygon(pts, fill=WHITE)

    # 碗沿：圆角横条
    d.rounded_rectangle([sc(232), sc(566), sc(792), sc(628)], radius=sc(31), fill=WHITE)

    # 碗沿和碗身之间留一条底色缝，让两层分得开
    d.rounded_rectangle([sc(292), sc(638), sc(732), sc(652)], radius=sc(7), fill=BG)

    img = img.resize((BASE, BASE), Image.LANCZOS)
    out = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets", "icon", "icon.png")
    os.makedirs(os.path.dirname(out), exist_ok=True)
    img.save(out)
    print("saved", out, img.size)


if __name__ == "__main__":
    main()
