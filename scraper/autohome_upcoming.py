"""汽车之家来源：即将上市日历（/newbrand/ 年度页底部的"即将上市"区块）。

年度页除分月上市日历（autohome.py 解析）外，页面底部还有一个
<div class="coming"> 区块，列出未来日期的上市排期：
  日期（如"2026年11月3日"）+ 车名 + 文章链接 + 图片，
一次请求即可拿到未来几周的"即将上市"清单（实测 10 条，覆盖到 11 月底）。
日期是汽车之家编辑整理的排期（计划日期），confirmed=true；
条目以 type=listed 未来节点进入时间线，stage 由统一规则算出（预热中）。
"""
import datetime
import logging
import re
from html.parser import HTMLParser

from autohome import _extract_model, _find_brand
from normalize import car_id, compute_stage, next_event

log = logging.getLogger("autohome_upcoming")

SOURCE_ID = "autohome_upcoming"
SOURCE_NAME = "汽车之家即将上市"
URL = "https://www.autohome.com.cn/newbrand/"

_RE_DATE = re.compile(r"(\d{4})年(\d{1,2})月(\d{1,2})日")


class _ComingParser(HTMLParser):
    """解析 div.coming 区块：li > txt(日期+车名两个 span) + img(a.pic + img)。"""

    def __init__(self):
        super().__init__()
        self.depth = 0
        self.cur = None
        self.phase = None
        self.n_spans = 0
        self.capture = None
        self.items = []

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        cls = (a.get("class") or "").split()
        if self.depth == 0:
            if tag == "div" and "coming" in cls:
                self.depth = 1
            return
        if tag == "div":
            self.depth += 1
            if "txt" in cls:
                self.phase = "txt"
                self.n_spans = 0
            elif "img" in cls:
                self.phase = "img"
            return
        if self.cur is None:
            if tag == "li":
                self.cur = {"date": "", "name": "", "href": "", "img": ""}
            return
        if tag == "span" and self.phase == "txt":
            self.n_spans += 1
            self.capture = "date" if self.n_spans == 1 else "name"
        elif tag == "a" and self.phase == "img":
            self.cur["href"] = a.get("href") or ""
        elif tag == "img" and self.phase == "img":
            self.cur["img"] = a.get("data-src") or a.get("src") or ""

    def handle_data(self, data):
        if self.capture and self.cur is not None:
            self.cur[self.capture] += data

    def handle_endtag(self, tag):
        if tag == "span" and self.capture:
            self.capture = None
        if tag == "li" and self.cur is not None:
            if self.cur.get("name", "").strip():
                self.items.append(self.cur)
            self.cur = None
        elif tag == "div" and self.depth > 0:
            self.depth -= 1
            if self.depth == 0:
                self.phase = None


def parse_coming(html_text):
    """解析"即将上市"区块，返回 [{date, name, href, img}]（date 为 YYYY-MM-DD 或 None）。"""
    p = _ComingParser()
    p.feed(html_text)
    items = []
    for it in p.items:
        name = (it["name"] or "").strip()
        date_text = (it["date"] or "").strip()
        m = _RE_DATE.search(date_text)
        items.append({
            "date": "%04d-%02d-%02d" % (int(m.group(1)), int(m.group(2)),
                                        int(m.group(3))) if m else None,
            "date_text": date_text,
            "name": name,
            "href": (it["href"] or "").split("#")[0],
            "img": it["img"] or "",
        })
    return items


def fetch(session, data_dir=None):
    """抓取汽车之家"即将上市"日历，返回 (cars, status)。"""
    now = datetime.datetime.now().astimezone().isoformat(timespec="seconds")
    status = {"id": SOURCE_ID, "name": SOURCE_NAME, "url": URL,
              "fetched_at": now, "ok": False, "count": 0, "error": None}
    cars = []
    try:
        html_text = session.get_text(URL, encoding="gb2312")
        if not html_text:
            raise RuntimeError("页面抓取失败")
        items = parse_coming(html_text)
        if not items:
            raise RuntimeError("页面中没有'即将上市'区块（结构可能变化）")
        for it in items:
            car = _build_car(it, now)
            if car:
                cars.append(car)
        log.info("autohome_upcoming 即将上市条目 %d 条", len(cars))
    except Exception as exc:
        log.error("autohome_upcoming 来源失败: %s", exc)
        status["error"] = str(exc)[:300]
    status["count"] = len(cars)
    status["ok"] = status["error"] is None
    return cars, status


def _build_car(it, fetched_at):
    name = it["name"]
    brand, bpos = _find_brand(name)
    if brand is not None:
        model = _extract_model(name, bpos, brand)
    else:
        model = name.strip()
    if not model:
        return None
    article_url = it["href"]
    if article_url.startswith("http://"):
        article_url = "https://" + article_url[len("http://"):]
    if not article_url or article_url.startswith("#"):
        article_url = URL
    image = (it["img"] or "").replace("80x0_", "640x0_")
    date = it["date"]
    note = "上市日期来自汽车之家'即将上市'日历，为计划日期"
    if date and int(date[8:10]) >= 28:
        note += "；月末日期或为'月内上市'占位"
    timeline = [{
        "type": "listed",
        "date": date,
        "date_text": "即将上市 · %s" % (it["date_text"] or "日期未标"),
        "confirmed": date is not None,
        "source": SOURCE_ID,
        "source_url": article_url,
        "fetched_at": fetched_at,
        "note": note,
        # 节点细分（任务4）：上市排期即上市类节点
        "event_kind": "launch_event_conf",
    }]
    today = datetime.date.today()
    return {
        "id": car_id(brand, model),
        "brand": brand,
        "model": model,
        "name": "%s %s" % (brand, model) if brand else model,
        "image_url": image or None,
        "images": [image] if image else [],
        "stage": compute_stage(timeline, today),
        "next_event": next_event(timeline, today),
        "highlights": [],
        "specs": None,
        "timeline": timeline,
        "field_sources": {
            "brand": {"source": SOURCE_ID, "fetched_at": fetched_at},
            "model": {"source": SOURCE_ID, "fetched_at": fetched_at},
            "name": {"source": SOURCE_ID, "fetched_at": fetched_at},
            "image_url": {"source": SOURCE_ID, "fetched_at": fetched_at},
        },
    }
