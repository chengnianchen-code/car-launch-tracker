"""工信部来源：《道路机动车辆生产企业及产品》公告/申报公示。

数据流：
1. 装备工业一司"文件发布"栏目列表 API（jpaas-publish-server/front/page/build/unit）
   -> 翻页（paramJson 协议）找到最近 10 批 公告 与 申报公示 文章；
2. 文章正文 API -> 提取《道路机动车辆生产企业及产品》.doc 附件链接；
3. 下载 .doc，用 macOS 自带 textutil 转文本，解析第一部分"汽车生产企业"准入表
   （单元格以 \\x07 分隔：企业名称/目录序号/商标/产品名称/产品型号）；
4. 只保留乘用车（轿车/多用途乘用车/运动型乘用车/越野乘用车）条目；
   单批超过 40 款时只取前 40 款（LIMIT_PER_BATCH，见 SOURCES.md）。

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
import eidc
import miit_catalog
import media_sources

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

# 单批乘用车最多保留的车型数（只是防异常的上限；见 SOURCES.md）
LIMIT_PER_BATCH = 200  # 2026-10-31：不再查 EIDC，放开到 200，避免新势力车型被截掉


def _batch_no_of(it):
    m = re.search(r"第(\d+)批", it["title"])
    return int(m.group(1)) if m else -1


def select_batches(items, limit=10):
    """从列表项里挑最近 N 个公告批次（跨页可能重复：按批次号去重、降序）。"""
    gonggao = [it for it in items if _RE_GONGGAO.match(it["title"])]
    seen, out = set(), []
    for it in sorted(gonggao, key=_batch_no_of, reverse=True):
        n = _batch_no_of(it)
        if n in seen:
            continue
        seen.add(n)
        out.append(it)
        if len(out) >= limit:
            break
    return out


def cap_rows(rows, limit=LIMIT_PER_BATCH):
    """单批车型数上限：超过 limit 只取前 limit 条；返回 (rows, truncated)。"""
    if len(rows) <= limit:
        return rows, False
    return rows[:limit], True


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


def _column_page_params(params, page_no):
    """第 page_no 页的请求参数（翻页协议见页面 page.js 与 SOURCES.md）。"""
    p = dict(params)
    p["paramJson"] = json.dumps({"pageNo": page_no, "pageSize": 24},
                                separators=(",", ":"))
    return p


def _fetch_column_list(session, max_pages=3):
    """返回栏目文章列表 [{title, href, date}]（含翻页）。

    单页只显示最近约 20 条（第 402 批公告在第二页）；翻页必须用
    paramJson={"pageNo":N,"pageSize":24}（页面 page.js 的协议），
    直接传 pageNo/page/p 等参数无效（实测）。
    """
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
    else:
        params = FALLBACK_COLUMN_PARAMS
    items = parse_channel_list(html_text)
    for page_no in range(2, max_pages + 1):
        html_text = _call_unit(session, _column_page_params(params, page_no))
        if not html_text:
            break
        page_items = parse_channel_list(html_text)
        if not page_items:
            break
        items.extend(page_items)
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
    # 只保留民用家用乘用车。排除专用/商用车，以及名称里偶然包含乘用车的车型。
    allowed = ("轿车", "多用途乘用车", "运动型乘用车", "越野乘用车")
    excluded = re.compile(r"公交|客车|货车|载货|仓栅|厢式|专用|专用车|冷藏|救护|邮政|旅居|底盘|运输车|垃圾车")
    rows = [r for r in rows if any(t in r["vehicle_type"] for t in allowed)
            and not excluded.search(r["vehicle_type"])]
    return rows


# ---------------------------------------------------------------- 参数解析
# 产品名称里的能源类型词（顺序敏感："插电式"要在"混合动力"前判断）。
# 三分类：所有混合动力归 hybrid。
_ENERGY_MARKERS = [
    ("增程", "hybrid", "erev"),   # 「插电式增程混合动力」算增程
    ("插电式", "hybrid", "phev"),
    ("燃料电池", "bev", "fcev"),
    ("纯电动", "bev", None),
    ("轻混", "hybrid", "mhev"),
    ("混合动力", "hybrid", "hev"),
]


def energy_from_vehicle_type(vtype):
    """从工信部产品名称推断能源三分类。

    返回 (energy_type, sub_type, energy_detail)。
    产品名称不含能源类型词（如普通"多用途乘用车"）时无法判断燃料种类，
    返回 (None, None, None)——公告 doc 没有燃料种类字段，不编造。
    """
    text = vtype or ""
    upper = text.upper()
    if "MHEV" in upper or "48V" in upper:
        return "hybrid", "mhev", "轻混"
    if "PHEV" in upper:
        return "hybrid", "phev", "插电式"
    if "EREV" in upper or "REEV" in upper:
        return "hybrid", "erev", "增程"
    if "增程" in text:
        return "hybrid", "erev", "增程"
    if "HEV" in upper:
        return "hybrid", "hev", "混合动力"
    if "油电" in text:
        return "hybrid", "hev", "油电混合"
    if "汽油" in text and "电" in text:
        return "hybrid", "hev", "汽油+电"
    for marker, etype, sub in _ENERGY_MARKERS:
        if marker in text:
            return etype, sub, marker
    return None, None, None


# 申报公示 doc 里车型明细的字段（宽松匹配；公告 doc 无这些字段）
_RE_DIM = re.compile(
    r"外形尺寸[^\d]{0,8}长[：:]\s*(\d{3,4})[^\d]{0,6}宽[：:]\s*(\d{3,4})"
    r"[^\d]{0,6}高[：:]\s*(\d{3,4})")
_RE_DIM_ALT = re.compile(r"外形尺寸[^\d]{0,6}(\d{3,4})\s*[×*xX]\s*(\d{3,4})"
                         r"\s*[×*xX]\s*(\d{3,4})")
_RE_WHEELBASE = re.compile(r"轴距[^\d]{0,6}(\d{3,4})")
_RE_FUEL = re.compile(r"燃料种类[：:]\s*([^\s\n\x07；;]+)")
# 明细一行一个字段，发动机/电动机/储能装置各字段可能跨行，用 [\s\S] 短跨度
_RE_ENGINE = re.compile(r"发动机[\s\S]{0,80}?排量[^\d]{0,6}(\d{3,5})"
                        r"(?:mL|ml|ML)?")
_RE_ENGINE_KW = re.compile(r"发动机[\s\S]{0,120}?功率[^\d]{0,6}(\d{2,4})"
                           r"\s*(?:kw|kW|KW)?")
_RE_MOTOR_KW = re.compile(r"电动机[\s\S]{0,120}?(?:峰值)?功率[^\d]{0,6}"
                          r"(\d{2,4})")
_RE_BATTERY = re.compile(r"储能装置[\s\S]{0,80}?容量[^\d]{0,6}"
                         r"(\d+(?:\.\d+)?)")


_ANCHOR_RE = re.compile(r"外形尺寸|轴距|燃料种类")
_MAX_ANCHOR_DIST = 1500
_WINDOW_AFTER = 2500


def extract_doc_params(txt, code):
    """在型号附近的文本窗口里提取外形尺寸/轴距/燃料种类等参数（申报公示格式）。

    型号在 doc 里可能出现多次（准入表 + 参数明细段）：取离参数特征词
    最近的一次出现，读取其后的窗口（避免准入表行误拿相邻车型的参数）。
    返回 {字段: 值}；特征词离型号太远/没有（如公告 doc 的准入表）返回 {}。
    这是尽力解析：公告 doc 实际不含这些字段（见 SOURCES.md），
    解析器面向申报公示 doc 的版式编写，遇到真实公示 doc 后会自动生效。
    """
    code = (code or "").strip()
    if not code:
        return {}
    patterns = [code, code.replace("、", "，").split("，")[0]]
    best_occ, best_dist = None, None
    for pat in patterns:
        for m in re.finditer(re.escape(pat), txt):
            tail = txt[m.end():m.end() + _MAX_ANCHOR_DIST]
            am = _ANCHOR_RE.search(tail)
            if not am:
                continue
            if best_dist is None or am.start() < best_dist:
                best_dist, best_occ = am.start(), m
    if best_occ is None:
        return {}
    win = txt[best_occ.end():best_occ.end() + _WINDOW_AFTER]
    fields = {}
    dm = _RE_DIM.search(win) or _RE_DIM_ALT.search(win)
    if dm:
        fields.update(length_mm=int(dm.group(1)),
                      width_mm=int(dm.group(2)),
                      height_mm=int(dm.group(3)))
    wm = _RE_WHEELBASE.search(win)
    if wm:
        fields["wheelbase_mm"] = int(wm.group(1))
    fm = _RE_FUEL.search(win)
    if fm:
        fields["fuel_text"] = fm.group(1).strip(" ：:，,。")
    em = _RE_ENGINE.search(win)
    if em:
        fields["displacement_l"] = round(int(em.group(1)) / 1000, 3)
    ekm = _RE_ENGINE_KW.search(win)
    if ekm:
        fields["engine_kw"] = int(ekm.group(1))
    mm = _RE_MOTOR_KW.search(win)
    if mm:
        fields["motor_kw"] = int(mm.group(1))
    bm = _RE_BATTERY.search(win)
    if bm:
        fields["battery_kwh"] = float(bm.group(1))
    return fields


def _doc_params_for_row(txt, row, article_url, fetched_at):
    """组装一条工信部条目的 params（能源类型 + 尽力解析的明细参数）。"""
    params = {}
    etype, sub, detail = energy_from_vehicle_type(row["vehicle_type"])
    if etype:
        rec = {"value": etype, "source": SOURCE_ID,
               "fetched_at": fetched_at, "source_url": article_url}
        if sub:
            rec["sub_type"] = sub
        params["energy_type"] = rec
    if detail:
        params["energy_detail"] = {"value": detail, "source": SOURCE_ID,
                                   "fetched_at": fetched_at,
                                   "source_url": article_url}
    for field, value in extract_doc_params(txt, row["model"]).items():
        if field == "fuel_text":
            # 燃料种类原文：由它推导 energy_type（比产品名称更准），不单独存
            ftype, fsub = derive_energy_from_fuel(value)
            # 产品名称已写明插电式/增程（混动）时以名称为准：doc 里的燃料种类
            # 可能是相邻条目错位抓到的，不能把混动改成纯电
            if ftype and not (etype == "hybrid" and sub in ("phev", "erev")):
                params["energy_type"] = {
                    "value": ftype, "source": SOURCE_ID,
                    "fetched_at": fetched_at, "source_url": article_url,
                    **({"sub_type": fsub} if fsub else {}),
                }
                params["energy_detail"] = {
                    "value": value, "source": SOURCE_ID,
                    "fetched_at": fetched_at, "source_url": article_url}
            continue
        params[field] = {"value": value, "source": SOURCE_ID,
                         "fetched_at": fetched_at, "source_url": article_url}
    return params


def derive_energy_from_fuel(fuel_text):
    """燃料种类原文 -> 能源三分类 (energy_type, sub_type)。

    "纯电动"=bev；"插电"=hybrid/phev；"增程"=hybrid/erev；
    "燃料电池/氢"=bev/fcev；"汽油/柴油"=ice；
    "汽油+电"归 hybrid/hev。
    """
    t = (fuel_text or "").strip()
    if not t:
        return None, None
    if "燃料电池" in t or "氢" in t:
        return "bev", "fcev"
    if "增程" in t:
        return "hybrid", "erev"
    if "插电" in t:
        return "hybrid", "phev"
    if "纯电动" in t:
        return "bev", None
    if "轻混" in t or "48v" in t.lower() or "mhev" in t.lower():
        return "hybrid", "mhev"
    has_elec = "电" in t
    if ("汽油" in t or "柴油" in t):
        if has_elec:
            return "hybrid", "hev"
        return "ice", None
    if "甲醇" in t or "天然气" in t:
        return "ice", None
    return None, None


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
    """抓取工信部最近 10 批《道路机动车辆生产企业及产品》公告/申报公示。

    返回 (cars, status)。cars 为 Car dict 列表；status 为来源状态，
    含扩展字段 batches（本来源抓到的批次信息列表，main.py 写入顶层 miit_batches）。
    """
    now = datetime.datetime.now().astimezone().isoformat(timespec="seconds")
    status = {"id": SOURCE_ID, "name": SOURCE_NAME, "url": CHANNEL_URL,
              "fetched_at": now, "ok": False, "count": 0, "error": None,
              "batches": []}
    cars = []
    catalog_rows = []
    try:
        items = _fetch_column_list(session)
        if not items:
            raise RuntimeError("无法获取栏目列表")
        # 最近 10 批公告（跨翻页按批次号去重、降序取 10）；申报公示如有也解析。
        articles = [("公告", it) for it in select_batches(items)]
        shenbao = next((it for it in items
                        if _RE_SHENBAO.search(it["title"])), None)
        if shenbao:
            articles.append(("申报公示", shenbao))
        log.info("MIIT 找到 %d 篇公告/申报文章", len(articles))
        download_dir = os.path.join(data_dir, "downloads")
        os.makedirs(download_dir, exist_ok=True)
        for kind, it in articles:
            try:
                batch_cars, batch_info, batch_catalog = _parse_one_article(
                    session, kind, it, download_dir, now)
                cars.extend(batch_cars)
                catalog_rows.extend(batch_catalog)
                if batch_info:
                    status["batches"].append(batch_info)
            except Exception as exc:  # 单篇失败不影响其他批次
                log.error("解析%s文章失败 %s: %s", kind, it["href"], exc)
        miit_catalog.apply_catalog(cars, catalog_rows, now)
        log.info("MIIT 免验证码目录附件解析：%d 条乘用车记录", len(catalog_rows))
        supplemental = media_sources.batch_412_media_records(session, data_dir, now)
        if supplemental:
            cars.extend(supplemental)
            status["batches"] = [b for b in status["batches"]
                                 if b.get("batch") != 402]
            status["batches"].insert(0, {
                "batch": 412, "title": "媒体报道汇总的第412批申报车型（非官方附件记录）",
                "published_at": None, "source_url": media_sources.QQ_BATCH_412,
                "fetched_at": now, "count": len(supplemental),
                "with_photo": sum(bool((c.get("miit") or {}).get("photo_url"))
                                   for c in supplemental), "truncated": False,
                "source_type": "media_report"})
            cars = [c for c in cars if (c.get("miit") or {}).get("batch") != 402]
        media_stats = media_sources.enrich(session, cars, data_dir, now)
        media_stats["batch_412_records"] = len(supplemental)
        status["media_sources"] = media_stats
        log.info("媒体来源补充：文章 %d，参数 %d，照片 %d，media_report %d（带水印 %d）",
                 media_stats["articles"], media_stats["fields"],
                 media_stats["photos"], media_stats["media_reports"],
                 media_stats["watermarked"])
        eidc_stats = eidc.enrich(session, cars, now)
        status["eidc"] = eidc_stats
        log.info("MIIT EIDC 参数补充：尝试 %d，失败 %d，字段 %d，照片 %d",
                 eidc_stats["attempted"], eidc_stats["failed"],
                 eidc_stats["fields"], eidc_stats["photos"])
        news_stats = miit_catalog.find_news_photos(session, cars, data_dir, now)
        status["miit_news"] = news_stats
        log.info("MIIT 媒体申报图尝试：普通请求 %d/60，核对文章 %d，照片 %d，失败 %d",
                 news_stats["requests"], news_stats["articles_checked"],
                 news_stats["photos"], news_stats["failed"])
    except Exception as exc:
        log.error("MIIT 来源失败: %s", exc)
        status["error"] = str(exc)[:300]
    status["count"] = len(cars)
    status["ok"] = status["error"] is None
    return cars, status


def _parse_one_article(session, kind, it, download_dir, fetched_at):
    """解析一篇公告/申报公示文章，返回 (cars, batch_info)。

    batch_info 为顶层 miit_batches 条目（批次号/标题/发布日期/车数/图数）。
    """
    article_url = urllib.parse.urljoin("https://www.miit.gov.cn", it["href"])
    m = re.search(r"第(\d+)批", it["title"])
    batch_num = int(m.group(1)) if m else None
    batch = "第%s批" % batch_num if batch_num else (kind or "")
    date = it["date"] or None
    # 公告发布日期为 YYYY-MM-DD（列表里的日期）
    published = date

    doc_name = "miit_%s.doc" % (batch or kind)
    doc_path = os.path.join(download_dir, doc_name)
    # doc 缓存：已下载过的不重复下载（data/downloads/ 在 .gitignore）
    body = _fetch_article_body(session, article_url)
    if not body and not os.path.exists(doc_path):
        raise RuntimeError("正文接口失败")
    if not os.path.exists(doc_path):
        doc_url = _find_attachment(body)
        if not doc_url:
            raise RuntimeError("未找到《道路机动车辆生产企业及产品》doc 附件")
        content = session.get_bytes(doc_url)
        if not content:
            raise RuntimeError("附件下载失败")
        with open(doc_path, "wb") as f:
            f.write(content)
    txt_path = doc_path + ".txt"
    if not os.path.exists(txt_path):
        if not _doc_to_text(doc_path, txt_path):
            raise RuntimeError("doc 转文本失败")
    txt = open(txt_path, encoding="utf-8", errors="replace").read()
    rows, truncated = cap_rows(parse_doc_txt(txt))
    log.info("MIIT %s %s: 乘用车准入条目 %d 条%s", kind, batch, len(rows),
             "（超过 %d 款，只取前 %d 款）" % (LIMIT_PER_BATCH, LIMIT_PER_BATCH)
             if truncated else "")
    cars = []
    for r in rows:
        brand, model = r["brand"], r["model"]
        params = _doc_params_for_row(txt, r, article_url, fetched_at)
        car = {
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
            # 工信部条目信息（任务4）：批次/型号/产品名称/商标/企业。
            # 公告 doc 无照片（白底图）与尺寸参数——photos/尺寸为 null，见 SOURCES.md。
            "miit": {
                "batch": batch_num,
                "model_code": model,
                "product_name": r["vehicle_type"],
                "brand": brand,
                "company": r["company"],
                "photo_url": None,
            },
            "timeline": [{
                "type": "miit",
                "date": published,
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
        }
        if params:
            car["params"] = params
        cars.append(car)
    catalog_rows = miit_catalog.download_batch(
        session, body, batch_num, os.path.dirname(download_dir), article_url) if body else []
    batch_info = {
        "batch": batch_num,
        "title": it["title"],
        "published_at": published,
        "source_url": article_url,
        "fetched_at": fetched_at,
        "count": len(cars),
        "with_photo": 0,  # 公告 doc 无照片；照片来源未找到（见 SOURCES.md）
    }
    if truncated:
        batch_info["truncated"] = True
    return cars, batch_info, catalog_rows
