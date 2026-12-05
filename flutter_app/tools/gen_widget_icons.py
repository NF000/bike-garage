"""生成桌面组件用的 PNG 图标。

背景：AppWidget 的 RemoteViews 由桌面（launcher）进程 inflate，用 PNG 比
vector drawable 在各 ROM 上更稳。图标颜色取 App 亮蓝 token #4DA3FF。

运行：python tools/gen_widget_icons.py（需 Pillow）
输出：android/app/src/main/res/drawable/widget_ic_*_png.png
"""

from pathlib import Path

from PIL import Image, ImageDraw

OUT_DIR = Path(__file__).resolve().parents[1] / "android/app/src/main/res/drawable"
SCALE = 4  # 4 倍超采样后缩小，边缘平滑
BASE = 96
SIZE = BASE * SCALE
COLOR = (77, 163, 255, 255)  # #4DA3FF，App 亮蓝强调色


def _xy(p):
    return int(p[0] * SIZE), int(p[1] * SIZE)


def draw_ride(d, w):
    """记骑行：加号"""
    d.line([_xy((0.5, 0.2)), _xy((0.5, 0.8))], fill=COLOR, width=w)
    d.line([_xy((0.2, 0.5)), _xy((0.8, 0.5))], fill=COLOR, width=w)


def draw_service(d, w):
    """保养：开口扳手"""
    d.arc([_xy((0.16, 0.16)), _xy((0.62, 0.62))], start=45, end=315, fill=COLOR, width=w)
    d.line([_xy((0.44, 0.44)), _xy((0.84, 0.84))], fill=COLOR, width=w)


def draw_detail(d, w):
    """详情：右箭头"""
    d.line(
        [_xy((0.32, 0.2)), _xy((0.62, 0.5)), _xy((0.32, 0.8))],
        fill=COLOR,
        width=w,
        joint="curve",
    )


def make(name, painter):
    img = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    painter(ImageDraw.Draw(img), 8 * SCALE)
    img = img.resize((BASE, BASE), Image.LANCZOS)
    target = OUT_DIR / f"widget_ic_{name}_png.png"
    img.save(target)
    print(f"wrote {target.name} ({target.stat().st_size} bytes)")


if __name__ == "__main__":
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    make("ride", draw_ride)
    make("service", draw_service)
    make("detail", draw_detail)
