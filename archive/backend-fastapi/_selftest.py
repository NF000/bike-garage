"""本地自测：不依赖网络，验证接口与图片生成。"""
from fastapi.testclient import TestClient
import main

c = TestClient(main.app)

h = c.get("/api/health").json()
print("health:", h)

r = c.post("/api/bikes/lookup", json={"query": "trek"}).json()
print("lookup 'trek' count:", r["count"], "->", [b["brand"] + " " + b["model"] for b in r["bikes"]])

r2 = c.post("/api/bikes/lookup", json={"query": "九号"}).json()
print("lookup '九号' count:", r2["count"], "->", [b["brand"] + " " + b["model"] for b in r2["bikes"]])

d = c.get("/api/bikes/ninebot_c80").json()
print("detail images:", d["images"])
assert d["images"][0].endswith(".png")

import os
print("static files exist:", os.path.exists(os.path.join(main.BIKES_DIR, "ninebot_c80_1.png")))
print("ALL OK")
