"""车型审核、事件时效和汽车之家车系图片校验。可离线重跑 data/cars.json。"""
import argparse
import datetime
import html
import json
import logging
import os
import re
from urllib.parse import urlparse

from http_util import PoliteSession

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DATA_DIR = os.path.join(ROOT, "data")
SERIES_RE = re.compile(r"/series/(\d+)")
TITLE_WORDS = re.compile(r"完成|交付|第\d+台|将于|推出|正式|电池|月初|月底|季度|曝光|发布|等近\d+款|盘点|汇总|抢先看|实车|车展|代言|就位|\d{1,2}月\d{1,2}日|之路")
# 一条里写了两个车型（"A/B"、"A和B"）不是单一明确车型。
MULTI_MODEL = re.compile(r"[^/]+/[^/]+|[A-Za-z0-9\u4e00-\u9fff]+和[A-Za-z0-9\u4e00-\u9fff]+")


def parse_next_data(page):
    """解析车系页 __NEXT_DATA__ 的 seriesBaseInfo。"""
    m = re.search(r'<script[^>]+id=["\']__NEXT_DATA__["\'][^>]*>(.*?)</script>', page, re.S)
    if not m:
        return None
    try:
        data = json.loads(html.unescape(m.group(1)))
    except (ValueError, TypeError):
        return None
    return (((data.get("props") or {}).get("pageProps") or {})
            .get("seriesBaseInfo"))


def _event_date(event):
    raw = event.get("date")
    if not raw:
        return None
    try:
        return datetime.date.fromisoformat(str(raw)[:10])
    except ValueError:
        return None


def _is_explicit(event):
    return bool(event.get("date")) and (event.get("confirmed") is not False or
                                        bool(re.search(r"\d{1,2}日", event.get("date_text") or "")))


def _name_rejected(car):
    """车型名是不是新闻标题碎片/合集。工信部条目是官方型号（可能一条多个型号），不查。

    版本名（"PHEV""激光雷达版""限量版"等）是合法车型写法，不因长度或空格误杀。
    """
    if car.get("miit"):
        return False
    model = (car.get("model") or "").strip()
    if not model or len(model) > 24:
        return True
    if TITLE_WORDS.search(model):
        return True
    return bool(MULTI_MODEL.fullmatch(model))


# 汽车之家车系 state：20=在售，30=停产在售；10=即将销售/未上市，40=停售。
_ON_SALE_STATES = ("20", "30")


def _library_confirmed_listed(car):
    state = car.get("series_state")
    if state is not None and str(state).isdigit():
        return str(state) in _ON_SALE_STATES
    params = car.get("params") or {}
    if any((params.get(k) or {}).get("source") != "xchuxing" and (params.get(k) or {}).get("value") for k in ("price_text", "price")):
        return True
    return str(car.get("series_state") or "").lower() in ("在售", "上市", "on_sale", "listed")


def _source_tier(car):
    timeline = car.get("timeline") or []
    reported = {entry.get("source") for event in timeline
                for entry in [event, *event.get("also_reported", [])]}
    if "autohome_upcoming" in reported:
        return "autohome_calendar"
    if "xchuxing" in reported:
        return "xchuxing_calendar"
    if car.get("series_url"):
        return "autohome_library"
    sources = set()
    for e in timeline:
        s = e.get("source") or ""
        if s.startswith("autohome"):
            sources.add("autohome")
        elif s:
            sources.add(s)
    if sources == {"autohome"}:
        return "news"
    return "news" if sources else "news"


def _image_for_car(car, session, data_dir, no_net, reasons):
    old = car.get("image_source") or {}
    miit_photo = ((car.get("miit") or {}).get("photo_url"))
    if miit_photo:
        car["image_url"] = miit_photo
        car["images"] = [miit_photo]
        source = (car.get("miit") or {}).get("image_source") or {}
        if source.get("source") == "media_sources":
            return {"kind": "miit_media_article", "url": source.get("url"),
                    "fetched_at": source.get("fetched_at") or _now_iso(),
                    "watermark": bool(source.get("watermark"))}
        return {"kind": "miit_eidc", "url": miit_photo,
                "fetched_at": old.get("fetched_at") or _now_iso()}
    cal_image = car.get("image_url")
    if cal_image and "cardfs/series/" in cal_image and cal_image.lower().endswith(".png"):
        return {"kind": "autohome_calendar", "url": "https://www.autohome.com.cn/newbrand/",
                "fetched_at": old.get("fetched_at") or _now_iso()}
    series_url = car.get("series_url") or ""
    sid_match = SERIES_RE.search(series_url)
    if not sid_match and cal_image and old.get("kind") == "xchuxing_article":
        return old
    if not sid_match:
        car["image_url"] = None
        car["images"] = []
        return {"kind": "none", "url": None, "fetched_at": _now_iso()}
    sid = sid_match.group(1)
    cache_path = os.path.join(data_dir, "cache", "autohome_series_%s.json" % sid)
    cached = None
    try:
        with open(cache_path, encoding="utf-8") as f:
            cached = json.load(f)
        fetched = datetime.datetime.fromisoformat(cached.get("fetched_at", ""))
        if datetime.datetime.now(datetime.timezone.utc) - fetched.astimezone(datetime.timezone.utc) > datetime.timedelta(days=7):
            cached = None
    except (OSError, ValueError, TypeError):
        cached = None
    if cached is None and not no_net:
        url = "https://www.autohome.com.cn/%s/" % sid
        page = session.get_text(url) if session else None
        info = parse_next_data(page or "") if page else None
        if info and str(info.get("id")) == sid:
            cached = {"fetched_at": _now_iso(), "id": sid,
                      "pngLogo": info.get("pngLogo"), "logo": info.get("logo"),
                      "state": info.get("state")}
            os.makedirs(os.path.dirname(cache_path), exist_ok=True)
            with open(cache_path, "w", encoding="utf-8") as f:
                json.dump(cached, f, ensure_ascii=False, indent=2)
        else:
            reasons.append("汽车之家车系图片获取失败或车系编号不匹配")
    if cached and str(cached.get("id")) == sid:
        if cached.get("state") is not None:
            car["series_state"] = cached.get("state")
        image = cached.get("pngLogo") or cached.get("logo")
        if image:
            if image.startswith("//"):
                image = "https:" + image
            car["image_url"] = image
            car["images"] = [image]
            return {"kind": "autohome_series_png" if cached.get("pngLogo") else "autohome_pic_library",
                    "url": "https://www.autohome.com.cn/%s/" % sid,
                    "fetched_at": cached.get("fetched_at") or _now_iso()}
    car["image_url"] = None
    car["images"] = []
    return {"kind": "none", "url": None, "fetched_at": _now_iso()}


def _now_iso():
    return datetime.datetime.now().astimezone().isoformat(timespec="seconds")


def verify_all(cars, today=None, session=None, data_dir=None, no_net=False):
    today = today or datetime.date.today()
    data_dir = data_dir or DATA_DIR
    for car in cars:
        reasons = []
        tier = _source_tier(car)
        if _name_rejected(car):
            reasons.append("车型名像新闻标题或合集文案")
        valid_events = []
        for event in car.get("timeline") or []:
            d = _event_date(event)
            if d and (d.year < 2020 or d > today + datetime.timedelta(days=400)):
                reasons.append("事件日期超出有效范围，已丢弃：%s" % (event.get("title") or event.get("type") or "事件"))
                continue
            valid_events.append(event)
        car["timeline"] = valid_events
        future = [e for e in valid_events if _event_date(e) and _event_date(e) > today]
        future.sort(key=lambda e: _event_date(e))
        pending_events = [e for e in future if e.get("type") in
                          ("official_images", "teaser", "launch_event", "presale", "listed") and _is_explicit(e)]
        car["pending"] = bool(pending_events)
        car["pending_date"] = _event_date(pending_events[0]).isoformat() if pending_events else None
        car["next_event"] = ({"type": future[0].get("type"), "date": future[0].get("date"),
                              "confirmed": future[0].get("confirmed", True)} if future else None)
        rejected = _name_rejected(car)
        # 先取车系库信息（图片 + 在售状态），过期条目的"是否已上市"要用到。
        image_source = _image_for_car(car, session, data_dir, no_net, reasons)
        car["image_source"] = image_source
        stage = car.get("stage")
        if stage in ("listed", "on_sale") and tier:
            pass
        elif stage in ("presale", "teaser", "official_images", "launch_event") and not pending_events:
            if _library_confirmed_listed(car):
                car["stage"] = "listed"
            else:
                rejected = True
                reasons.append("发布日期已过且无法确认已上市")
        if car.get("miit"):
            miit_record = car.get("miit") or {}
            if miit_record.get("source_type") == "media_report":
                # Media-reported batch supplements are not official attachment rows.
                tier = "news"
            else:
                tier = "official"
                if not car.get("brand") or not (miit_record.get("model_code") or car.get("model")):
                    rejected = True
                    reasons.append("工信部条目缺少品牌或型号")
        else:
            has_calendar = tier == "autohome_calendar"
            has_library = tier == "autohome_library"
            has_independent = any(e.get("source") not in (None, "autohome") for e in valid_events)
            if tier == "news" and not (has_calendar or has_library or has_independent):
                reasons.append("只有汽车之家新闻来源，缺少第二独立来源佐证")
        unverified = tier == "news" and not car.get("miit") and not any(
            e.get("source") not in (None, "autohome") for e in valid_events)
        status = "rejected" if rejected else ("unverified" if unverified else "verified")
        car["verification"] = {"status": status, "tier": tier,
                                "reasons": reasons, "checked_at": _now_iso()}
    return cars


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--no-net", action="store_true", help="跳过车系图片网络请求")
    args = parser.parse_args()
    path = os.path.join(DATA_DIR, "cars.json")
    with open(path, encoding="utf-8") as f:
        data = json.load(f)
    import autohome_params  # 离线重跑时也统一能源分类（HEV/轻混 → hybrid）
    for car in data.get("cars") or []:
        if car.get("params"):
            car["params"] = autohome_params.normalize_energy_v3(car["params"])
    data["schema_version"] = max(5, data.get("schema_version") or 0)
    verify_all(data.get("cars") or [], session=None if args.no_net else PoliteSession(),
               no_net=args.no_net)
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=2)


if __name__ == "__main__":
    main()
