"""新出行的月度上市规划，只采用命中年月的文章及车型小节。"""
import datetime as dt
import html
import json
import logging
import re
import time
from pathlib import Path

import autohome
import media_sources
import verify
from miit_capture import atomic_write
from normalize import car_id

SOURCE_ID = "xchuxing"
SOURCE_NAME = "新出行新车日历"
URL = "https://www.xchuxing.com/"
ARTICLE = re.compile(r"https://(?:www\.|m\.)?xchuxing\.com/article/(\d+)/?$")
log = logging.getLogger(__name__)


def target_months(today):
    first = today.replace(day=1)
    return [first, (first + dt.timedelta(days=32)).replace(day=1)]


def matches(title, month, published=""):
    title = re.sub(r"\s", "", title)
    match = re.search(r"(?:(20\d\d)年)?(?<!\d)(\d{1,2})月", title)
    return bool(match and int(match[2]) == month.month
                and (match[1] or published[:4]) == str(month.year)
                and "新车" in title and "上市" in title and re.search("规划|汇总", title))


def cached(folder, key, read, hours=8):
    path = folder / ("xchuxing_article_%s.json" % key)
    try:
        if time.time() - path.stat().st_mtime < hours * 3600:
            return json.loads(path.read_text())
    except (OSError, ValueError):
        pass
    value = read()
    if value is not None:
        atomic_write(str(path), json.dumps(value, ensure_ascii=False))
    return value


def sections(page):
    # 部分文章只在脚本的 JSON 字符串中提供 HTML。
    if not re.search(r"<(?:h[234]|p)\b[^>]*>[^<]*(?:已上市|待上市|即将上市)", page, re.I):
        for match in re.finditer(r'"(?:content|html)"\s*:\s*("(?:[^"\\]|\\.)*")', page):
            try:
                body = json.loads(match[1])
            except ValueError:
                continue
            if re.search("<(?:h[234]|p)\\b", body) and "上市" in body:
                page = body
                break
    page = re.split(r'</article>|<div class="(?:editor-summary|flex flex-wrap f-tags|detail-more)', page, maxsplit=1)[0]
    heading = r"<(h[234]|p)\b[^>]*>(.*?)</\1>"
    current = group = None
    start = 0
    for m in re.finditer(heading, page, re.I | re.S):
        label = media_sources._text(m[2]).strip(" -—·")
        block = re.fullmatch(r"(?:[一二三四\d]+[、.．]\s*)?(已上市|待上市|即将上市|预售)(?:车型|新车)?", label)
        if m[1] == "p" and not block and not (
                len(label) <= 32 and autohome._find_brand(label)[0]
                and not re.search(r"[。！？：，]|上市|售价|时间", label)):
            continue
        if current:
            yield group, current, page[start:m.start()]
        current = None
        if block:
            group = block[1]
        elif group:
            current = label
        start = m.end()
    if current:
        yield group, current, page[start:]


def parse(page, url, month, stamp):
    cars = []
    for group, label, markup in sections(page):
        brand, pos = autohome._find_brand(label)
        if not brand or autohome.is_ambiguous_roundup(label) or re.search(r"[/／、和]|盘点|汇总|上市|。", label):
            continue
        model = autohome._extract_model(label, pos, brand)
        if verify._name_rejected({"model": model}):
            continue
        body = html.unescape(re.sub("<[^>]+>", "\n", markup))
        fields = re.findall(r"(预售|上市)时间\s*[：:]\s*([^\n；;，。]+)", body)
        has_time = bool(fields)
        if not fields:
            fields = [("预售" if group == "预售" else "上市", group)]
        events = []
        for action, raw in fields:
            date = None
            raw = raw.strip()
            exact = re.fullmatch(r"\s*(?:(20\d\d)\s*年\s*)?(\d+)\s*月\s*(\d+)\s*日\s*", raw.removeprefix("将于"))
            if exact:
                try:
                    event_month = int(exact[2])
                    year = int(exact[1]) if exact[1] else month.year + (month.month == 12 and event_month == 1)
                    date = dt.date(year, event_month, int(exact[3])).isoformat()
                except ValueError:
                    pass
            presale = action == "预售"
            date_text = raw
            if has_time and group != "已上市" and not raw.startswith("将于"):
                date_text = "将于" + raw
            events.append(dict(type="presale" if presale else "listed",
                               event_kind="presale_event" if presale else "launch_event_conf",
                               date=date, confirmed=bool(date), date_text=date_text,
                               title=label + " · " + action, note=f"新出行{month.month}月上市规划 · {group}",
                               fetched_at=stamp, source=SOURCE_ID, source_url=url))
        photos = [u for u in media_sources.parse_image_urls(markup, url)
                  if not re.search("watermark|水印", u, re.I)]
        car = dict(id=car_id(brand, model), brand=brand, model=model, name=f"{brand} {model}",
                   timeline=events, highlights=[], images=photos, image_url=next(iter(photos), None))
        if photos:
            car["image_source"] = dict(kind="xchuxing_article", url=url, fetched_at=stamp)
        price = re.search(r"(?:预售价?|售价|指导价|限时(?:补贴|焕新)价)[：:\s]*\d+(?:\.\d+)?(?:\s*[-~–至]\s*\d+(?:\.\d+)?)?\s*万(?:元)?(?:起)?", body)
        if price:
            car["params"] = {"price_text": dict(value=price[0], source=SOURCE_ID, source_url=url, fetched_at=stamp)}
        cars.append(car)
    return cars


def fetch(session, data_dir):
    folder = Path(data_dir) / "cache"
    stamp = dt.datetime.now().astimezone().isoformat(timespec="seconds")

    def search_site():
        hits = {}
        available = False
        for keyword in ("重磅新车上市规划汇总", "新车上市规划"):
            result = session.get_json(URL + "api/v1/search/graphic-web", params={
                "keyword": keyword, "order": "new", "type": 1})
            if isinstance(result, dict) and isinstance(result.get("data"), list):
                available = True
                for row in result["data"]:
                    if isinstance(row, dict) and row.get("id"):
                        hits.setdefault(row["id"], {k: row.get(k) for k in ("title", "id", "relativeTime")})
        return list(hits.values()) if available else None

    rows = cached(folder, "search_v2", search_site, hours=2)
    cars, urls, missing, errors = [], [], [], []
    for month in target_months(dt.date.today()):
        candidates = {URL + "article/" + str(r["id"]): r.get("relativeTime") or ""
                      for r in (rows or []) if matches(r.get("title") or "", month, r.get("relativeTime") or "")}
        if not candidates:
            def search_web():
                links = media_sources._search(session, f'site:xchuxing.com/article {month.year}年{month.month}月 ("重磅新车上市规划汇总" OR "新车上市规划" OR "新车上市汇总")')
                return [u for u in (links or []) if ARTICLE.fullmatch(u)][:4]
            candidates = dict.fromkeys(cached(folder, "list_" + month.isoformat(), search_web, hours=2) or [], "")
        unreadable = False
        for url, published in candidates.items():
            hit = ARTICLE.fullmatch(url)
            if not hit:
                continue
            page = cached(folder, hit[1], lambda: session.get_text(url, encoding="utf-8"))
            title = re.search(r"<title>(.*?)</title>", page or "", re.S)
            if not title:
                unreadable = True
            if title and matches(title[1], month, published):
                records = parse(page, url, month, stamp)
                if records:
                    cars.extend(records)
                    urls.append(url)
                    break
                unreadable = True
        else:
            if unreadable or (rows is None and not candidates):
                errors.append(f"{month:%Y-%m} " + ("文章读取或解析失败" if unreadable else "站内搜索不可用，网页搜索未取得汇总"))
            else:
                missing.append(f"{month:%Y-%m} 汇总尚未发布")
    log.info("新出行文章 %s；%s", urls, "；".join(missing))
    return cars, dict(id=SOURCE_ID, name=SOURCE_NAME, url=URL, fetched_at=stamp, count=len(cars),
                      ok=not errors, articles=urls, note="；".join(missing) or None, error="；".join(errors) or None)
