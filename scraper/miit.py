"""工信部来源：《道路机动车辆生产企业及产品》公告/申报公示。

数据流：
1. 装备工业一司"文件发布"栏目列表 API（jpaas-publish-server/front/page/build/unit）
   -> 找到最新的 公告 与 申报公示 文章；
2. 文章正文 API -> 提取《道路机动车辆生产企业及产品》.doc 附件链接；
3. 下载 .doc，用 macOS 自带 textutil 转文本，解析第一部分"汽车生产企业"准入表
   （单元格以 \\x07 分隔：企业名称/目录序号/商标/产品名称/产品型号）；
4. 只保留乘用车（轿车/多用途乘用车/运动型乘用车/越野乘用车）条目。

miit.gov.cn 首页有加速乐(jsl)反爬，但这些 API 接口带普通 UA + Referer +
X-Requested-With 即可稳定访问（实测）。见 SOURCES.md。
"""
import datetime
import html
import json
import logging
import os
import re
import subprocess
import urllib.parse
from html.parser import HTMLParser

from normalize import car_id

log = logging.getLogger("miit")

SOURCE_ID = "miit"
SOURCE_NAME = "工信部申报/公告"
CHANNEL_URL = "https://www.miit.gov.cn/jgsj/zbys/wjfb/index.html"
UNIT_API = ("https://www.miit.gov.cn/api-gateway/jpaas-publish-server/"
            "front/page/build/unit")

# 实测可用的栏目参数（2026-10 抓取验证）；若失效则从频道首页动态解析
FALLBACK_COLUMN_PARAMS = {
    "parseType": "buildstatic",
    "webId": "8d828e408d90447786ddbe128d495e9e",
    "tplSetId": "209741b2109044b5b7695700b2bec37e",
    "pageType": "column",
    "tagId": "当前栏目_list",
    "editType": "null",
    "pageId": "28ac65269a12494f81b5a832bce5f51c",
}

# 公告：《道路机动车辆生产企业及产品》（第411批）、……
_RE_GONGGAO = re.compile(r"^《道路机动车辆生产企业及产品》（第\d+批）")
# 申报公示：关于《道路机动车辆生产企业及产品公告》（第N批）……拟发布内容的公示
_RE_SHENBAO = re.compile(r"道路机动车辆生产企业及产品公告.*拟发布内容的公示")

_RE_ATTR = re.compile(r'(\w+)="([^"]*)"')


def _extract_unitbuild(page_html, page_type):
    """从页面 HTML 里找 unitbuild 脚本标签，返回其 queryData 字典。"""
    for m in re.finditer(r"<script[^>]*src=\"[^\"]*unitbuild\.js[^\"]*\"[^>]*>", page_html):
        tag = m.group(0)
        attrs = dict(_RE_ATTR.findall(tag))
        query = attrs.get("queryData")
        if not query:
            continue
        data = None
        for attempt in (html.unescape(query),
                        html.unescape(query).replace("'", '"')):
            try:
                data = json.loads(attempt)
                break
            except ValueError:
                continue
        if not isinstance(data, dict):
            continue
        if not isinstance(data, dict):
            continue
        if data.get("pageType") == page_type or (
                page_type == "column" and "栏目" in (data.get("tagId") or "")
        ) or (page_type == "article" and "文章正文" in (data.get("tagId") or "")):
            return data
    return None


def _call_unit(session, params):
    resp = session.get_json(UNIT_API, params=params,
                            headers={"Referer": CHANNEL_URL,
                                     "X-Requested-With": "XMLHttpRequest"})
    if not resp:
        return None
    return (resp.get("data") or {}).get("html")


def _fetch_column_list(session):
    """返回栏目文章列表 [{title, href, date}]。"""
    html_text = _call_unit(session, FALLBACK_COLUMN_PARAMS)
    if not html_text:
        # 参数可能已轮换：抓频道首页动态解析
        page = session.get_text(CHANNEL_URL)
        if not page:
            return None
        data = _extract_unitbuild(page, "column")
        if not data:
            return None
        params = {k: ("null" if v is None else v) for k, v in data.items()}
        html_text = _call_unit(session, params)
        if not html_text:
            return None
    items = parse_channel_list(html_text)
    return items


class _ChannelListParser(HTMLParser):
    def __init__(self):
        super().__init__()
        self.items = []
        self.in_li = False
        self.cur = None
        self.capture = None

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if tag == "li" and "cf" in (a.get("class") or "").split():
            self.in_li = True
            self.cur = {"href": None, "title": None, "date": None}
        elif self.in_li and tag == "a":
            self.cur["href"] = a.get("href")
            self.cur["title"] = a.get("title") or ""
        elif self.in_li and tag == "span" and "fr" in (a.get("class") or "").split():
            self.capture = "date"

    def handle_data(self, data):
        if self.in_li and self.cur and self.capture == "date":
            self.cur["date"] = (self.cur["date"] or "") + data

    def handle_endtag(self, tag):
        if tag == "li" and self.in_li:
            if self.cur and self.cur.get("href"):
                self.items.append(self.cur)
            self.in_li = False
            self.cur = None
            self.capture = None
        elif tag in ("a", "span"):
            self.capture = None


def parse_channel_list(html_text):
    p = _ChannelListParser()
    p.feed(html_text)
    items = []
    for it in p.items:
        title = re.sub(r"\s+", "", it["title"] or "")
        items.append({"title": title, "href": it["href"],
                      "date": (it["date"] or "").strip()})
    return items


def _fetch_article_body(session, article_url):
    """返回文章正文 HTML（含附件链接）；失败返回 None。

    实测 tagId 必须用 "文章正文"（页面里的 "文章正文2" 只返回空壳）。
    """
    m = re.search(r"art_([0-9a-f]+)\.html", article_url)
    if not m:
        return None
    web_id, tpl_set_id = (FALLBACK_COLUMN_PARAMS["webId"],
                          FALLBACK_COLUMN_PARAMS["tplSetId"])
    page = session.get_text(article_url)
    if page:
        data = _extract_unitbuild(page, "article")
        if data:
            web_id = data.get("webId") or web_id
            tpl_set_id = data.get("tplSetId") or tpl_set_id
    params = {
        "parseType": "build",
        "webId": web_id,
        "tplSetId": tpl_set_id,
        "pageType": "article",
        "tagId": "文章正文",
        "editType": "null",
        "pageId": m.group(1),
    }
    return _call_unit(session, params)


_ATTACH_RE = re.compile(
    r'<a[^>]*href="([^"]+\.doc)"[^>]*>(.*?)</a>', re.S | re.I)


def _find_attachment(body_html):
    """找《道路机动车辆生产企业及产品》的 .doc 附件链接。"""
    for m in _ATTACH_RE.finditer(body_html or ""):
        href, text = m.group(1), re.sub(r"\s+", "", m.group(2))
        if "道路机动车辆生产企业及产品" in text or "doc" in href:
            return urllib.parse.urljoin("https://www.miit.gov.cn", href)
    return None


# 行单元格：企业名称 / 《目录》序号 / 商标 / 产品名称 / 产品型号
_RE_CATALOG = re.compile(r"^\d+$")
_RE_MODEL_CODE = re.compile(r"^[A-Za-z0-9]{3,}(?:[、，,][A-Za-z0-9]{3,})*$")
_RE_COMPANY = re.compile(r"公司|集团|厂|企业")


def parse_doc_txt(txt):
    """解析 .doc 文本，返回乘用车准入条目列表。

    每个条目：{company, catalog_no, brand, vehicle_type, model}
    """
    start = txt.find("一、汽车生产企业")
    end = txt.find("民用改装车生产企业")
    if start != -1 and end != -1 and end > start:
        seg = txt[start:end]
    else:
        s2, e2 = txt.find("第一部分"), txt.find("第二部分")
        seg = txt[s2:e2] if s2 != -1 and e2 != -1 and e2 > s2 else txt
    cells = [c.strip() for c in seg.split("\x07")]
    rows = []
    i = 0
    while i + 4 < len(cells):
        c0, c1, c2, c3, c4 = cells[i:i + 5]
        if (_RE_COMPANY.search(c0) and _RE_CATALOG.match(c1)
                and c2.endswith("牌") and c3 and not c3.endswith("牌")
                and _RE_MODEL_CODE.match(c4) and re.search(r"\d", c4)):
            rows.append({
                "company": c0,
                "catalog_no": c1,
                "brand": c2[:-1] if c2.endswith("牌") else c2,
                "vehicle_type": c3,
                "model": c4.replace("，", "、"),
            })
            i += 5
        else:
            i += 1
    # 只保留乘用车（轿车 / 多用途 / 运动型 / 越野 乘用车）
    rows = [r for r in rows
            if ("乘用车" in r["vehicle_type"] or "轿车" in r["vehicle_type"])]
    return rows


def _doc_to_text(doc_path, txt_path):
    """textutil 转文本（macOS 自带）。"""
    proc = subprocess.run(
        ["textutil", "-convert", "txt", "-output", txt_path, doc_path],
        capture_output=True, text=True, timeout=60)
    if proc.returncode != 0:
        log.warning("textutil failed: %s", proc.stderr.strip())
        return False
    return True


def fetch(session, data_dir):
    """抓取工信部最新公告/申报公示并解析。

    返回 (cars, status)。cars 为 Car dict 列表；status 为来源状态。
    """
    now = datetime.datetime.now().astimezone().isoformat(timespec="seconds")
    status = {"id": SOURCE_ID, "name": SOURCE_NAME, "url": CHANNEL_URL,
              "fetched_at": now, "ok": False, "count": 0, "error": None}
    cars = []
    try:
        items = _fetch_column_list(session)
        if not items:
            raise RuntimeError("无法获取栏目列表")
        gonggao = next((it for it in items if _RE_GONGGAO.match(it["title"])), None)
        shenbao = next((it for it in items
                        if _RE_SHENBAO.search(it["title"])), None)
        if not gonggao and not shenbao:
            raise RuntimeError("栏目列表中没有找到公告/申报公示文章")
        # 每种取最新一篇，去重（同一篇文章可能同时命中两个模式）
        seen = set()
        articles = []
        for kind, it in (("公告", gonggao), ("申报公示", shenbao)):
            if it and it["href"] not in seen:
                seen.add(it["href"])
                articles.append((kind, it))
        log.info("MIIT 找到 %d 篇公告/申报文章", len(articles))
        download_dir = os.path.join(data_dir, "downloads")
        os.makedirs(download_dir, exist_ok=True)
        for kind, it in articles:
            try:
                cars.extend(_parse_one_article(session, kind, it,
                                               download_dir, now))
            except Exception as exc:  # 单篇失败不影响另一篇
                log.error("解析%s文章失败 %s: %s", kind, it["href"], exc)
    except Exception as exc:
        log.error("MIIT 来源失败: %s", exc)
        status["error"] = str(exc)[:300]
    status["count"] = len(cars)
    status["ok"] = status["error"] is None
    return cars, status


def _parse_one_article(session, kind, it, download_dir, fetched_at):
    article_url = urllib.parse.urljoin("https://www.miit.gov.cn", it["href"])
    body = _fetch_article_body(session, article_url)
    if not body:
        raise RuntimeError("正文接口失败")
    doc_url = _find_attachment(body)
    if not doc_url:
        raise RuntimeError("未找到《道路机动车辆生产企业及产品》doc 附件")
    content = session.get_bytes(doc_url)
    if not content:
        raise RuntimeError("附件下载失败")
    batch = ""
    m = re.search(r"第(\d+)批", it["title"])
    if m:
        batch = "第%s批" % m.group(1)
    doc_name = "miit_%s.doc" % (batch or kind)
    doc_path = os.path.join(download_dir, doc_name)
    txt_path = os.path.join(download_dir, doc_name + ".txt")
    with open(doc_path, "wb") as f:
        f.write(content)
    if not _doc_to_text(doc_path, txt_path):
        raise RuntimeError("doc 转文本失败")
    txt = open(txt_path, encoding="utf-8", errors="replace").read()
    os.remove(txt_path)
    rows = parse_doc_txt(txt)
    log.info("MIIT %s %s: 乘用车准入条目 %d 条", kind, batch or "", len(rows))
    cars = []
    for r in rows:
        brand, model = r["brand"], r["model"]
        date = it["date"] or None
        cars.append({
            "id": car_id(brand, model),
            "brand": brand,
            "model": model,
            "name": "%s %s" % (brand, model),
            "image_url": None,
            "images": [],
            "stage": "miit",
            "highlights": [],
            "specs": {
                "vehicle_type": r["vehicle_type"],
                "company": r["company"],
                "catalog_no": r["catalog_no"],
            },
            "timeline": [{
                "type": "miit",
                "date": date,
                "date_text": "《道路机动车辆生产企业及产品》%s%s · %s" % (
                    batch, kind, r["vehicle_type"]),
                "confirmed": True,
                "source": SOURCE_ID,
                "source_url": article_url,
                "fetched_at": fetched_at,
                "note": "%s《道路机动车辆生产企业及产品》%s，附件为 doc（官方原文，无外观图）" % (
                    kind, batch),
            }],
            "field_sources": {
                "brand": {"source": SOURCE_ID, "fetched_at": fetched_at},
                "model": {"source": SOURCE_ID, "fetched_at": fetched_at},
                "name": {"source": SOURCE_ID, "fetched_at": fetched_at},
                "specs": {"source": SOURCE_ID, "fetched_at": fetched_at},
            },
        })
    return cars
