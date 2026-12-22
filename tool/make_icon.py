"""生成 App 图标 assets/icon/icon.png（1024x1024）。

Hyperlink 图标：亮蓝底色 + 白色链环（两个交叠的圆角环，斜 45°）。

本地跑一次即可：python tool/make_icon.py
需要 Pillow：pip install pillow
"""
import os

from PIL import Image, ImageDraw

S = 3  # 3 倍超采样，最后缩回 1024 抗锯齿
BASE = 1024
W = BASE * S

BG = (47, 107, 255, 255)      # 亮蓝 #2F6BFF
WHITE = (255, 255, 255, 255)


def sc(v: float) -> int:
    return int(round(v * S))


def main() -> None:
    img = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)

    # 圆角方形底色
    d.rounded_rectangle([0, 0, W - 1, W - 1], radius=sc(230), fill=BG)

    # 先在一张透明图层上画水平锁链：两个交叠的圆角环
    layer = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    ld = ImageDraw.Draw(layer)
    ring_w, ring_h, thick = 380, 236, 64
    cy = 512
    for cx in (404, 620):
        ld.rounded_rectangle(
            [sc(cx - ring_w / 2), sc(cy - ring_h / 2), sc(cx + ring_w / 2), sc(cy + ring_h / 2)],
            radius=sc(ring_h / 2),
            outline=WHITE,
            width=sc(thick),
        )

    # 逆时针转 45°（左下 → 右上，常见的"链接"方向），居中贴到底图上
    rotated = layer.rotate(45, resample=Image.BICUBIC, expand=True)
    img.alpha_composite(rotated, dest=((W - rotated.width) // 2, (W - rotated.height) // 2))

    img = img.resize((BASE, BASE), Image.LANCZOS)
    out = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets", "icon", "icon.png")
    os.makedirs(os.path.dirname(out), exist_ok=True)
    img.save(out)
    print("saved", out, img.size)


if __name__ == "__main__":
    main()
