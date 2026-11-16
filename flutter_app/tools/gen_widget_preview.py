"""生成桌面组件选择器预览图（静态 PNG，精确复刻 res/layout 的布局与配色）。

为什么用脚本画而不是 AI 生图：预览必须和真实组件长得一样，AI 生成不可控。
为什么提交脚本：布局改了能重新生成，避免预览图与组件脱节。

依赖：xim-img conda 环境的 Pillow（WorkBuddy 内置 Python 无 Pillow）。
运行：
  /d/software/miniconda3/envs/xim-img/python.exe tools/gen_widget_preview.py
"""

from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

HERE = Path(__file__).resolve().parent
RES = HERE.parent / "android" / "app" / "src" / "main" / "res" / "drawable"
BIKE = HERE.parent / "assets" / "bikes" / "vook_one_widget.png"

# 与 res/drawable/widget_bg.xml 一致：顶部 #EDF7FE → 底部 #D7ECF9 竖向渐变
BG_TOP = (0xED, 0xF7, 0xFE)
BG_BOTTOM = (0xD7, 0xEC, 0xF9)
INK = (0x0B, 0x3B, 0x5A)      # 标题 / 里程主色
INK_MID = (0x5B, 0x7A, 0x8C)  # km 单位
INK_SOFT = (0x7E, 0x97, 0xA6) # 已行驶
TRACK = (0xCF, 0xE6, 0xF5)    # 进度条底
PROGRESS = (0x33, 0xA6, 0xE8) # 进度条填充
CHIP_TEXT = (0x33, 0x68, 0x8C)

FONT_REG = "C:/Windows/Fonts/msyh.ttc"
FONT_BOLD = "C:/Windows/Fonts/msyhbd.ttc"


def font(size: int, bold: bool = False) -> ImageFont.FreeTypeFont:
    return ImageFont.truetype(FONT_BOLD if bold else FONT_REG, size)


def rounded_gradient(w: int, h: int, radius: int) -> Image.Image:
    """竖向渐变 + 圆角矩形，圆角外用透明。"""
    grad = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    px = grad.load()
    for y in range(h):
        t = y / max(1, h - 1)
        c = tuple(round(BG_TOP[i] + (BG_BOTTOM[i] - BG_TOP[i]) * t) for i in range(3)) + (255,)
        for x in range(w):
            px[x, y] = c
    mask = Image.new("L", (w, h), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, w - 1, h - 1), radius=radius, fill=255)
    grad.putalpha(mask)
    return grad


def paste_bike(base: Image.Image, box: tuple[int, int, int, int]) -> None:
    """把透明车图按比例 contain 进 box。"""
    l, t, r, b = box
    bw, bh = r - l, b - t
    bike = Image.open(BIKE).convert("RGBA")
    scale = min(bw / bike.width, bh / bike.height)
    new = (max(1, round(bike.width * scale)), max(1, round(bike.height * scale)))
    bike = bike.resize(new, Image.Resampling.LANCZOS)
    x = l + (bw - new[0]) // 2
    y = t + (bh - new[1]) // 2
    base.alpha_composite(bike, (x, y))


def draw_progress(d: ImageDraw.ImageDraw, box: tuple[int, int, int, int], ratio: float) -> None:
    l, t, r, b = box
    d.rounded_rectangle(box, radius=3, fill=TRACK)
    if ratio > 0:
        filled = l + max(4, round((r - l) * ratio))
        d.rounded_rectangle((l, t, filled, b), radius=3, fill=PROGRESS)


def draw_large(path: Path) -> None:
    """4x2：250x110dp @2x = 500x220。左列 型号顶/里程中/类别底，右列 位置+车图。"""
    S = 2
    w, h = 250 * S, 110 * S
    img = rounded_gradient(w, h, 22 * S)
    d = ImageDraw.Draw(img)

    pad_l, pad_t, pad_r, pad_b = 16 * S, 12 * S, 10 * S, 10 * S
    left_w = round((w - pad_l - pad_r) * (1 / 1.95))  # weight 1 : 0.95

    # 型号（钉顶）
    d.text((pad_l, pad_t - 2 * S), "VOOK ONE", font=font(14 * S, True), fill=INK)

    # 中段里程 + 进度条：垂直居中于剩余空间
    mid_top = pad_t + 22 * S
    mid_bottom = h - pad_b - 22 * S
    mid_center = (mid_top + mid_bottom) // 2
    # 里程数字 + km + 已行驶（基线对齐）
    num_y = mid_center - 22 * S
    d.text((pad_l, num_y), "1246", font=font(27 * S, True), fill=INK)
    num_w = d.textlength("1246", font=font(27 * S, True))
    d.text((pad_l + num_w + 3 * S, num_y + 9 * S), "km", font=font(10 * S), fill=INK_MID)
    km_w = d.textlength("km", font=font(10 * S))
    d.text((pad_l + num_w + 3 * S + km_w + 5 * S, num_y + 11 * S), "已行驶",
           font=font(9 * S), fill=INK_SOFT)
    draw_progress(d, (pad_l, num_y + 34 * S, pad_l + left_w - 8 * S, num_y + 38 * S), 0.62)

    # 底部类别胶囊
    chip = (pad_l, h - pad_b - 16 * S, pad_l + 48 * S, h - pad_b + 2 * S)
    d.rounded_rectangle(chip, radius=10 * S, fill=(255, 255, 255, 0x5C))
    d.text((pad_l + 9 * S, h - pad_b - 15 * S), "公路车", font=font(10 * S), fill=CHIP_TEXT)

    # 右列：位置 + 车图
    right_l = pad_l + left_w + 8 * S
    d.text((w - pad_r, pad_t - 2 * S), "小区车库", font=font(11 * S, True), fill=INK, anchor="ra")
    paste_bike(img, (right_l, pad_t + 12 * S, w - pad_r + 4 * S, h - pad_b + 4 * S))

    img.save(path)


def draw_small(path: Path) -> None:
    """2x2：110x110dp @2x = 220x220。型号 + 里程数字 + 车图。"""
    S = 2
    w, h = 110 * S, 110 * S
    img = rounded_gradient(w, h, 22 * S)
    d = ImageDraw.Draw(img)

    pad_l, pad_t, pad_r, pad_b = 12 * S, 10 * S, 12 * S, 4 * S
    d.text((pad_l, pad_t - 2 * S), "VOOK ONE", font=font(13 * S, True), fill=INK)

    d.text((pad_l, pad_t + 20 * S), "1246", font=font(18 * S, True), fill=INK)
    num_w = d.textlength("1246", font=font(18 * S, True))
    d.text((pad_l + num_w + 2 * S, pad_t + 26 * S), "km", font=font(9 * S), fill=INK_MID)

    paste_bike(img, (pad_l, pad_t + 52 * S, w - pad_r + 4 * S, h - pad_b + 4 * S))

    img.save(path)


if __name__ == "__main__":
    RES.mkdir(parents=True, exist_ok=True)
    draw_large(RES / "widget_preview.png")
    draw_small(RES / "widget_preview_small.png")
    print("generated:")
    for p in (RES / "widget_preview.png", RES / "widget_preview_small.png"):
        print(f"  {p}  {Image.open(p).size}")
