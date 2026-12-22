"""生成 App 图标 assets/icon/icon.png（1024x1024）。

紫罗兰底色 + 两张叠放的白色卡片（代表多个分类的片单）+ 卡片上的播放三角。

本地跑一次即可：python tool/make_icon.py
需要 Pillow：pip install pillow
"""
import os

from PIL import Image, ImageDraw

S = 3  # 3 倍超采样，最后缩回 1024 抗锯齿
BASE = 1024
W = BASE * S

BG = (98, 91, 246, 255)        # 紫罗兰 #625BF6
CARD_BACK = (146, 141, 255, 255)  # 后面的浅色卡片
WHITE = (255, 255, 255, 255)


def sc(v: float) -> int:
    return int(round(v * S))


def rounded_triangle(d: ImageDraw.ImageDraw, cx: float, cy: float, size: float, fill) -> None:
    """朝右的圆角播放三角：size 为外接圆半径，三个顶点各补一个小圆做圆角。"""
    import math

    pts = []
    for ang in (0, 120, 240):
        rad = math.radians(ang)
        pts.append((cx + size * math.cos(rad), cy + size * math.sin(rad)))
    d.polygon([(sc(x), sc(y)) for x, y in pts], fill=fill)
    for x, y in pts:
        r = sc(size * 0.13)
        d.ellipse([sc(x) - r, sc(y) - r, sc(x) + r, sc(y) + r], fill=fill)


def main() -> None:
    img = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)

    # 圆角方形底色
    d.rounded_rectangle([0, 0, W - 1, W - 1], radius=sc(230), fill=BG)

    # 后面一张卡片（右上露出）
    d.rounded_rectangle([sc(290), sc(226), sc(812), sc(748)], radius=sc(96), fill=CARD_BACK)

    # 前面一张白色卡片
    d.rounded_rectangle([sc(212), sc(292), sc(734), sc(814)], radius=sc(96), fill=WHITE)

    # 卡片中的播放三角（视觉重心略向右偏一点更居中）
    rounded_triangle(d, 466, 553, 148, BG)

    img = img.resize((BASE, BASE), Image.LANCZOS)
    out = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets", "icon", "icon.png")
    os.makedirs(os.path.dirname(out), exist_ok=True)
    img.save(out)
    print("saved", out, img.size)


if __name__ == "__main__":
    main()
