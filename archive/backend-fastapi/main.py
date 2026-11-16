"""BikeShowcase 后端（Demo）。

- 提供车型检索接口，返回车辆信息与图片 URL（当前为模拟数据）。
- 静态目录 /static/bikes 提供占位图。
- 后续接入真实图片源时，只需替换 mock_data.lookup 的数据来源。

运行：
    python main.py
或
    uvicorn main:app --host 0.0.0.0 --port 8000
"""
import os

from fastapi import FastAPI, HTTPException, Request
from fastapi.staticfiles import StaticFiles
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel

from mock_data import BIKES, lookup
import image_gen

app = FastAPI(title="BikeShowcase API", version="0.1.0")

# 允许前端（含 Flutter/浏览器）跨域访问
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
)

STATIC_DIR = os.path.join(os.path.dirname(__file__), "static")
BIKES_DIR = os.path.join(STATIC_DIR, "bikes")

# 启动时生成占位图（仅模拟数据阶段需要）
image_gen.ensure_images(BIKES)

app.mount("/static", StaticFiles(directory=STATIC_DIR), name="static")


class LookupRequest(BaseModel):
    query: str = ""
    limit: int = 6


def _build_images(req: Request, bike: dict) -> list:
    base = str(req.base_url).rstrip("/")
    count = bike.get("image_count", 1)
    return [f"{base}/static/bikes/{bike['id']}_{n}.png" for n in range(1, count + 1)]


@app.get("/api/health")
def health():
    return {"status": "ok", "bikes": len(BIKES)}


@app.get("/api/models")
def models(req: Request):
    return [
        {
            "id": b["id"],
            "brand": b["brand"],
            "model": b["model"],
            "category": b["category"],
            "cover": _build_images(req, b)[0],
        }
        for b in BIKES
    ]


@app.post("/api/bikes/lookup")
def bike_lookup(body: LookupRequest, req: Request):
    results = lookup(body.query, body.limit)
    return {
        "query": body.query,
        "count": len(results),
        "bikes": [{**b, "images": _build_images(req, b)} for b in results],
    }


@app.get("/api/bikes/{bike_id}")
def bike_detail(bike_id: str, req: Request):
    bike = next((b for b in BIKES if b["id"] == bike_id), None)
    if not bike:
        raise HTTPException(status_code=404, detail="bike not found")
    return {**bike, "images": _build_images(req, bike)}


if __name__ == "__main__":
    import uvicorn

    uvicorn.run(app, host="0.0.0.0", port=8000)
