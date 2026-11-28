"""本地预览 Flutter Web 构建产物，支持 go_router 深层路由刷新。

用法：
    python tools/serve_web.py            # 默认服务 build/web，端口 8765
    python tools/serve_web.py 8080       # 指定端口
"""

from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1] / "build" / "web"
PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8765


class SpaHandler(SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=str(ROOT), **kwargs)

    def do_GET(self):
        # 无扩展名的路径交给 index.html，让 go_router 接管（刷新 /garage 不 404）。
        requested = Path(self.path.split("?", 1)[0])
        if requested.suffix == "":
            target = ROOT / requested.relative_to("/") if requested != Path("/") else ROOT
            if not target.exists():
                self.path = "/index.html"
        return super().do_GET()


if __name__ == "__main__":
    if not ROOT.exists():
        raise SystemExit(f"找不到 {ROOT}，请先运行 flutter build web --release")
    print(f"Serving {ROOT} at http://127.0.0.1:{PORT}/")
    ThreadingHTTPServer(("127.0.0.1", PORT), SpaHandler).serve_forever()
