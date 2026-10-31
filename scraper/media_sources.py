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
DIM_RE = re.compile(r"(?:长宽高(?:分别)?(?:为)?|车身尺寸[^，。；]{0,12}?长宽高(?:分别)?(?:为)?)\s*[：:]?\s*(\d{4,5})\s*[/／×x*·、]\s*(\d{4})\s*[/／×x*·、]\s*(\d{4})", re.I)
DIM_ALT_RE = re.compile(r"长(?:度)?(?:分别)?\s*[：:]?\s*(\d{4,5})\s*mm?\s*[,，、/ ]+宽\s*[：:]?\s*(\d{4})\s*mm?\s*[,，、/ ]+高\s*[：:]?\s*(\d{4})", re.I)
WB_RE = re.compile(r"(?:轴距|wheelbase)\s*(?:[：:]|为)?\s*(\d{4})", re.I)
MOTOR_RE = re.compile(r"(?:电机|电动机)[^，。；]{0,12}?(?:峰值)?功率\s*[：:]?\s*(\d{2,4}(?:\.\d+)?)\s*(?:kW|千瓦)", re.I)
BATTERY_RE = re.compile(r"(?:电池(?:组|包)?容量\s*(?:分别)?\s*(?:为|：|:)?\s*(\d+(?:\.\d+)?)\s*(?:kWh|度)|(?:搭载\s*)?(\d+(?:\.\d+)?)\s*(?:kWh|度)\s*电池(?:组|包)?)", re.I)
XCHUXING_BATCH_SEEDS = {
    403: "https://www.xchuxing.com/article/165110",
    404: "https://www.xchuxing.com/article/166116",
    405: "https://www.xchuxing.com/article/167115",
    408: "https://www.xchuxing.com/article/171736",
    411: "https://www.xchuxing.com/article/176368",
}
# 单车申报稿的公开文章页，作为搜索发现失效时的兜底；文章正文仍须与品牌/车型匹配。
XCHUXING_CAR_SEEDS = {
    406: ["https://www.xchuxing.com/article/168467",
          "https://www.xchuxing.com/article/170274"],
    407: ["https://www.xchuxing.com/article/171987",
          "https://www.xchuxing.com/article/171985",
          "https://www.xchuxing.com/article/170276"],
    410: ["https://www.xchuxing.com/article/174491",
          "https://www.xchuxing.com/article/174488",
          "https://www.xchuxing.com/article/174498",
          "https://www.xchuxing.com/article/174487",
          "https://www.xchuxing.com/article/174505",
          "https://www.xchuxing.com/article/174494",
          "https://www.xchuxing.com/article/174493",
          "https://www.xchuxing.com/article/174490"],
}
XCHUXING_SINGLE_IDENTITIES = {
    "https://www.xchuxing.com/article/168467": ("启境", "GT7"),
}


def _stamp():
    return datetime.datetime.now().astimezone().isoformat(timespec="seconds")


def _text(markup):
    markup = re.sub(r"(?is)<(script|style)[^>]*>.*?</\1>", " ", markup or "")
    return re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]+>", " ", markup))).strip()


def parse_specs(markup, identities):
    """Extract dimensions only when a known product code or model name occurs."""
    text = _text(markup)
    normalize = lambda value: re.sub(r"[\s·_—-]+", "", str(value or "")).lower()
    if not any(identity and normalize(identity) in normalize(text) for identity in identities):
        return {}
    result = {}
    dm = DIM_RE.search(text)
    if not dm:
        dm = DIM_ALT_RE.search(text)
    if dm:
        result.update(length_mm=int(dm.group(1)), width_mm=int(dm.group(2)), height_mm=int(dm.group(3)))
    for key, pattern in (("wheelbase_mm", WB_RE), ("motor_kw", MOTOR_RE)):
        match = pattern.search(text)
        if match:
            value = float(match.group(1))
            result[key] = int(value) if value.is_integer() else value
    battery = BATTERY_RE.search(text)
    if battery:
        value = float(battery.group(1) or battery.group(2))
        result["battery_kwh"] = int(value) if value.is_integer() else value
    return result


def _article_sections(markup):
    """Split an article at model headings, keeping that model's text and photos together."""
    markup = markup or ""
    start = markup.find('<section class="content"')
    if start < 0:
        start = markup.find('<div class="content-main"')
    body = markup[start:] if start >= 0 else markup
    headings = list(re.finditer(r'(?is)<h[23]\b[^>]*>(.*?)</h[23]>', body))
    sections = []
    for index, heading in enumerate(headings):
        title = _text(heading.group(1)).strip(" —-·")
        end = headings[index + 1].start() if index + 1 < len(headings) else len(body)
        part = body[heading.end():end]
        if title:
            sections.append((title, part, _text(part)))
    return sections


def _brand_match(car, title, text):
    miit = car.get("miit") or {}
    haystack = re.sub(r"[\s·_—-]+", "", title + text)
    brand = str(miit.get("brand") or car.get("brand") or "")
    brand = re.sub(r"\([^)]*\)|（[^）]*）", "", brand).replace("汽车", "")
    brand_key = re.sub(r"[\s·_—-]+", "", brand)
    return not brand_key or brand_key in haystack


def _name_match(car, title, text):
    miit = car.get("miit") or {}
    code = re.sub(r"\s+", "", str(miit.get("model_code") or ""))
    haystack = re.sub(r"[\s·_—-]+", "", title + text)
    if not _brand_match(car, title, text):
        return False
    common_names = re.split(r"[,，、]", str(miit.get("common_name") or ""))
    for name in common_names + [car.get("model")]:
        value = re.sub(r"[\s·_—-]+", "", str(name or ""))
        if len(value) >= 2 and value != code and value in haystack:
            return True
    return False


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
    seed = XCHUXING_BATCH_SEEDS.get(batch)
    if seed:
        candidates.append((seed, "xchuxing", False))
    candidates.extend((u, "xchuxing", False) for u in XCHUXING_CAR_SEEDS.get(batch, []))
    candidates.extend((u, "xchuxing", False) for u in _search(
        session, 'site:xchuxing.com/article "申报目录" "第 %s 批"' % batch))
    candidates.extend((u, "xchuxing", False) for u in _search(
        session, 'site:xchuxing.com/article "第%s批" 申报' % batch))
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
    xchuxing = [row for row in result if row[1] == "xchuxing"]
    others = [row for row in result if row[1] != "xchuxing"]
    return xchuxing[:7] + others[:5]


def _valid_passenger(car):
    miit = car.get("miit") or {}
    return bool(car.get("miit") and PASSENGER.search(miit.get("product_name") or ""))


def _split_report_title(title, known_brands):
    clean = re.sub(r"^(?:新一代|新款|改款|全新|换代|—|-|·)+\s*", "", title).strip()
    normalized = re.sub(r"[\s·_—-]+", "", clean)
    matches = []
    for brand in known_brands:
        base = re.sub(r"\([^)]*\)|（[^）]*）", "", brand).strip()
        for alias in {brand, base, base.removesuffix("汽车")}:
            key = re.sub(r"[\s·_—-]+", "", alias)
            if key and normalized.startswith(key):
                matches.append((len(key), brand, clean[len(clean) - len(clean.lstrip()):]))
    if not matches:
        return None
    _, brand, _ = max(matches, key=lambda item: item[0])
    base = re.sub(r"\([^)]*\)|（[^）]*）", "", brand).strip()
    prefix = next((a for a in sorted({brand, base, base.removesuffix("汽车")}, key=len, reverse=True)
                   if normalized.startswith(re.sub(r"[\s·_—-]+", "", a))), None)
    if not prefix:
        return None
    # Remove the brand from the original heading without guessing a model when none remains.
    model = re.sub(r"[\s·_—-]+", "", clean)[len(re.sub(r"[\s·_—-]+", "", prefix)):].strip()
    if re.search(r"[/／、，,]|和|与|及", model):
        return None
    return (brand, model) if len(model) >= 1 else None


def _single_article_identity(title, known_brands):
    """Extract one clearly named model from an xchuxing single-car headline."""
    if re.search(r"汇总|盘点|多款|多车|等近|等车型", title or ""):
        return None
    normalized_title = re.sub(r"[\s·_—-]+", "", title or "")
    for brand in known_brands:
        base = re.sub(r"\([^)]*\)|（[^）]*）", "", brand).replace("汽车", "").strip()
        aliases = sorted({brand, base, base.removesuffix("汽车")}, key=len, reverse=True)
        for alias in aliases:
            key = re.sub(r"[\s·_—-]+", "", alias)
            pos = normalized_title.find(key)
            if not key or pos < 0:
                continue
            model = normalized_title[pos + len(key):]
            model = re.split(r"(?:登陆|登录|申报|亮相|现身|曝光|信息|工信部|续航|_新闻|\|)", model)[0]
            model = model.strip(" ：:｜-·，,。()（）")
            if model and len(model) <= 18 and not re.search(r"[/／、，,]|和|与|及", model):
                return brand, model
    return None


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
    counts = {"articles": 0, "fields": 0, "photos": 0, "watermarked": 0, "skipped": 0, "media_reports": 0}
    groups = {}
    for car in cars:
        if _valid_passenger(car):
            groups.setdefault((car.get("miit") or {}).get("batch"), []).append(car)
    image_dir = os.path.join(data_dir, "images", "miit")
    os.makedirs(image_dir, exist_ok=True)
    known_brands = sorted({str(c.get("brand")) for c in cars if c.get("brand")}, key=len, reverse=True)
    existing_keys = set()
    for car in cars:
        brand = re.sub(r"\s+", "", str(car.get("brand") or "")).lower()
        names = [car.get("model"), (car.get("miit") or {}).get("common_name")]
        existing_keys.update((brand, re.sub(r"\s+", "", str(name or "")).lower())
                             for name in names if name)
    reports = []
    recent_batches = sorted((b for b in groups if b), reverse=True)[:10]
    for batch in recent_batches:
        group = groups[batch]
        articles = _candidate_articles(session, batch)
        parsed = []
        for url, source, watermark in articles:
            page = _get_article(session, url)
            if not page:
                continue
            counts["articles"] += 1
            if source == "dongchedi" and re.search(r"验证码|滑块|安全验证|captcha|访问受限", page, re.I):
                counts["skipped"] += 1
                continue
            parsed.append((url, source, watermark, page, _text(page), _article_sections(page)))
        # Source ordering follows the documented preference, with watermarked assets last.
        priority = {"xchuxing": 0, "autohome": 1, "dongchedi": 2,
                    "yiche": 3, "watermarked": 4}
        parsed.sort(key=lambda x: (priority.get(x[1], 3), x[2]))
        for car in group:
            miit = car["miit"]
            codes = [x.strip() for x in re.split(r"[、，,]", miit.get("model_code") or "") if x.strip()]
            car_articles = list(parsed)
            chosen_image = None
            for url, source, watermark, page, txt, sections in car_articles:
                section_title = ""
                matched_section = next(((title, part, part_text) for title, part, part_text in sections
                                        if _name_match(car, title, part_text)), None)
                if not matched_section:
                    matched_section = next(((title, part, part_text)
                        for title, part, part_text in sections
                        if _brand_match(car, title, part_text)
                        and any(code and code in part_text for code in codes)), None)
                if not matched_section and not sections and _brand_match(car, "", txt) \
                        and any(code and code in txt for code in codes):
                    matched_section = ("", page, txt)
                if not matched_section:
                    continue
                section_title, section_markup, section_text = matched_section
                report_identity = _split_report_title(section_title, known_brands)
                if report_identity:
                    existing_keys.add((re.sub(r"\s+", "", report_identity[0]).lower(),
                                        report_identity[1].lower()))
                identities = codes + [((miit.get("common_name") or "")),
                                      (car.get("model") or ""), (car.get("name") or "")]
                values = parse_specs(section_title + section_markup, identities)
                params = car.setdefault("params", {})
                for key, value in values.items():
                    if key not in params:
                        params[key] = {"value": value, "source": SOURCE, "fetched_at": fetched_at, "source_url": url}
                        counts["fields"] += 1
                car.setdefault("field_sources", {})["media_specs"] = {"source": SOURCE, "fetched_at": fetched_at, "source_url": url}
                if not chosen_image:
                    for image_url in parse_image_urls(section_markup, url):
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
        # Only a clearly identified whole-batch roundup can create media_report rows.
        for url, source, watermark, page, txt, sections in parsed:
            page_title = _text((re.findall(r"(?is)<title[^>]*>(.*?)</title>", page) or [""])[0])
            batch_mentioned = bool(re.search(r"第\s*%s\s*批" % batch, page_title + txt))
            if source != "xchuxing" or not batch_mentioned:
                continue
            if "汇总" in page_title:
                report_sections = sections
            else:
                identity = (_single_article_identity(page_title, known_brands)
                            or XCHUXING_SINGLE_IDENTITIES.get(url))
                report_sections = [(page_title, page, txt)] if identity else []
            for title, section, section_text in report_sections:
                pair = (_single_article_identity(title, known_brands)
                        if title == page_title and "汇总" not in page_title
                        else _split_report_title(title, known_brands))
                if not pair and title == page_title:
                    pair = XCHUXING_SINGLE_IDENTITIES.get(url)
                if not pair:
                    continue
                brand, model = pair
                key = (re.sub(r"\s+", "", brand).lower(), model.lower())
                if key in existing_keys:
                    continue
                specs = parse_specs(title + section, [title, model])
                image_url = next(iter(parse_image_urls(section, url)), None)
                if not specs and not image_url:
                    continue
                image_file = None
                if image_url:
                    image_resp = session.get(image_url, headers={"Referer": url})
                    if image_resp and image_resp.headers.get("Content-Type", "").lower().startswith("image/") and len(image_resp.content) > 5000:
                        suffix = os.path.splitext(urllib.parse.urlparse(image_url).path)[1].lower()
                        if suffix not in (".jpg", ".jpeg", ".png", ".webp"):
                            suffix = ".jpg"
                        image_file = os.path.join(image_dir, car_id(brand, model) + suffix)
                        with open(image_file, "wb") as fp:
                            fp.write(image_resp.content)
                relative = os.path.relpath(image_file, data_dir) if image_file else None
                params = {k: {"value": v, "source": SOURCE, "fetched_at": fetched_at, "source_url": url}
                          for k, v in specs.items()}
                cid = car_id(brand, model)
                reports.append({"id": cid, "brand": brand, "model": model, "name": "%s %s" % (brand, model),
                    "image_url": relative, "images": [relative] if relative else [], "stage": "miit", "highlights": [],
                    "params": params, "field_sources": {"media_specs": {"source": SOURCE, "fetched_at": fetched_at, "source_url": url}},
                    "miit": {"batch": batch, "model_code": None, "product_name": "媒体报道车型", "brand": brand,
                        "company": None, "common_name": model, "source_type": "media_report", "photo_url": relative,
                        "photo_label": "媒体申报报道配图" if relative else None,
                        "image_source": {"source": SOURCE, "kind": "xchuxing", "url": url, "image_url": image_url,
                                         "fetched_at": fetched_at, "watermark": bool(watermark)} if relative else None},
                    "timeline": [{"type": "miit", "date": None,
                        "date_text": "媒体报道提及工信部第%d批申报，官方公告型号未匹配" % batch,
                        "confirmed": False, "source": SOURCE, "source_url": url, "fetched_at": fetched_at,
                        "note": "媒体补充记录，非工信部附件准入行"}]})
                existing_keys.add(key)
                counts["media_reports"] += 1
    cars.extend(reports)
    counts["skipped"] = len([c for c in cars if c.get("miit")]) - sum(len(v) for v in groups.values())
    return counts
