"""生成自行车车库 App 启动图标（可复现，不用 AI 生图）。

产出：
- mipmap-anydpi-v26/ic_launcher.xml      Android 8+ 自适应图标声明
- mipmap-*/ic_launcher_foreground.png     自适应前景（108dp，透明底）
- mipmap-*/ic_launcher.png / _round.png   传统方形 / 圆形图标（Android 7-）
- values/ic_launcher_background.xml       自适应背景色

图形是一辆简洁的自行车线条，配色取 App 主色 #0E7C7B + 白。
运行：/d/software/miniconda3/envs/xim-img/python.exe tools/gen_launcher_icons.py
"""
from pathlib import Path
from PIL import Image, ImageDraw

RES = Path(__file__).resolve().parents[1] / "android" / "app" / "src" / "main" / "res"

PRIMARY = (14, 124, 123, 255)      # #0E7C7B
PRIMARY_DARK = (10, 94, 93, 255)   # #0A5E5D
WHITE = (255, 255, 255, 255)

DENSITIES = {
    "mdpi": 48,
    "hdpi": 72,
    "xhdpi": 96,
    "xxhdpi": 144,
    "xxxhdpi": 192,
}
# 自适应前景基准 108dp，按 4x 出图 432px（系统自动按密度缩放）
FG_SIZE = 432
S = 4  # 超采样倍数，先大后缩获得抗锯齿


def draw_bike(d: ImageDraw.ImageDraw, cx: float, cy: float, scale: float,
              color, wheel_r: float, line_w: float) -> None:
    """在 (cx, cy) 附近画一辆自行车。scale=1 时整图约 100×72。"""
    def p(x: float, y: float) -> tuple[float, float]:
        return (cx + (x - 50) * scale, cy + (y - 50) * scale)

    rear = p(28, 64)
    front = p(72, 64)
    crank = p(50, 64)
    seat_top = p(43, 37)
    head_top = p(64, 36)
    head_bot = p(68, 60)
    r = wheel_r * scale

    for center in (rear, front):
        d.ellipse([center[0] - r, center[1] - r,
                   center[0] + r, center[1] + r],
                  outline=color, width=max(1, int(line_w * scale)))
    # 车架：后轮→中轴→座管顶→后轮（后三角） + 中轴→头管下→头管上→座管顶（前三角）
    d.line([rear, crank, seat_top, rear], fill=color,
           width=max(1, int(line_w * scale)), joint="curve")
    d.line([crank, head_bot, head_top, seat_top], fill=color,
           width=max(1, int(line_w * scale)), joint="curve")
    d.line([head_bot, front], fill=color, width=max(1, int(line_w * scale)))
    # 车把与座垫
    d.line([head_top, p(70, 32)], fill=color, width=max(1, int(line_w * scale)))
    d.line([p(65, 32), p(75, 32)], fill=color, width=max(1, int(line_w * scale)))
    d.line([p(37, 35), p(49, 35)], fill=color, width=max(2, int(line_w * 1.4 * scale)))


def make_adaptive_foreground() -> None:
    """透明底 + 白色自行车，落在中心安全区内。"""
    big = FG_SIZE * S
    img = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    # 自适应图标安全区是中心 66% 直径的圆，图案必须收在里面才不会被裁切
    draw_bike(d, big / 2, big / 2, big / 100 * 0.78, WHITE,
              wheel_r=14, line_w=3.6)
    img = img.resize((FG_SIZE, FG_SIZE), Image.LANCZOS)
    # 前景只需一份高清图，放 xxxhdpi 由系统按密度缩放
    out = RES / "mipmap-xxxhdpi" / "ic_launcher_foreground.png"
    out.parent.mkdir(parents=True, exist_ok=True)
    img.save(out)
    print("wrote", out)


def make_legacy(size: int, round_: bool) -> Image.Image:
    """传统图标：实色底 + 白自行车，先 4x 绘制再缩小抗锯齿。"""
    big = size * S
    img = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    bg = PRIMARY_DARK
    if round_:
        d.ellipse([0, 0, big - 1, big - 1], fill=bg)
    else:
        radius = int(big * 0.22)
        d.rounded_rectangle([0, 0, big - 1, big - 1], radius=radius, fill=bg)
    draw_bike(d, big / 2, big / 2 + big * 0.02, big / 100,
              WHITE, wheel_r=14, line_w=3.6)
    return img.resize((size, size), Image.LANCZOS)


def make_legacy_icons() -> None:
    for density, size in DENSITIES.items():
        folder = RES / f"mipmap-{density}"
        folder.mkdir(parents=True, exist_ok=True)
        square = make_legacy(size, round_=False)
        p1 = folder / "ic_launcher.png"
        square.save(p1)
        circle = make_legacy(size, round_=True)
        p2 = folder / "ic_launcher_round.png"
        circle.save(p2)
        print("wrote", p1, p2)


def write_adaptive_declarations() -> None:
    xml_dir = RES / "mipmap-anydpi-v26"
    xml_dir.mkdir(parents=True, exist_ok=True)
    body = """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background" />
    <foreground android:drawable="@mipmap/ic_launcher_foreground" />
</adaptive-icon>
"""
    for name in ("ic_launcher.xml", "ic_launcher_round.xml"):
        (xml_dir / name).write_text(body, encoding="utf-8")
        print("wrote", xml_dir / name)

    values = RES / "values" / "ic_launcher_background.xml"
    values.parent.mkdir(parents=True, exist_ok=True)
    values.write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<resources>\n'
        '    <color name="ic_launcher_background">#0E7C7B</color>\n'
        '</resources>\n',
        encoding="utf-8",
    )
    print("wrote", values)


if __name__ == "__main__":
    make_adaptive_foreground()
    make_legacy_icons()
    write_adaptive_declarations()
    print("done")
