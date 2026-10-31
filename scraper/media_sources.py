"""Public media sources for enriching MIIT passenger-car records.

No login, CAPTCHA solving, or challenge-token fabrication is performed here.
"""
import datetime
import html
import json
import logging
import os
import re
import urllib.parse
import base64

from normalize import car_id

log = logging.getLogger("media_sources")
SOURCE = "media_sources"
XCHUXING = "https://www.xchuxing.com"
QQ_BATCH_412 = "https://news.qq.com/rain/a/20261017A0DM1Y00"
YICHE_BATCH = "https://www.bitauto.com/article/1003113992888/"
XCHUXING_412_SEEDS = [
    ("https://www.xchuxing.com/article/178530", "奕境", "X9"),
    ("https://www.xchuxing.com/article/178532", "赛豆", "AIVA ME7"),
    ("https://www.xchuxing.com/article/178533", "领克", "900L"),
    ("https://www.xchuxing.com/article/178535", "尚界", "Z9"),
    ("https://www.xchuxing.com/article/178537", "问界", "M7"),
    ("https://www.xchuxing.com/article/178539", "比亚迪", "汉"),
    ("https://www.xchuxing.com/article/178540", "比亚迪", "秦 PLUS EV"),
]
SEARCH = "https://www.bing.com/search?q="
ALLOW_WATERMARK_IMAGES = False
PASSENGER = re.compile(r"轿车|多用途乘用车|运动型乘用车|越野乘用车")
DIM_RE = re.compile(r"(?:长宽高(?:分别)?(?:为)?|车身尺寸[^，。；]{0,12}?长宽高(?:分别)?(?:为)?)\s*[：:]?\s*(\d{4,5})\s*[/／×x*]\s*(\d{4})\s*[/／×x*]\s*(\d{4})", re.I)
WB_RE = re.compile(r"(?:轴距|wheelbase)\s*(?:[：:]|为)?\s*(\d{4})", re.I)
MOTOR_RE = re.compile(r"(?:电机|电动机)[^，。；]{0,12}?(?:峰值)?功率\s*[：:]?\s*(\d{2,4}(?:\.\d+)?)\s*(?:kW|千瓦)", re.I)


def _stamp():
    return datetime.datetime.now().astimezone().isoformat(timespec="seconds")


def _text(markup):
    markup = re.sub(r"(?is)<(script|style)[^>]*>.*?</\1>", " ", markup or "")
    return re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]+>", " ", markup))).strip()


def parse_specs(markup, identities):
    """Extract dimensions only when a known product code or model name occurs."""
    text = _text(markup)
    if not any(identity and identity in text for identity in identities):
        return {}
    result = {}
    dm = DIM_RE.search(text)
    if dm:
        result.update(length_mm=int(dm.group(1)), width_mm=int(dm.group(2)), height_mm=int(dm.group(3)))
    for key, pattern in (("wheelbase_mm", WB_RE), ("motor_kw", MOTOR_RE)):
        match = pattern.search(text)
        if match:
            value = float(match.group(1))
            result[key] = int(value) if value.is_integer() else value
    return result


def parse_image_urls(markup, article_url):
    """Return article image URLs, excluding icons and tiny tracking assets."""
    found = []
    for src in re.findall(r"(?is)<img\b[^>]*(?:src|data-src|data-original)=[\"']([^\"']+)", markup or ""):
        url = urllib.parse.urljoin(article_url, html.unescape(src))
        if url.startswith(("http://", "https://")) and url not in found and not re.search(r"logo|avatar|icon|qrcode", url, re.I):
            found.append(url)
    og = re.search(r"(?is)<meta[^>]+(?:property|name)=[\"']og:image[\"'][^>]+content=[\"']([^\"']+)", markup or "")
    if og:
        url = urllib.parse.urljoin(article_url, html.unescape(og.group(1)))
        if url not in found:
            found.insert(0, url)
    # Xchuxing embeds article-body images in serialized page data rather than <img> tags.
    for raw in re.findall(r"https?:\\?/\\?/s3\.xchuxing\.com[^\"'<>\\ ]+", markup or "", re.I):
        url = html.unescape(raw.replace(r"\/", "/")).rstrip(",}")
        url = urllib.parse.urljoin(article_url, url)
        path = urllib.parse.urlparse(url).path.lower()
        if "/article/" in path and path.endswith((".jpg", ".jpeg", ".png", ".webp")) and url not in found:
            found.append(url)
    article_images = [u for u in found if "s3.xchuxing.com/xchuxing/article/" in u]
    return article_images + [u for u in found if u not in article_images]


def _search(session, query):
    resp = session.get(SEARCH + urllib.parse.quote(query))
    if not resp:
        return []
    links = re.findall(r'<a\b[^>]*href=["\'](https?://[^"\']+)["\']', resp.text, re.I)
    out = []
    for link in links:
        link = html.unescape(link)
        parsed = urllib.parse.urlparse(link)
        if parsed.netloc.lower().endswith("bing.com") and "/ck/a" in parsed.path:
            encoded = urllib.parse.parse_qs(parsed.query).get("u", [""])[0]
            if encoded.startswith("a1"):
                try:
                    link = base64.urlsafe_b64decode(encoded[2:] + "==").decode("utf-8")
                except (ValueError, UnicodeDecodeError):
                    continue
        host = urllib.parse.urlparse(link).netloc.lower()
        if any(domain in host for domain in ("xchuxing.com", "news.qq.com", "bitauto.com", "autohome.com.cn", "dongchedi.com", "cnmo.com", "jielanlu.com")) and link not in out:
            out.append(link)
    return out


def _get_article(session, url):
    # Dongchedi is deliberately never requested: it is known to challenge/login gate.
    resp = session.get(url, headers={"Referer": "https://www.xchuxing.com/"})
    return resp.text if resp else None


def _candidate_articles(session, batch):
    candidates = []
    # Explicitly documented public batch pages, plus recent xchuxing discovery.
    if batch == 412:
        candidates.extend([(QQ_BATCH_412, "tencent", False), (YICHE_BATCH, "yiche", False)])
        candidates.extend((u, "xchuxing", False) for u, _, _ in XCHUXING_412_SEEDS)
    candidates.extend((u, "xchuxing", False) for u in _search(session, "site:xchuxing.com 申报 第%s批" % batch))
    for u in _search(session, "第%s批 申报新车 参数" % batch):
        host = urllib.parse.urlparse(u).netloc.lower()
        source = ("tencent" if "qq.com" in host else "yiche" if "bitauto.com" in host
                  else "autohome" if "autohome.com.cn" in host
                  else "dongchedi" if "dongchedi.com" in host else None)
        if source:
            candidates.append((u, source, False))
    if ALLOW_WATERMARK_IMAGES:
        candidates.extend((u, "watermarked", True) for u in _search(session, "杰兰路 OR CNMO 申报图 第%s批" % batch))
    result, seen = [], set()
    for row in candidates:
        if row[0] not in seen:
            seen.add(row[0]); result.append(row)
    return result


def _valid_passenger(car):
    miit = car.get("miit") or {}
    return bool(car.get("miit") and PASSENGER.search(miit.get("product_name") or ""))


def batch_412_media_records(session, data_dir, fetched_at=None):
    """Build explicitly media-sourced 412 batch supplements while official codes are unavailable."""
    fetched_at = fetched_at or _stamp()
    output = []
    image_dir = os.path.join(data_dir, "images", "miit")
    os.makedirs(image_dir, exist_ok=True)
    for url, brand, model in XCHUXING_412_SEEDS:
        page = _get_article(session, url)
        if not page:
            continue
        text = _text(page)
        if "第 412 批" not in text and "第412批" not in text:
            continue
        dims = parse_specs(page, [brand + model, model])
        if not dims:
            continue
        product_type = ("纯电动轿车" if "轿车" in text and "SUV" not in text
                        else "多用途乘用车")
        cid = car_id(brand, model)
        params = {k: {"value": v, "source": SOURCE, "fetched_at": fetched_at,
                      "source_url": url} for k, v in dims.items()}
        miit = {"batch": 412, "model_code": None, "product_name": product_type,
                "brand": brand, "company": None, "common_name": model,
                "source_type": "media_report", "photo_url": None}
        image_url = next(iter(parse_image_urls(page, url)), None)
        if image_url:
            response = session.get(image_url, headers={"Referer": url})
            if response and response.headers.get("Content-Type", "").lower().startswith("image/") and len(response.content) > 5000:
                suffix = os.path.splitext(urllib.parse.urlparse(image_url).path)[1].lower()
                if suffix not in (".jpg", ".jpeg", ".png", ".webp"):
                    suffix = ".jpg"
                path = os.path.join(image_dir, cid + suffix)
                with open(path, "wb") as fp:
                    fp.write(response.content)
                miit.update(photo_url=os.path.relpath(path, data_dir),
                            photo_label="媒体申报报道配图",
                            image_source={"source": SOURCE, "kind": "xchuxing",
                                          "url": url, "image_url": image_url,
                                          "fetched_at": fetched_at, "watermark": False})
        output.append({"id": cid, "brand": brand, "model": model,
                       "name": "%s %s" % (brand, model), "image_url": miit.get("photo_url"),
                       "images": [miit["photo_url"]] if miit.get("photo_url") else [],
                       "stage": "miit", "highlights": [], "miit": miit,
                       "params": params, "field_sources": {"media_specs": {
                           "source": SOURCE, "fetched_at": fetched_at, "source_url": url}},
                       "timeline": [{"type": "miit", "date": None,
                                     "date_text": "媒体报道指向工信部第412批申报目录；公告型号尚未取得",
                                     "confirmed": False, "source": SOURCE,
                                     "source_url": url, "fetched_at": fetched_at,
                                     "note": "媒体补充记录，非工信部附件准入行；model_code 留空"}]})
    # Batch pages can carry structured rows for several models. Use them as
    # same-level parameter fallbacks only when the Xchuxing article lacks a field.
    for url in (QQ_BATCH_412, YICHE_BATCH):
        page = _get_article(session, url)
        if not page:
            continue
        text = _text(page)
        for car in output:
            identities = [car.get("name", ""), car.get("model", "")]
            if not any(identity and identity in text for identity in identities):
                continue
            values = parse_specs(page, identities)
            for field, value in values.items():
                if field not in car.get("params", {}):
                    car.setdefault("params", {})[field] = {
                        "value": value, "source": SOURCE, "fetched_at": fetched_at,
                        "source_url": url}
                    car.setdefault("field_sources", {})["media_specs"] = {
                        "source": SOURCE, "fetched_at": fetched_at, "source_url": url}
    return output


def enrich(session, cars, data_dir, fetched_at=None):
    """Enrich MIIT cars from public article pages, respecting source/photo order."""
    fetched_at = fetched_at or _stamp()
    counts = {"articles": 0, "fields": 0, "photos": 0, "watermarked": 0, "skipped": 0}
    groups = {}
    for car in cars:
        if _valid_passenger(car):
            groups.setdefault((car.get("miit") or {}).get("batch"), []).append(car)
    image_dir = os.path.join(data_dir, "images", "miit")
    os.makedirs(image_dir, exist_ok=True)
    recent_batches = sorted((b for b in groups if b), reverse=True)[:3]
    for batch in recent_batches:
        group = groups[batch]
        articles = _candidate_articles(session, batch)
        parsed = []
        for url, source, watermark in articles:
            page = _get_article(session, url)
            if not page:
                continue
            counts["articles"] += 1
            parsed.append((url, source, watermark, page, _text(page)))
        # Source ordering: Xchuxing, Autohome/Dongchedi/Yiche peers, then watermarked web images.
        parsed.sort(key=lambda x: (0 if x[1] == "xchuxing" else 1, x[2]))
        for car in group:
            miit = car["miit"]
            codes = [x.strip() for x in re.split(r"[、，,]", miit.get("model_code") or "") if x.strip()]
            car_articles = list(parsed)
            chosen_image = None
            for url, source, watermark, page, txt in car_articles:
                if not any(code in txt for code in codes):
                    continue
                identities = codes + [((miit.get("common_name") or "")),
                                      (car.get("model") or ""), (car.get("name") or "")]
                values = parse_specs(page, identities)
                params = car.setdefault("params", {})
                for key, value in values.items():
                    if key not in params:
                        params[key] = {"value": value, "source": SOURCE, "fetched_at": fetched_at, "source_url": url}
                        counts["fields"] += 1
                car.setdefault("field_sources", {})["media_specs"] = {"source": SOURCE, "fetched_at": fetched_at, "source_url": url}
                if not chosen_image:
                    for image_url in parse_image_urls(page, url):
                        image_resp = session.get(image_url, headers={"Referer": url})
                        if not image_resp or not image_resp.headers.get("Content-Type", "").lower().startswith("image/"):
                            continue
                        if len(image_resp.content) < 5000:
                            continue
                        chosen_image = (image_url, image_resp, source, watermark, url)
                        break
                if chosen_image:
                    break
            if chosen_image and not miit.get("photo_url"):
                image_url, response, source, watermark, article_url = chosen_image
                suffix = os.path.splitext(urllib.parse.urlparse(image_url).path)[1].lower()
                if suffix not in (".jpg", ".jpeg", ".png", ".webp"):
                    suffix = ".jpg"
                path = os.path.join(image_dir, "%s%s" % (car.get("id", "car"), suffix))
                with open(path, "wb") as fp:
                    fp.write(response.content)
                relative = os.path.relpath(path, data_dir)
                miit.update(photo_url=relative, photo_label="申报图（媒体转载）",
                            image_source={"source": SOURCE, "kind": source, "url": article_url,
                                          "image_url": image_url, "fetched_at": fetched_at,
                                          "watermark": bool(watermark)})
                car["image_source"] = {"kind": "miit_media_article", "url": article_url,
                                       "fetched_at": fetched_at, "watermark": bool(watermark)}
                counts["photos"] += 1
                counts["watermarked"] += int(bool(watermark))
    counts["skipped"] = len([c for c in cars if c.get("miit")]) - sum(len(v) for v in groups.values())
    return counts
