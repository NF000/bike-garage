"""生成桌面组件选择器预览图（静态 PNG，精确复刻 res/layout 的布局与配色）。

为什么用脚本画而不是 AI 生图：预览必须和真实组件长得一样，AI 生成不可控。
为什么提交脚本：布局改了能重新生成，避免预览图与组件脱节。

配色直接从 res 资源派生，避免脚本与 XML 各存一份后漂移。
当前样式：方案 A 深空驾驶舱（近黑底 + 亮蓝 + 白车身，对齐 App 深色风）。

依赖：xim-img conda 环境的 Pillow（WorkBuddy 内置 Python 无 Pillow）。
运行：
  /d/software/miniconda3/envs/xim-img/python.exe tools/gen_widget_preview.py
"""

import re
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

HERE = Path(__file__).resolve().parent
RES = HERE.parent / "android" / "app" / "src" / "main" / "res" / "drawable"
LAYOUT = RES.parent / "layout"
BIKE = HERE.parent / "assets" / "bikes" / "vook_one_cutout.png"


def _attrs(path: Path, name: str) -> list[str]:
    """从 XML 读取指定属性名的 #RRGGBB 值，按出现顺序返回。"""
    return re.findall(rf'android:{name}="#([0-9A-Fa-f]{{6}})"', path.read_text(encoding="utf-8"))


def _rgb(value: str) -> tuple[int, int, int]:
    return tuple(int(value[i:i + 2], 16) for i in (0, 2, 4))


def _one(path: Path, name: str) -> tuple[int, int, int]:
    vals = _attrs(path, name)
    assert len(vals) >= 1, f"{path.name} 应有 android:{name}，实际为空"
    return _rgb(vals[0])


# 背景：widget_bg 现在是纯色 solid（近黑底），从资源派生
BG = _one(RES / "widget_bg.xml", "color")
# 进度：从 widget_progress 的两个 solid 派生（轨道 / 填充）
_progress = _attrs(RES / "widget_progress.xml", "color")
assert len(_progress) == 2, f"widget_progress 应有轨道/填充两色，实际 {_progress}"
TRACK, PROGRESS = (_rgb(h) for h in _progress)
# 圆钮底色：从 widget_circle_button 的 solid 派生
BTN_BG = _one(RES / "widget_circle_button.xml", "color")
# 布局 textColor 出现顺序：车名 / 里程数字 / 单位 / 保养 / 间隔点 / 位置
_text = _attrs(LAYOUT / "bike_widget.xml", "textColor")
assert len(_text) == 6, f"布局 textColor 应为 6 个（车名/数字/单位/保养/间隔点/位置），实际 {len(_text)}"
NAME, NUM, UNIT, SERVICE, DOT, LOC = (_rgb(h) for h in _text)
BTN_TEXT = PROGRESS  # 图标亮蓝，与进度同色系

FONT_REG = "C:/Windows/Fonts/msyh.ttc"
FONT_BOLD = "C:/Windows/Fonts/msyhbd.ttc"


def font(size: int, bold: bool = False) -> ImageFont.FreeTypeFont:
    return ImageFont.truetype(FONT_BOLD if bold else FONT_REG, size)


def solid_bg(w: int, h: int, radius: int) -> Image.Image:
    """近黑纯色圆角底，与 widget_bg.xml 的 solid + corners 一致。"""
    img = Image.new("RGBA", (w, h), (*BG, 255))
    mask = Image.new("L", (w, h), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, w - 1, h - 1), radius=radius, fill=255)
    img.putalpha(mask)
    return img


def paste_bike(base: Image.Image, box: tuple[int, int, int, int]) -> None:
    """把透明抠图的白车身按比例 contain 进 box。"""
    l, t, r, b = box
    bw, bh = r - l, b - t
    bike = Image.open(BIKE).convert("RGBA")
    scale = min(bw / bike.width, bh / bike.height)
    new = (max(1, round(bike.width * scale)), max(1, round(bike.height * scale)))
    bike = bike.resize(new, Image.Resampling.LANCZOS)
    x = l + (bw - new[0]) // 2
    y = t + (bh - new[1]) // 2
    base.alpha_composite(bike, (x, y))


SCALE = 2


def draw_progress(d: ImageDraw.ImageDraw, box: tuple[int, int, int, int], ratio: float) -> None:
    l, t, r, b = box
    d.rounded_rectangle(box, radius=3 * SCALE, fill=TRACK)
    if ratio > 0:
        filled = l + max(6 * SCALE, round((r - l) * ratio))
        d.rounded_rectangle((l, t, filled, b), radius=3 * SCALE, fill=PROGRESS)


def circle_button(d: ImageDraw.ImageDraw, cx: int, cy: int, radius: int, glyph: str) -> None:
    """深灰圆钮 + 亮蓝线性图标。"""
    d.ellipse((cx - radius, cy - radius, cx + radius, cy + radius), fill=(*BTN_BG, 255),
              outline=(*TRACK, 255), width=1)
    c = BTN_TEXT
    if glyph == "plus":
        d.line((cx - 7, cy, cx + 7, cy), fill=c, width=2 * SCALE)
        d.line((cx, cy - 7, cx, cy + 7), fill=c, width=2 * SCALE)
    elif glyph == "wrench":
        d.arc((cx - 7, cy - 7, cx + 3, cy + 3), start=45, end=315, fill=c, width=2 * SCALE)
        d.line((cx + 2, cy + 2, cx + 8, cy + 8), fill=c, width=2 * SCALE)
    else:
        d.line((cx - 5, cy - 7, cx + 3, cy, cx - 5, cy + 7), fill=c, width=2 * SCALE)


def draw_large(path: Path) -> None:
    """4x2：250x110dp @2x = 500x220。左列：车名/数字/进度/圆钮；右列：车图/保养/位置。"""
    S = SCALE
    w, h = 250 * S, 110 * S
    img = solid_bg(w, h, 24 * S)
    d = ImageDraw.Draw(img)

    pad_l, pad_t, pad_r, pad_b = 16 * S, 12 * S, 12 * S, 10 * S
    col_w = (w - pad_l - pad_r) // 2

    # 左列：车名 + 数字 + 进度 + 圆钮
    d.text((pad_l, pad_t - 2 * S), "VOOK ONE", font=font(12 * S), fill=NAME)
    num_y = pad_t + 14 * S
    d.text((pad_l, num_y), "1246", font=font(32 * S, True), fill=NUM)
    num_w = d.textlength("1246", font=font(32 * S, True))
    d.text((pad_l + num_w + 4 * S, num_y + 20 * S), "km", font=font(12 * S), fill=UNIT)
    draw_progress(d, (pad_l, num_y + 40 * S, pad_l + col_w - 10 * S, num_y + 45 * S), 0.57)

    cy = h - pad_b - 14 * S
    circle_button(d, pad_l + 14 * S, cy, 14 * S, "plus")
    circle_button(d, pad_l + 44 * S, cy, 14 * S, "wrench")
    circle_button(d, pad_l + 74 * S, cy, 14 * S, "arrow")

    # 右列：车图 + 保养状态 + 位置
    paste_bike(img, (pad_l + col_w + 4 * S, pad_t - 2 * S, w - pad_r + 4 * S, h - pad_b - 26 * S))
    cx = pad_l + col_w + (w - pad_l - col_w) // 2
    d.text((cx, h - pad_b - 20 * S), "保养 · 剩 62 km",
           font=font(9 * S), fill=SERVICE, anchor="ma")
    d.text((cx, h - pad_b - 8 * S), "长安马三 · 鲜牛羊肉店…",
           font=font(10 * S), fill=LOC, anchor="ma")

    img.save(path)


def draw_small(path: Path) -> None:
    """2x2：110x110dp @2x = 220x220。车名 + 大数字 + 进度 + 车图 + 记账钮。"""
    S = SCALE
    w, h = 110 * S, 110 * S
    img = solid_bg(w, h, 24 * S)
    d = ImageDraw.Draw(img)

    pad_l, pad_t, pad_r, pad_b = 14 * S, 12 * S, 12 * S, 10 * S
    d.text((pad_l, pad_t - 2 * S), "VOOK ONE", font=font(11 * S), fill=NAME)

    num_y = pad_t + 10 * S
    d.text((pad_l, num_y), "1246", font=font(25 * S, True), fill=NUM)
    num_w = d.textlength("1246", font=font(25 * S, True))
    d.text((pad_l + num_w + 4 * S, num_y + 16 * S), "km", font=font(11 * S), fill=UNIT)
    draw_progress(d, (pad_l, num_y + 38 * S, w - pad_r - 10 * S, num_y + 42 * S), 0.57)

    paste_bike(img, (pad_l + 10 * S, num_y + 50 * S, w - pad_r + 6 * S, h - pad_b + 4 * S))
    circle_button(d, pad_l + 16 * S, h - pad_b - 16 * S, 15 * S, "plus")

    img.save(path)


if __name__ == "__main__":
    RES.mkdir(parents=True, exist_ok=True)
    draw_large(RES / "widget_preview.png")
    draw_small(RES / "widget_preview_small.png")
    print("generated:")
    for p in (RES / "widget_preview.png", RES / "widget_preview_small.png"):
        print(f"  {p}  {Image.open(p).size}")
