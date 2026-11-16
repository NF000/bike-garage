"""占位图生成：为每辆自行车生成示意图片（模拟数据）。

后续接入真实图片源时，只需替换 mock_data 中的图片来源，
本模块可整体下线。
"""
import os
from PIL import Image, ImageDraw, ImageFont

STATIC_DIR = os.path.join(os.path.dirname(__file__), "static", "bikes")


def _font(size: int):
    try:
        return ImageFont.truetype("arial.ttf", size)
    except Exception:
        return ImageFont.load_default()


def _hex_to_rgb(h: str):
    h = h.lstrip("#")
    return tuple(int(h[i : i + 2], 16) for i in (0, 2, 4))


def generate_bike_image(path: str, title: str, subtitle: str, color_hex: str, index: int):
    w, h = 800, 600
    base = _hex_to_rgb(color_hex)
    img = Image.new("RGB", (w, h), base)
    draw = ImageDraw.Draw(img)
    # 装饰条纹，区分不同图片
    for i in range(0, w, 48):
        draw.rectangle([i, 0, i + 24, h], fill=tuple(max(0, c - 28) for c in base))
    draw.text((w // 2, h // 2 - 40), title, fill="white", font=_font(52), anchor="mm")
    draw.text((w // 2, h // 2 + 30), subtitle, fill="white", font=_font(28), anchor="mm")
    draw.text((w // 2, h - 44), f"预览图 {index}", fill="white", font=_font(22), anchor="mm")
    img.save(path)


def ensure_images(catalog: list):
    """确保每辆车的占位图存在，返回全部文件名列表。"""
    os.makedirs(STATIC_DIR, exist_ok=True)
    created = []
    for bike in catalog:
        color = bike.get("color", "#3366cc")
        count = bike.get("image_count", 3)
        for n in range(1, count + 1):
            fname = f"{bike['id']}_{n}.png"
            fpath = os.path.join(STATIC_DIR, fname)
            if not os.path.exists(fpath):
                generate_bike_image(
                    fpath,
                    bike["brand"],
                    f"{bike['model']}  ·  {n}/{count}",
                    color,
                    n,
                )
            created.append(fname)
    return created
