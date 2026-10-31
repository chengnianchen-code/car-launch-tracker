"""Parse public MIIT tax-exemption catalog attachments (attachments 2 and 3)."""
import datetime
import html
import logging
import os
import re
import subprocess
import time
import requests
import urllib.parse

log = logging.getLogger("miit_catalog")
SOURCE = "miit_catalog"
MAX_NEWS_REQUESTS = 60
NEWS_DOMAINS = ("autohome.com.cn", "dongchedi.com", "pcauto.com.cn")


def _number(value):
    """Return numeric value or the conservative min/max range in a cell."""
    if value is None:
        return None
    nums = re.findall(r"\d+(?:\.\d+)?", str(value).replace(",", ""))
    if not nums:
        return None
    values = [float(n) for n in nums]
    low, high = min(values), max(values)
    return int(low) if low == high and low.is_integer() else (low if low == high else [low, high])


def _header_fields(cells, index):
    window = cells[index:index + 16]
    header = " ".join(window)
    if "通用名称" not in header or not ("产品型号" in header or "车辆型号" in header):
        return None
    if "整备质量" not in header:
        return None
    # The first cell often contains section text ending in "序号"; actual
    # columns begin at 企业名称 and the row sequence is a separate cell.
    company_offset = next((n for n, cell in enumerate(window)
                           if cell.strip() in ("企业名称", "汽车生产企业名称", "企业")), None)
    if company_offset is None:
        return None
    fields = {}
    for offset, cell in enumerate(window[company_offset:]):
        key = re.sub(r"\s+", "", cell)
        if key in ("企业名称", "汽车生产企业名称", "企业"):
            fields["company"] = offset
        elif key in ("商标",):
            fields["brand"] = offset
        elif key in ("产品型号", "车辆型号"):
            fields["model"] = offset
        elif key == "通用名称":
            fields["common_name"] = offset
        elif "纯电动续驶里程" in key:
            fields["ev_range_km"] = offset
        elif "发动机排量" in key or (key.startswith("排量") and "发动机" not in header):
            fields["displacement_ml"] = offset
        elif "整车整备质量" in key:
            fields["curb_weight_kg"] = offset
        elif "总能量" in key:
            fields["battery_kwh"] = offset
    required = {"company", "model", "common_name", "curb_weight_kg"}
    return (fields, company_offset) if required.issubset(fields) else None


def parse_catalog_txt(txt):
    """Return passenger-vehicle rows from attachment 2/3 only."""
    cells = [html.unescape(c).strip() for c in (txt or "").split("\x07")]
    rows, i = [], 0
    while i < len(cells):
        header_info = _header_fields(cells, i)
        if not header_info:
            i += 1
            continue
        fields, company_offset = header_info
        column_start = i + company_offset
        blank_after_header = next((n for n in range(column_start, min(len(cells), column_start + 20))
                                   if not cells[n].strip()), None)
        if blank_after_header is None:
            i += 1
            continue
        row_step = blank_after_header - column_start + 2  # sequence + columns + separator
        header_end = blank_after_header + 1
        # Sequence markers are standalone cells; rows may have extra columns
        # (fuel consumption, battery mass, remarks) beyond the mapped fields.
        j = header_end
        previous_company = previous_brand = ""
        while j < len(cells):
            if _header_fields(cells, j):
                break
            if not re.fullmatch(r"\d+", cells[j] or ""):
                j += 1
                continue
            seq = int(cells[j])
            width = max(fields.values()) + 1
            vals = cells[j + 1:j + 1 + width]
            if len(vals) < width:
                break
            row = {}
            for name, offset in fields.items():
                row[name] = vals[offset]
            row["sequence"] = seq
            model = row.get("model", "").strip()
            common = row.get("common_name", "").strip()
            company = row.get("company", "").strip()
            brand = row.get("brand", "").strip()
            # Word tables omit the text of vertically merged cells in later
            # rows. textutil keeps the empty cell, so carry those two values
            # forward without changing the remaining column positions.
            if not company:
                company = previous_company
            if not brand:
                brand = previous_brand
            if company:
                previous_company = company
            if brand:
                previous_brand = brand
            row["company"] = company
            if "brand" in fields:
                row["brand"] = brand
            common = _clean_common_name(common)
            # Exclude commercial entries and malformed/header-like rows.
            if (model and _valid_common_name(common, brand) and company
                    and re.search(r"\d", model)):
                if not re.search(r"客车|货车|专用车|仓栅|厢式|冷藏|牵引", common):
                    row["model"] = model
                    row["common_name"] = common
                    rows.append(row)
            j += row_step
        i = max(j, i + 1)
    # Deduplicate rows repeated in a Word table continuation.
    seen, unique = set(), []
    for row in rows:
        key = (row.get("company"), row.get("model"), row.get("common_name"))
        if key not in seen:
            seen.add(key)
            unique.append(row)
    return unique


def convert_doc(doc_path):
    txt_path = doc_path + ".txt"
    if not os.path.exists(txt_path):
        proc = subprocess.run(["textutil", "-convert", "txt", "-output", txt_path, doc_path],
                              capture_output=True, text=True, timeout=60)
        if proc.returncode:
            raise RuntimeError("textutil: " + proc.stderr.strip()[:200])
        if not os.path.exists(txt_path):
            raise RuntimeError("textutil 未生成文本文件（文档格式不兼容）")
    with open(txt_path, encoding="utf-8", errors="replace") as f:
        return f.read()


def attachment_links(body_html):
    """Identify catalog attachments by their visible official titles."""
    found = {}
    for m in re.finditer(r'<a\b[^>]*href=["\']([^"\']+)["\'][^>]*>(.*?)</a>', body_html or "", re.I | re.S):
        label = re.sub(r"<[^>]+>", "", m.group(2))
        label = re.sub(r"\s+", "", html.unescape(label))
        if not re.search(r"\.doc(?:$|\?)", m.group(1), re.I):
            continue
        if "享受车船税减免优惠" in label:
            found[2] = urllib.parse.urljoin("https://www.miit.gov.cn", html.unescape(m.group(1)))
        elif "减免车辆购置税" in label:
            found[3] = urllib.parse.urljoin("https://www.miit.gov.cn", html.unescape(m.group(1)))
    return found


def download_batch(session, body_html, batch, data_dir, article_url=None):
    """Download/cache and parse attachments for one batch."""
    links = attachment_links(body_html)
    result = []
    folder = os.path.join(data_dir, "downloads", "miit_catalog", str(batch))
    os.makedirs(folder, exist_ok=True)
    for attachment, url in links.items():
        path = os.path.join(folder, "attachment%d.doc" % attachment)
        if not os.path.exists(path):
            content = session.get_bytes(url)
            if not content:
                log.warning("目录附件%d下载失败: %s", attachment, url)
                continue
            with open(path, "wb") as f:
                f.write(content)
        try:
            rows = parse_catalog_txt(convert_doc(path))
            for row in rows:
                row.update(batch=batch, attachment=attachment,
                           source_url=article_url or url, attachment_url=url)
            result.extend(rows)
        except Exception as exc:
            log.warning("目录附件%d解析失败: %s", attachment, exc)
    return result


def _normalized(value):
    return re.sub(r"[^0-9a-z\u4e00-\u9fff]+", "", (value or "").lower())


def _clean_common_name(value):
    """Normalize duplicate aliases in official catalog common-name cells."""
    names = []
    for part in re.split(r"[,，、;；]", (value or "").strip()):
        part = re.sub(r"\s+", " ", part).strip(" \t.,，、;；:：")
        if part and part not in names:
            names.append(part)
    names = [name for name in names if not any(
        name != other and _normalized(name) and _normalized(other).endswith(_normalized(name))
        for other in names)]
    return ",".join(names)


def _valid_common_name(value, brand=""):
    value = _clean_common_name(value)
    norm = _normalized(value)
    brand_norm = _normalized(re.sub(r"牌$", "", brand or ""))
    # 通用名称不会以「牌」结尾；「问界牌」这类是续行错位拿到的商标
    return (len(norm) >= 2 and not re.fullmatch(r"[\W_]+", value or "")
            and not value.endswith("牌")
            and (not brand_norm or norm != brand_norm))


def match_row(car, rows):
    """Match same company, exact trademark when present, and model prefix."""
    miit = car.get("miit") or {}
    company, brand = _normalized(miit.get("company")), _normalized(miit.get("brand") or car.get("brand"))
    codes = [x.strip() for x in re.split(r"[、，,]", miit.get("model_code") or "") if x.strip()]
    matches = []
    for row in rows:
        same_company = company and company == _normalized(row.get("company"))
        if not same_company:
            continue
        if row.get("brand"):
            catalog_brand = _normalized(re.sub(r"牌$", "", row.get("brand", "")))
            if not brand or catalog_brand != brand:
                continue
        catalog_code = _normalized(row.get("model"))
        if any(catalog_code.startswith(_normalized(code))
               and (len(catalog_code) == len(_normalized(code))
                    or not catalog_code[len(_normalized(code))].isdigit())
               for code in codes if code):
            matches.append(row)
    return matches


def _combined_value(rows, field):
    vals = [_number(r.get(field)) for r in rows]
    vals = [v for v in vals if v is not None]
    flat = sorted(set(x for v in vals for x in (v if isinstance(v, list) else [v])))
    if not flat:
        return None
    return flat[0] if len(flat) == 1 else flat


def apply_catalog(cars, rows, fetched_at):
    """Attach provenance-marked parameters and common names to MIIT cars."""
    for car in cars:
        if not car.get("miit"):
            continue
        matches = match_row(car, rows)
        if not matches:
            continue
        car_brand = (car.get("miit") or {}).get("brand") or car.get("brand") or ""
        common_names = sorted(set(_clean_common_name(r.get("common_name"))
                                  for r in matches if _valid_common_name(
                                      r.get("common_name"), r.get("brand", ""))
                                  and _valid_common_name(r.get("common_name"), car_brand)))
        if len(common_names) == 1:
            common = " / ".join(common_names)
            car["miit"]["common_name"] = common
            car.setdefault("field_sources", {})["common_name"] = {
                "source": SOURCE, "fetched_at": fetched_at,
                "source_url": matches[0]["source_url"]}
            brand = car.get("brand") or ""
            # 官方通用名称可能列了别名（「V9X,远山」），车名只用第一个，完整写在 common_name
            display_common = common.split(",")[0].strip()
            if brand and display_common.startswith(brand):
                display_common = display_common[len(brand):].strip() or display_common
            car["name"] = ("%s %s" % (brand, display_common)).strip()
        if len(common_names) != 1:
            continue
        target = car.setdefault("params", {})
        mapping = {"curb_weight_kg": "curb_weight_kg", "battery_kwh": "battery_kwh",
                   "ev_range_km": "ev_range_km", "displacement_l": "displacement_ml"}
        for dest, src in mapping.items():
            value = _combined_value(matches, src)
            if dest == "displacement_l" and value is not None:
                value = [round(x / 1000, 3) for x in value] if isinstance(value, list) else round(value / 1000, 3)
            if value is not None and dest not in target:
                target[dest] = {"value": value, "source": SOURCE,
                                "fetched_at": fetched_at,
                                "source_url": matches[0]["source_url"]}
    return cars


def find_news_photos(session, cars, data_dir, fetched_at, max_requests=MAX_NEWS_REQUESTS):
    """Try ordinary Bing result/article/image requests; never solve challenges.

    A candidate uses at most three calls (search, article, image); the dedicated
    news lookup budget is hard-capped at 60 calls and each call is spaced 1.5s.
    """
    count = {"requests": 0, "articles_checked": 0, "photos": 0, "failed": 0}
    budget = min(max(0, int(max_requests)), MAX_NEWS_REQUESTS)
    candidates = [c for c in cars if c.get("miit") and
                  (c.get("miit") or {}).get("model_code")][:budget // 3]
    image_dir = os.path.join(data_dir, "images", "miit_news")
    os.makedirs(image_dir, exist_ok=True)

    def get(url):
        if count["requests"] >= budget:
            return None
        session._wait()
        try:
            resp = session.session.get(url, timeout=session.timeout)
            session._last_request = time.monotonic()
            count["requests"] += 1
            return resp if resp.status_code == 200 else None
        except requests.RequestException:
            session._last_request = time.monotonic()
            count["requests"] += 1
            return None

    for car in candidates:
        miit = car.get("miit") or {}
        codes = [x.strip() for x in re.split(r"[、，,]", miit.get("model_code") or "") if x.strip()]
        query = '"%s" 申报图' % (codes[0] if codes else "")
        search = get("https://www.bing.com/search?q=" + urllib.parse.quote(query))
        if search is None:
            count["failed"] += 1
            continue
        links = re.findall(r'<a\b[^>]*href="(https?://[^"&]+)"[^>]*>(.*?)</a>',
                           search.text, re.I | re.S)
        article_url = next((html.unescape(href) for href, _ in links
                            if any(domain in urllib.parse.urlparse(href).netloc
                                   for domain in NEWS_DOMAINS)), None)
        if not article_url:
            continue
        article = get(article_url)
        if article is None:
            count["failed"] += 1
            continue
        count["articles_checked"] += 1
        body = article.text
        if not any(code in body for code in codes):
            continue
        image = re.search(r'<meta[^>]+property=["\']og:image["\'][^>]+content=["\']([^"\']+)',
                          body, re.I)
        if not image:
            continue
        image_url = urllib.parse.urljoin(article_url, html.unescape(image.group(1)))
        image_resp = get(image_url)
        if image_resp is None or not image_resp.headers.get("Content-Type", "").lower().startswith("image/"):
            count["failed"] += 1
            continue
        suffix = ".jpg"
        ctype = image_resp.headers.get("Content-Type", "").lower()
        if "png" in ctype: suffix = ".png"
        elif "webp" in ctype: suffix = ".webp"
        filename = "%s%s" % (re.sub(r"[^A-Za-z0-9_-]", "_", car.get("id", "car")), suffix)
        path = os.path.join(image_dir, filename)
        with open(path, "wb") as f:
            f.write(image_resp.content)
        relative = os.path.relpath(path, data_dir)
        miit["photo_url"] = relative
        miit["image_source"] = {"source": "miit_news", "url": article_url,
                                "fetched_at": fetched_at}
        miit["photo_label"] = "申报图（媒体转载）"
        car["image_source"] = {"kind": "miit_news_article", "url": article_url,
                               "fetched_at": fetched_at}
        count["photos"] += 1
    return count


def coverage(cars, batches):
    """Per-batch passenger and field coverage, grouped by provenance."""
    out = []
    for batch in batches:
        group = [c for c in cars if (c.get("miit") or {}).get("batch") == batch.get("batch")]
        counts = {"cars": len(group),
                  "passenger_cars": batch.get("count", len(group)),
                  "records_in_current_output": len(group)}
        for field in ("common_name", "curb_weight_kg", "battery_kwh", "displacement_l", "length_mm", "photo"):
            counts[field] = sum(1 for c in group if (
                ((c.get("miit") or {}).get("common_name") if field == "common_name" else
                 (c.get("miit") or {}).get("photo_url") if field == "photo" else
                 (c.get("params") or {}).get(field))
            ))
        counts["with_photo"] = counts["photo"]
        counts["with_length"] = counts["length_mm"]
        by_source = {}
        for field in ("common_name", "curb_weight_kg", "battery_kwh", "displacement_l", "length_mm", "photo"):
            source_counts = {}
            for c in group:
                if field == "common_name": rec = (c.get("field_sources") or {}).get(field)
                elif field == "photo":
                    rec = ((c.get("miit") or {}).get("image_source") or
                           c.get("image_source") or
                           ({"source": "miit_existing"} if (c.get("miit") or {}).get("photo_url") else None))
                else: rec = (c.get("params") or {}).get(field)
                if rec and (field == "photo" or (c.get("miit") or {}).get("common_name") or (c.get("params") or {}).get(field)):
                    source = rec.get("source", "miit_news")
                    source_counts[source] = source_counts.get(source, 0) + 1
            by_source[field] = source_counts
        out.append({"batch": batch.get("batch"), **counts, "by_source": by_source})
    return out
