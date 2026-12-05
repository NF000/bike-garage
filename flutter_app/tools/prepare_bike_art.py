"""把自行车照片加工成可直接用于 App / 桌面组件的成品图。

完整链路：抠图(去背景) → 自适应提亮 → 裁切留白 → 输出成品 PNG + 预览。

设计要点
--------
1. 抠图与后处理解耦。抠图后端两种，可插拔：
   - WorkBuddy 内置抠图服务：由 AI 会话调用，无需本地装包；
   - 本地 rembg：用户自行 `pip install "rembg[cpu]"` 后可用，完全离线。
   本脚本主要负责后处理：finish 模式吃已抠好的透明图；matting 模式调本地 rembg。
2. 自适应提亮是核心：深色车在近黑组件底上会融进去。按主体平均亮度算 gamma，
   暗车多提、亮车不动，只提亮不压暗（见 adaptive_lift）。
3. light 模式给浅色玻璃组件用：保留白车黑轮的真实配色（白车压成银灰增强浅底对比，
   黑轮不动），沿 alpha 加一圈中性石墨描边，车身轮廓清楚且仍是 App 里那辆车；
   不整体反相成剪影——那会让用户觉得「组件里不是我选的那辆」。蓝色只留给进度和保养提醒。
4. 只用 Pillow + numpy（app-bicycle 环境已具备），无其他依赖。

用法（PY = 你自己的 Python 解释器，需 Pillow + numpy）
----
  PY tools/prepare_bike_art.py finish  透明图.png      -o 输出目录
  PY tools/prepare_bike_art.py light   透明图.png      -o 输出目录
  PY tools/prepare_bike_art.py matting 原图.jpg        -o 输出目录
  PY tools/prepare_bike_art.py finish  图片目录        -o 输出目录   # 批量
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

BOX_W, BOX_H = 300, 150          # 组件里车图目标框（与布局一致）
OUT_W, OUT_H = 640, 480          # 成品统一画布（保留透明）
LIFT_FLOOR = 108                 # 主体平均亮度低于此值才提亮
LIFT_CAP = 1.9                   # gamma 上限，防噪点放大
IMG_EXTS = {".png", ".jpg", ".jpeg", ".webp", ".bmp"}


def adaptive_lift(src: Image.Image, floor: float = LIFT_FLOOR, cap: float = LIFT_CAP):
    """按主体平均亮度做 gamma 提亮：只提亮不压暗。

    mean >= floor 时原样返回；否则 gamma=log(mean/255)/log(floor/255)，
    暗部多提、高光保护，避免统一倍率把白车搞过曝。返回 (图, gamma, 原平均亮度)。
    """
    if src.mode != "RGBA":
        src = src.convert("RGBA")
    alpha = np.asarray(src.getchannel("A"))
    rgb = np.asarray(src.convert("RGB"), dtype=np.float32)
    lum = 0.2126 * rgb[:, :, 0] + 0.7152 * rgb[:, :, 1] + 0.0722 * rgb[:, :, 2]
    sel = alpha > 128
    if not sel.any():
        return src, 1.0, 0.0
    mean = float(lum[sel].mean())
    if mean >= floor:
        return src, 1.0, mean
    gamma = float(np.clip(np.log(max(mean, 12.0) / 255.0) / np.log(floor / 255.0), 1.0, cap))
    out = np.clip(255.0 * np.power(rgb / 255.0, 1.0 / gamma), 0, 255).astype(np.uint8)
    result = Image.fromarray(out, "RGB").convert("RGBA")
    result.putalpha(src.getchannel("A"))
    return result, gamma, mean


def recolor_for_light(src: Image.Image) -> Image.Image:
    """白车黑轮透明图 → 浅色组件专用：保留原配色 + 中性石墨描边。

    关键：不能整辆反相成单色剪影。用户在 App 里选的是白车黑轮，组件里也必须是
    同一辆，否则一眼就觉得「不是我那辆」。做法：
      - 亮部（白车架）压到银灰 ~218，和浅蓝卡拉开明度差但不失白车感；
      - 暗部（黑轮胎/坐垫）保持不动，保留真实材质层次；
      - 沿 alpha 外扩 2px 描一圈石墨边，白车在浅底上也有清楚轮廓。
    蓝色不碰，只留给进度条和保养提醒。
    """
    from PIL import ImageFilter

    if src.mode != "RGBA":
        src = src.convert("RGBA")
    src = trim_transparent(src)
    rgb = np.asarray(src.convert("RGB"), dtype=np.float32)
    lum = 0.2126 * rgb[:, :, 0] + 0.7152 * rgb[:, :, 1] + 0.0722 * rgb[:, :, 2]
    # 亮部压到 214~224：white -> silver，暗部（轮胎）几乎不动
    weight = np.clip((lum - 120.0) / 135.0, 0.0, 1.0)[:, :, None]
    target = np.array([214.0, 219.0, 224.0], dtype=np.float32)  # 冷银灰
    out = rgb * (1.0 - weight) + target * weight
    body = Image.fromarray(out.clip(0, 255).astype(np.uint8), "RGB").convert("RGBA")
    body.putalpha(src.getchannel("A"))

    # 描边：alpha 膨胀 2px，差值即外缘；填石墨色后叠在车身下面
    alpha = src.getchannel("A")
    dilated = alpha.filter(ImageFilter.MaxFilter(5))
    mask = Image.fromarray(
        np.maximum(np.asarray(dilated, dtype=np.int16) -
                   np.asarray(alpha, dtype=np.int16), 0).astype(np.uint8)
    )
    outline = Image.new("RGBA", src.size, (34, 38, 42, 0))
    outline.putalpha(mask)
    outline.alpha_composite(body)
    # 九号那种整车「浮」在卡上的落地阴影：alpha 高斯模糊 + 下偏移 + 冷灰染色。
    # 阴影需要画布余量，先按目标框缩放车身再加阴影，避免影子被裁掉。
    fitted = fit_contain(outline, OUT_W, OUT_H - 48)
    return add_ground_shadow(fitted)


def add_ground_shadow(
    body: Image.Image,
    blur: int = 14,
    offset_y: int = 10,
    opacity: float = 0.30,
) -> Image.Image:
    """给透明车身加柔和落地阴影，返回带余量画布的 RGBA 图。"""
    from PIL import ImageFilter

    pad_x, pad_top = blur * 2, blur
    pad_bottom = blur * 2 + offset_y
    canvas = Image.new(
        "RGBA", (body.width + pad_x * 2, body.height + pad_top + pad_bottom),
        (0, 0, 0, 0),
    )
    shadow_alpha = body.getchannel("A").filter(ImageFilter.GaussianBlur(blur))
    shadow_alpha = shadow_alpha.point(lambda v: int(v * opacity))
    shadow = Image.new("RGBA", body.size, (38, 52, 70, 0))
    shadow.putalpha(shadow_alpha)
    canvas.alpha_composite(shadow, (pad_x, pad_top + offset_y))
    canvas.alpha_composite(body, (pad_x, pad_top))
    return canvas


def trim_transparent(src: Image.Image) -> Image.Image:
    """裁掉四周全透明边（抠图服务常留一圈空画布）。"""
    bbox = src.getchannel("A").getbbox()
    return src.crop(bbox) if bbox else src


def fit_contain(src: Image.Image, box_w: int, box_h: int) -> Image.Image:
    """等比缩放到目标框内（contain），不拉伸不裁切。"""
    scale = min(box_w / src.width, box_h / src.height)
    size = (max(1, int(src.width * scale)), max(1, int(src.height * scale)))
    return src.resize(size, Image.Resampling.LANCZOS) if size != src.size else src


def make_art(src: Image.Image):
    """成品：保留透明 → 自适应提亮 → 居中放到统一画布。"""
    src = trim_transparent(src)
    lifted, gamma, mean = adaptive_lift(src)
    lifted = fit_contain(lifted, OUT_W, OUT_H)
    canvas = Image.new("RGBA", (OUT_W, OUT_H), (0, 0, 0, 0))
    canvas.alpha_composite(lifted, ((OUT_W - lifted.width) // 2, (OUT_H - lifted.height) // 2))
    return canvas, gamma, mean


def make_preview(art: Image.Image) -> Image.Image:
    """模拟深色组件效果，便于肉眼验收（仅预览，非交付物）。"""
    W, H = 500, 220
    BG, BLUE = (11, 11, 13), (77, 163, 255)
    card = Image.new("RGBA", (W, H), BG + (255,))
    bike = fit_contain(art, BOX_W, BOX_H)
    card.alpha_composite(bike, (8 + (BOX_W - bike.width) // 2, 12 + (BOX_H - bike.height) // 2))
    d = ImageDraw.Draw(card)
    d.rounded_rectangle((318, 150, 488, 154), radius=2, fill=(52, 52, 61, 255))
    d.rounded_rectangle((318, 150, 423, 154), radius=2, fill=BLUE + (255,))
    for k in range(3):
        x = 320 + k * 30
        d.ellipse((x, 175, x + 22, 197), fill=(26, 26, 31, 255), outline=BLUE + (255,), width=1)
    d.text((318, 20), "VOOK ONE", fill=(154, 154, 162, 255))
    d.text((318, 42), "1246", fill=(255, 255, 255, 255))
    d.text((318, 92), "next service", fill=BLUE + (255,))
    return card.convert("RGB")


def _font(size: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    """优先用系统无衬线字体，取不到就退回默认字体。"""
    for path in ("C:/Windows/Fonts/segoeui.ttf", "C:/Windows/Fonts/msyh.ttc"):
        try:
            return ImageFont.truetype(path, size)
        except OSError:
            pass
    return ImageFont.load_default()


def _gradient_card(w: int, h: int, radius: int, top, bottom) -> Image.Image:
    """竖向渐变圆角卡（对齐 widget_bg_light.xml 的 gradient angle=270）。"""
    grad = Image.new("RGB", (w, h))
    px = grad.load()
    for y in range(h):
        t = y / max(1, h - 1)
        row = tuple(int(top[i] * (1 - t) + bottom[i] * t) for i in range(3))
        for x in range(w):
            px[x, y] = row
    mask = Image.new("L", (w, h), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        (0, 0, w - 1, h - 1), radius=radius, fill=255)
    card = grad.convert("RGBA")
    card.putalpha(mask)
    return card


def make_light_preview(art: Image.Image, compact: bool = False) -> Image.Image:
    """模拟浅色玻璃组件效果（仅预览，非交付物）。与真实布局/资源同步。"""
    W, H = (220, 220) if compact else (500, 220)
    TOP, BOTTOM = (244, 248, 253), (220, 234, 248)   # #F4F8FD -> #DCEAF8
    STROKE = (206, 221, 240)
    BLUE, INK, MUTED = (47, 127, 224), (28, 32, 36), (138, 145, 152)
    card = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    bg = _gradient_card(W - 20, H - 20, 20, TOP, BOTTOM)
    ImageDraw.Draw(bg).rounded_rectangle(
        (0, 0, W - 21, H - 21), radius=20, outline=STROKE + (255,), width=1)
    card.alpha_composite(bg, (10, 10))
    d = ImageDraw.Draw(card)
    # 车名灰、里程深墨黑（九号参考图的绿色是电动车充电态，不是常态配色），km 灰
    d.text((28, 24), "VOOK ONE", font=_font(15), fill=MUTED + (255,))
    d.text((28, 44), "0", font=_font(44 if not compact else 38), fill=INK + (255,))
    d.text((84 if not compact else 72, 66), "km", font=_font(14), fill=MUTED + (255,))
    track_end = 250 if not compact else 196
    d.rounded_rectangle((28, 102, track_end, 107), radius=3, fill=(212, 226, 242, 255))
    d.rounded_rectangle((28, 102, 96, 107), radius=3, fill=BLUE + (255,))
    if compact:
        # 2x2：圆钮在里程行右侧，车图独占下方，整车不被遮挡
        _preview_button(card, 172, 56, INK)
        bike = fit_contain(art, 176, 108)
        card.alpha_composite(
            bike, (22 + (176 - bike.width) // 2, 98 + (108 - bike.height) // 2))
    else:
        bike = fit_contain(art, 230, 152)
        card.alpha_composite(
            bike, (256 + (230 - bike.width) // 2, 36 + (152 - bike.height) // 2))
        d.text((28, 122), "next service - 200 km", font=_font(12), fill=BLUE + (255,))
        for k in range(3):
            _preview_button(card, 30 + k * 34, 168, INK, plus=(k == 0),
                            search=(k == 1), arrow=(k == 2))
    return card.convert("RGB")


def _preview_button(
    card: Image.Image, x: int, y: int, ink,
    plus: bool = False, search: bool = False, arrow: bool = False,
) -> None:
    """画一枚白色圆钮 + 图标（预览用）。"""
    d = ImageDraw.Draw(card)
    cx, cy = x + 12, y + 12
    d.ellipse((x, y, x + 24, y + 24), fill=(255, 255, 255, 255),
              outline=(221, 225, 228, 255), width=1)
    if plus:
        d.line((cx, cy - 5, cx, cy + 5), fill=ink + (255,), width=2)
        d.line((cx - 5, cy, cx + 5, cy), fill=ink + (255,), width=2)
    elif search:
        d.ellipse((cx - 5, cy - 6, cx + 3, cy + 2), outline=ink + (255,), width=2)
        d.line((cx + 2, cy + 1, cx + 6, cy + 5), fill=ink + (255,), width=2)
    elif arrow:
        d.line((cx - 2, cy - 5, cx + 4, cy, cx - 2, cy + 5),
               fill=ink + (255,), width=2, joint="curve")
    # compact 默认无图标时给个加号，跟真实 2x2 记骑行一致
    if not (plus or search or arrow):
        d.line((cx, cy - 5, cx, cy + 5), fill=ink + (255,), width=2)
        d.line((cx - 5, cy, cx + 5, cy), fill=ink + (255,), width=2)


def local_matting(path: Path) -> Image.Image:
    """用本地 rembg 抠图（需用户自行安装 rembg[cpu]）。"""
    try:
        from rembg import remove
    except ImportError:
        raise SystemExit(
            "本地抠图需要 rembg。请在自己的终端运行：\n"
            '  python -m pip install "rembg[cpu]"\n'
            "或用 WorkBuddy 抠图服务先出透明图，再用 finish 模式。"
        )
    return remove(Image.open(path))


def process_one(src_img: Image.Image, name: str, out_dir: Path) -> dict:
    art, gamma, mean = make_art(src_img)
    art_path = out_dir / (name + "_art.png")
    preview_path = out_dir / (name + "_preview.png")
    art.save(art_path)
    make_preview(art).save(preview_path)
    return {"name": name, "gamma": round(gamma, 2), "mean": round(mean, 1),
            "art": str(art_path), "preview": str(preview_path)}


def collect_inputs(input_path: Path):
    if input_path.is_file():
        return [input_path]
    return sorted(p for p in input_path.iterdir() if p.suffix.lower() in IMG_EXTS)


def main() -> int:
    ap = argparse.ArgumentParser(description="自行车照片 → 组件成品图（抠图/提亮/裁切/预览）")
    ap.add_argument("mode", choices=["finish", "matting", "light"],
                    help="finish=透明底PNG提亮；light=透明底PNG转深蓝灰；matting=原图用本地rembg抠图")
    ap.add_argument("input", type=Path, help="图片文件或目录")
    ap.add_argument("-o", "--output", type=Path, required=True, help="输出目录")
    args = ap.parse_args()

    files = collect_inputs(args.input)
    if not files:
        raise SystemExit("没有找到图片：" + str(args.input))
    args.output.mkdir(parents=True, exist_ok=True)

    rows = []
    for f in files:
        img = local_matting(f) if args.mode == "matting" else Image.open(f)
        if args.mode in ("finish", "light") and img.mode != "RGBA":
            print("跳过（非透明底）：" + f.name)
            continue
        if args.mode == "light":
            art = recolor_for_light(img)
            preview = make_light_preview(art.convert("RGBA"))
            art_path = args.output / (f.stem + "_light.png")
            preview_path = args.output / (f.stem + "_light_preview.png")
            art.save(art_path)
            preview.save(preview_path)
            print("[%s] light -> %s" % (f.stem, art_path))
            continue
        row = process_one(img, f.stem, args.output)
        rows.append(row)
        print("[%s] mean=%s gamma=%s -> %s" % (row["name"], row["mean"], row["gamma"], row["art"]))

    print("\n完成 %d 张，输出目录：%s" % (len(rows), args.output))
    return 0


if __name__ == "__main__":
    sys.exit(main())
