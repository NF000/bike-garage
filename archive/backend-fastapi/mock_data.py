"""自行车模拟数据 + 检索逻辑。

真实接入时，把 lookup() 内部的匹配改为调用图片搜索引擎 /
图库 API 即可，对外返回结构保持不变。
"""
import re

BIKES = [
    {
        "id": "trek_emonda_sl6",
        "brand": "Trek",
        "model": "Emonda SL 6",
        "category": "公路车",
        "year": 2024,
        "price": 32800,
        "color": "#0a3d62",
        "image_count": 3,
        "description": "超轻碳纤维公路车架，适合爬坡与长距离骑行，综合刚性与舒适。",
        "specs": {
            "车架": "500 Series OCLV Carbon",
            "整车重量": "7.9 kg",
            "变速系统": "Shimano Ultegra 2x11",
            "轮组": "700c 碳纤维开口胎",
        },
    },
    {
        "id": "specialized_tarmac_sl7",
        "brand": "Specialized",
        "model": "Tarmac SL7",
        "category": "公路车",
        "year": 2023,
        "price": 45800,
        "color": "#b71540",
        "image_count": 3,
        "description": "气动与轻量兼顾的竞赛级公路车，世巡赛常胜战车。",
        "specs": {
            "车架": "FACT 12r Carbon",
            "整车重量": "7.2 kg",
            "变速系统": "Shimano Dura-Ace 2x12",
            "轮组": "Roval Rapide CLX",
        },
    },
    {
        "id": "giant_talon_1",
        "brand": "Giant",
        "model": "Talon 1",
        "category": "山地车",
        "year": 2024,
        "price": 6998,
        "color": "#079992",
        "image_count": 3,
        "description": "入门到进阶的山地硬尾车，27.5 轮径操控灵活，适合林道越野。",
        "specs": {
            "车架": "ALUXX 铝合金",
            "整车重量": "13.5 kg",
            "变速系统": "Shimano Deore 1x12",
            "轮组": "27.5 线碟",
        },
    },
    {
        "id": "ninebot_c80",
        "brand": "Ninebot 九号",
        "model": "C80 电动车",
        "category": "电动助力",
        "year": 2025,
        "price": 5999,
        "color": "#3867d6",
        "image_count": 4,
        "description": "智能锂电电动车，App 互联、定速巡航、长续航通勤利器。",
        "specs": {
            "电池": "48V 24Ah 锂电池",
            "续航": "约 70-90 km",
            "最高时速": "25 km/h",
            "智能": "App 定位 / 防盗 / OTA",
        },
    },
    {
        "id": "xiaomi_qicycle",
        "brand": "Xiaomi 小米",
        "model": "QiCycle 骑行台",
        "category": "智能骑行",
        "year": 2024,
        "price": 2999,
        "color": "#f7b731",
        "image_count": 3,
        "description": "折叠智能助力自行车，城市通勤与健身兼顾，支持数据同步。",
        "specs": {
            "车架": "铝合金折叠",
            "助力": "后轮毂电机",
            "续航": "约 45 km",
            "智能": "App 骑行数据",
        },
    },
    {
        "id": "cannondale_topstone",
        "brand": "Cannondale",
        "model": "Topstone 2",
        "category": "gravel 碎石车",
        "year": 2024,
        "price": 15800,
        "color": "#e15f41",
        "image_count": 3,
        "description": "全地形 gravel 车，长途旅行与越野铺装路面皆宜。",
        "specs": {
            "车架": "SmartForm C2 Alloy",
            "整车重量": "10.4 kg",
            "变速系统": "Shimano GRX 2x11",
            "轮组": "700c 齿胎",
        },
    },
    {
        "id": "merida_scultura",
        "brand": "Merida 美利达",
        "model": "Scultura 400",
        "category": "公路车",
        "year": 2023,
        "price": 11980,
        "color": "#0fb9b1",
        "image_count": 3,
        "description": "高性价比铝合金公路车，轻快好上手，适合新手进阶。",
        "specs": {
            "车架": "Scultura Lite 铝合金",
            "整车重量": "9.1 kg",
            "变速系统": "Shimano 105 2x11",
            "轮组": "700c 铝合金",
        },
    },
    {
        "id": "boss_trek_kids",
        "brand": "Boss",
        "model": "儿童自行车 16寸",
        "category": "童车",
        "year": 2025,
        "price": 599,
        "color": "#fa8231",
        "image_count": 2,
        "description": "轻便童车，辅助轮可拆，适合 4-6 岁小朋友入门骑行。",
        "specs": {
            "轮径": "16 寸",
            "车架": "高碳钢",
            "重量": "8.2 kg",
            "配置": "辅助轮 / 全包链罩",
        },
    },
]


def _tokenize(s: str):
    return [t.lower() for t in re.split(r"\s+", s.strip()) if t]


def lookup(query: str, limit: int = 6):
    """按车型/品牌做模糊匹配，返回命中车辆列表。"""
    q = (query or "").strip()
    if not q:
        return BIKES[:limit]

    tokens = _tokenize(q)
    scored = []
    for b in BIKES:
        hay = f"{b['brand']} {b['model']} {b['category']}".lower()
        score = 0.0
        for t in tokens:
            if t in hay:
                score += 1.0
            elif any(t in word for word in hay.split()):
                score += 0.4
        scored.append((score, b))

    scored.sort(key=lambda x: x[0], reverse=True)
    results = [b for s, b in scored if s > 0]
    if not results:
        # 无命中时返回全部，方便演示
        results = BIKES
    return results[:limit]
