"""汽车之家来源：上市新车日历（/newbrand/）。

页面为 gb2312 编码的单页年度日历（实测约 820KB，含当年全部月份），
按 <dl class="all-list"> 分月，每月内 <dd class="carinfo"> 一条上市/预售新闻：
- 文章链接 + 图片(data-src) + 标题(span.title) + 车系页链接。
标题本身携带 车型名、上市/预售日期、价格与亮点，如：
  "魏牌高山8 HEV将于10月26日上市 预售27.58万起 2.0T+双电机混动"
因此一个请求即可拿到全部字段，无需逐篇抓文章页。
图片域名 *.autoimg.cn 无 Referer 防盗链（实测 curl 不带 Referer 可直取），
故 JSON 中直接用原始 URL；data-src 的 200x0 缩略图替换为 640x0 大图。
"""
import datetime
import logging
import re
from html.parser import HTMLParser

from normalize import car_id, compute_stage, normalize_name

log = logging.getLogger("autohome")

SOURCE_ID = "autohome"
SOURCE_NAME = "汽车之家上市日历"
URL = "https://www.autohome.com.cn/newbrand/"
# 只保留最近 N 个月的条目（页面含整年数据，太旧的对"追踪中"没有意义）
RECENT_MONTHS = 4

# ---------------------------------------------------------------- 品牌词典
# 中国市场常见品牌（按长度降序用于最长匹配；顺序影响同长度时的优先级）
BRANDS = [
    "阿斯顿马丁", "阿斯顿·马丁", "阿斯顿・马丁", "阿尔法罗密欧", "梅赛德斯",
    "凯迪拉克", "英菲尼迪", "捷尼赛思", "长安启源", "吉利银河",
    "玛莎拉蒂", "兰博基尼", "劳斯莱斯", "保时捷", "斯巴鲁", "特斯拉", "沃尔沃",
    "雷克萨斯", "斯柯达", "雪铁龙", "雪佛兰", "克莱斯勒", "迈凯伦", "法拉利",
    "路特斯", "广汽传祺", "奇瑞风云", "东风风行", "北京现代", "江铃福特",
    "长安欧尚", "长安凯程", "广汽埃安", "广汽本田", "广汽丰田", "东风本田",
    "东风日产", "东风标致", "东风雪铁龙", "一汽奔腾", "一汽红旗", "一汽大众",
    "上汽大众", "上汽通用", "五十铃", "玛莎拉", "捷豹", "路虎", "宾利",
    "道奇", "讴歌", "铃木", "三菱", "雷诺", "标致", "菲亚特", "吉普",
    "jeep", "mini", "smart", "amg", "iCAR", "icar", "aion",
    "红旗", "解放", "东风", "风神", "奕派", "岚图", "猛士", "纳米", "启辰",
    "大众", "奥迪", "捷达", "别克", "现代", "起亚", "长城", "哈弗", "欧拉",
    "魏牌", "坦克", "宝马", "大通", "名爵", "mg", "荣威", "飞凡", "智己",
    "依维柯", "极狐", "吉利", "极氪", "领克", "几何", "睿蓝", "极星", "江淮",
    "思皓", "钇为", "江铃", "福特", "林肯", "宇通", "日产", "比亚迪", "腾势",
    "仰望", "广汽", "传祺", "埃安", "昊铂", "合创", "五菱", "宝骏", "长安",
    "深蓝", "启源", "阿维塔", "奇瑞", "捷途", "星途", "开瑞", "威麟", "爱咖",
    "观致", "理想", "小鹏", "蔚来", "乐道", "萤火虫", "零跑", "哪吒", "小米",
    "问界", "享界", "智界", "尊界", "赛力斯", "蓝电", "奔驰", "本田", "丰田",
    "马自达", "莲花", "高合", "创维", "远航", "大运", "极越", "威马", "爱驰",
    "天际", "云度", "海马", "东南", "众泰", "猎豹", "力帆", "金杯", "昌河",
    "华泰", "斯威", "汉腾", "宝沃", "纳智捷", "陆风", "黄海", "野马", "凯翼",
    "北京", "华晨", "中兴", "九龙", "大迪", "新特", "国金", "知豆", "恒驰",
    "猛士", "昊珀", "与众", "奔腾", "风云", "银河", "澎程", "华境", "奕境",
    "纵横", "家越", "极石", "悠跑", "捷尼赛", "睿蓝", "方程豹", "迈巴赫",
    "铂智", "启境", "悦意", "易至", "神行者", "FREELANDER", "途观", "北汽",
    "星海", "罗伦士", "鑫源", "海豹", "艾瑞泽",
]
_BRAND_RE = re.compile(
    "|".join(re.escape(b) for b in sorted(set(BRANDS), key=len, reverse=True)),
    re.I)

# 事件短语 -> timeline type。按"最像事件"的顺序排列。
_EVENT_ALTERNATION = [
    (r"官图发布|官方图片发布|官图", "official_images"),
    (r"开启预售|启动预售|预售开启|开启预订|预订开启", "presale"),
    (r"开启盲订|正式开启盲订|盲订", "presale"),
    (r"上市发布会|发布会", "launch_event"),
    # "上市权益价/上市一口价" 是价格说法，不是上市事件
    (r"正式上市|上市(?!权益价|一口价|价)", "listed"),
    (r"开启交付|开售", "on_sale"),
    (r"全球首发|首发", "official_images"),
    (r"亮相", "official_images"),
    (r"价格公布|售价公布|国内售价", "listed"),
    (r"发布", "launch_event"),
    (r"将推出|曝光|谍照|一文看懂|抢先看|新增", "teaser"),
]
# 带日期的形式：将于10月26日上市 / 将于11月上市 / 将于10月底上市 …
_RE_EVENT_WITH_DATE = re.compile(
    r"将于((?:20\d{2}年)?\d{1,2}月(?:\d{1,2}日|底)?)??"
    r"(官图发布|官方图片发布|官图|开启预售|启动预售|预售开启|开启预订|预订开启"
    r"|开启盲订|正式开启盲订|盲订|上市发布会|发布会|正式上市|上市(?!权益价|一口价|价)"
    r"|开启交付|开售|全球首发|首发|亮相|发布|将推出|曝光|谍照|一文看懂|抢先看)")
_RE_EVENT_ANY = re.compile(
    "|".join("(?:%s)" % pat for pat, _ in _EVENT_ALTERNATION))
_RE_DATE = re.compile(r"(20\d{2})?年?(\d{1,2})月(\d{1,2})日")
_RE_MONTH = re.compile(r"(20\d{2})年(\d{1,2})月")
_RE_PRICE = re.compile(
    r"(?:限时)?(?:预售价?|售价?|指导价|起售价|权益价|先享价)?\s*"
    r"([0-9]+(?:\.[0-9]+)?万[元]?)(?:起)?")
_RE_RANGE = re.compile(r"(?:CLTC|NEDC|WLTC)?续航[^0-9]{0,4}([0-9]{2,4}km)")


def extra_brands(names):
    """把其他来源（如工信部商标）发现的品牌补充进词典。"""
    for n in names or []:
        b = normalize_name(n)
        if b and len(b) >= 2 and b not in BRANDS:
            BRANDS.append(b)
    global _BRAND_RE
    _BRAND_RE = re.compile(
        "|".join(re.escape(b) for b in sorted(set(BRANDS), key=len, reverse=True)),
        re.I)


def _find_brand(title):
    """在标题里找最早的品牌匹配；返回 (brand, start)。"""
    best = None
    for m in _BRAND_RE.finditer(title):
        if best is None or m.start() < best.start():
            best = m
    if best is None:
        return None, None
    return best.group(0), best.start()


def _split_segments(text):
    """把标题片段切成亮点小段。"""
    parts = re.split(r"[\s/，,、；;|]", text or "")
    return [p.strip(" ：:。．·") for p in parts if p.strip(" ：:。．·")]


def parse_title(title, month_text):
    """解析一条上市日历标题。

    返回 dict：brand/model/name/date/type/highlights/price/range 等。
    事件可能位于车名之后（常见），也可能位于标题开头（车名在事件后），
    两种布局都处理。
    """
    t = (title or "").strip()
    # 1. 找出所有事件匹配（带日期的优先，其次按标题中最后出现的事件）
    events = []
    for m in _RE_EVENT_WITH_DATE.finditer(t):
        dm = _RE_DATE.search(m.group(1) or "")
        has_day = bool(dm)
        approx = bool(m.group(1)) and not has_day  # 月底/只有月份
        events.append((m.start(), m.end(), m.group(0),
                       has_day, approx, m.group(1) or ""))
    for m in _RE_EVENT_ANY.finditer(t):
        # 与带日期事件重叠的跳过（同一处文字）
        if any(s <= m.start() < e for s, e, _, _, _, _ in events):
            continue
        events.append((m.start(), m.end(), m.group(0), False, False, ""))
    if not events:
        return {"brand": None, "model": None, "name_region": t,
                "event": None, "type": None, "date": None, "date_text": None,
                "highlights": [], "price": None, "range": None,
                "month": month_text}
    # 选择主事件：完整日期 > 模糊日期(月底/月份) > 无日期；同级取最靠后的
    def _prio(e):
        if e[3]:
            return 2
        if e[4]:
            return 1
        return 0

    primary = max(events, key=lambda e: (_prio(e), e[0]))
    estart, eend, event, has_day, approx, date_text = primary
    name_region = t[:estart]
    tail = t[eend:]

    # 2. 车型名 = 品牌 + 品牌之后的文字；车名不在事件前时从事件后找
    brand, bpos = _find_brand(name_region)
    before = ""
    if brand is not None:
        model = _extract_model(name_region, bpos, brand)
        before = name_region[:bpos]
    else:
        # 事件后的文字里再找一次（车名在事件后），在品牌之后的事件处截断
        brand2, bpos2 = _find_brand(tail)
        if brand2 is not None:
            m3 = _RE_EVENT_ANY.search(tail, bpos2 + len(brand2))
            seg = tail[:m3.start()] if m3 else tail
            brand = brand2
            model = _extract_model(seg, bpos2, brand2)
            tail = (seg[:bpos2] + " " + seg[bpos2 + len(brand2):]).strip()
        else:
            # 无品牌兜底：去开头的价格，取最后一个空格分隔片段当车型名
            seg2 = re.sub(
                r"^(?:现款售|限时(?:权益价|售)?|(?:预)?售价?|售)?[^\d]*?"
                r"\d+(?:\.\d+)?万元?(?:起)?\s*", "", name_region)
            chunks = _split_segments(seg2)
            model = None
            if chunks:
                cand = chunks[-1]
                # 纯英文片段与前一个中英混合片段拼回（如 天逸C5 + AIRCROSS）
                if (len(chunks) >= 2 and re.fullmatch(r"[a-z0-9]+", cand, re.I)
                        and re.search(r"[一-鿿0-9]", chunks[-2])):
                    cand = chunks[-2] + " " + cand
                # 纯中文且无数字的片段多为描述语（如"尺寸加大"），丢弃
                if re.search(r"[0-9a-z]", cand, re.I):
                    model = _clean_model(cand)
            if model is None and event:
                # 车名在事件词里（如"一文看懂全新秦PLUS DM-i"）
                ev_text = re.sub(
                    "|".join("(?:%s)" % p for p, _ in _EVENT_ALTERNATION),
                    "", event)
                ev_text = ev_text.strip(" ：:，,·")
                if (ev_text and re.search(r"[0-9a-z]", ev_text, re.I)
                        and "等" not in ev_text and "、" not in ev_text):
                    model = _clean_model(ev_text)
            before = name_region

    # 3. 日期解析（月份来自分组标题）
    date = None
    gm = _RE_MONTH.search(month_text or "")
    year = int(gm.group(1)) if gm else None
    if has_day and date_text:
        dm = _RE_DATE.search(date_text)
        if dm:
            if dm.group(1):
                year = int(dm.group(1))
            date = "%04d-%02d-%02d" % (year, int(dm.group(2)), int(dm.group(3)))
    elif approx and date_text:
        # "将于10月底上市"：按当月最后一天估算，confirmed=False；
        # 只有月份（如"将于11月上市"）：date 留空
        mm = re.search(r"(\d{1,2})月底", date_text)
        if mm and year:
            import calendar
            last = calendar.monthrange(year, int(mm.group(1)))[1]
            date = "%04d-%02d-%02d" % (year, int(mm.group(1)), last)

    # 4. 事件类型
    etype = None
    for pat, typ in _EVENT_ALTERNATION:
        if re.search(pat, event or ""):
            etype = typ
            break
    # 5. 亮点：车名前 + 事件后的片段
    highlights = _split_segments(before) + _split_segments(tail)
    price = None
    rng = None
    for seg in _split_segments(t):
        pm = _RE_PRICE.search(seg)
        if pm and price is None:
            price = pm.group(0)
            if seg.endswith("起") and not price.endswith("起"):
                price += "起"
        rm = _RE_RANGE.search(seg)
        if rm and rng is None:
            rng = rm.group(1)
    return {
        "brand": brand, "model": model, "name_region": name_region,
        "event": event, "type": etype, "date": date, "date_text": date_text,
        "approx": approx, "highlights": highlights[:6], "price": price,
        "range": rng, "month": month_text,
    }


# 车名区域内的截断点：次要事件词 + 预告类短语
_RE_INNER_CUT = re.compile(
    "|".join("(?:%s)" % pat for pat, _ in _EVENT_ALTERNATION) + r"|更多预告|预告")


def _clean_model(model):
    model = re.sub(r"^(?:20\d{2}款|全新一代|新一代|全新|新款|换代|改款"
                   r"|发布|预告)\s*", "", (model or "").strip())
    model = re.sub(r"\s*(?:新版本车型|新版本|更多预告|实车|预告|预计新车|新车)$",
                   "", model)
    return model.strip(" -·．?？!！") or None


def _extract_model(region, bpos, brand):
    tail = region[bpos + len(brand):]
    m_inner = _RE_INNER_CUT.search(tail)
    # 与品牌紧邻的事件词（如"别克发布世纪…"）不截断，之后由 _clean_model 去掉
    if m_inner and m_inner.start() > 1:
        cand = tail[:m_inner.start()]
    else:
        cand = tail
    return _clean_model(cand) or _clean_model(tail)


class _NewBrandParser(HTMLParser):
    """解析 /newbrand/ 的 dl.all-list 结构。"""

    def __init__(self):
        super().__init__()
        self.months = []  # [(month_text, [entry dicts])]
        self.cur_month = None
        self.cur = None
        self.capture = None

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        cls = (a.get("class") or "").split()
        if tag == "dt" and "month" in cls:
            self.cur_month = ""
            self.capture = "month"
        elif tag == "dd" and "carinfo" in cls:
            self.cur = {"title": "", "href": "", "img": "", "series": ""}
            if self.cur_month is not None:
                self.months.append((self.cur_month, []))
                self.cur_month = None
        elif tag == "a" and self.cur is not None and "pic" in cls:
            self.cur["href"] = a.get("href")
        elif tag == "img" and self.cur is not None:
            self.cur["img"] = a.get("data-src") or a.get("src") or ""
        elif tag == "span" and "title" in cls and self.cur is not None:
            self.capture = "title"
        elif tag == "a" and self.cur is not None:
            href = a.get("href") or ""
            if "config/series/" in href:
                self.cur["series"] = href

    def handle_data(self, data):
        if self.capture == "month":
            self.cur_month += data
        elif self.capture == "title" and self.cur is not None:
            self.cur["title"] += data

    def handle_endtag(self, tag):
        if tag == "dt" and self.capture == "month":
            self.capture = None
        elif tag == "dd" and self.cur is not None:
            if self.months:
                self.months[-1][1].append(self.cur)
            self.cur = None
        elif tag == "span" and self.capture == "title":
            self.capture = None


def fetch(session, data_dir=None):
    """抓取汽车之家上市日历，返回 (cars, status)。"""
    now = datetime.datetime.now().astimezone().isoformat(timespec="seconds")
    status = {"id": SOURCE_ID, "name": SOURCE_NAME, "url": URL,
              "fetched_at": now, "ok": False, "count": 0, "error": None}
    cars = []
    skipped = 0
    try:
        html_text = session.get_text(URL, encoding="gb2312")
        if not html_text:
            raise RuntimeError("页面抓取失败")
        p = _NewBrandParser()
        p.feed(html_text)
        # 修复 dt 后紧跟空 months 的情况
        groups = [(m, items) for m, items in p.months if m and items]
        if not groups:
            raise RuntimeError("页面解析结果为空（结构可能变化）")
        # 页面月份按时间倒序排列，取最近 RECENT_MONTHS 个月
        for month_text, entries in groups[:RECENT_MONTHS]:
            for ent in entries:
                parsed = parse_title(ent["title"], month_text)
                if not parsed["type"] or not parsed["model"]:
                    skipped += 1
                    continue
                car = _build_car(parsed, ent, now)
                if car:
                    cars.append(car)
        log.info("autohome 解析 %d 条，跳过 %d 条（无事件词或无车名）",
                 len(cars), skipped)
    except Exception as exc:
        log.error("autohome 来源失败: %s", exc)
        status["error"] = str(exc)[:300]
    status["count"] = len(cars)
    status["ok"] = status["error"] is None
    return cars, status


def _build_car(parsed, ent, fetched_at):
    brand = parsed["brand"] or ""
    model = parsed["model"]
    date = parsed["date"]
    etype = parsed["type"]
    article_url = (ent["href"] or "").split("#")[0]
    if article_url.startswith("http://"):
        article_url = "https://" + article_url[len("http://"):]
    image = (ent["img"] or "").replace("200x0_", "640x0_")
    series_url = ent.get("series")
    if series_url and series_url.startswith("//"):
        series_url = "https:" + series_url
    if series_url:
        series_url = series_url.split("#")[0]

    today = datetime.date.today()
    if date:
        confirmed = not parsed.get("approx")
        if parsed.get("approx"):
            note = "标题仅写'%s'，日期为估算" % parsed["date_text"]
        else:
            d = datetime.date.fromisoformat(date)
            note = ("上市日期来自汽车之家标题，为计划日期" if d > today
                    else "上市日期来自汽车之家标题")
        date_text = "%s · %s" % (parsed["month"], parsed["date_text"])
    else:
        confirmed = False
        if etype in ("listed", "presale", "on_sale"):
            note = "已在%s内%s，具体日期标题未标注" % (
                parsed["month"], {"listed": "上市", "presale": "开启预售",
                                  "on_sale": "开售"}[etype])
        else:
            note = "日期标题未标注（分组：%s）" % parsed["month"]
        date_text = parsed["month"]

    highlights = []
    for seg in parsed["highlights"]:
        if seg in (parsed["price"], parsed["range"]):
            continue
        if re.fullmatch(r"20\d{2}款|新款|全新|新一代|换代|改款|新", seg):
            continue  # 纯年款/修饰词，不是亮点
        if _RE_PRICE.fullmatch(seg):
            continue  # 与"价格"亮点重复
        highlights.append({"title": seg, "detail": None,
                           "source": SOURCE_ID, "fetched_at": fetched_at})
    if parsed["price"]:
        highlights.insert(0, {"title": "价格", "detail": parsed["price"],
                              "source": SOURCE_ID, "fetched_at": fetched_at})
    if parsed["range"]:
        highlights.insert(0, {"title": "续航", "detail": parsed["range"],
                              "source": SOURCE_ID, "fetched_at": fetched_at})

    timeline = [{
        "type": etype,
        "date": date,
        "date_text": date_text,
        "confirmed": confirmed,
        "source": SOURCE_ID,
        "source_url": article_url,
        "fetched_at": fetched_at,
        "note": note,
    }]
    stage = compute_stage(timeline, today)
    name = "%s %s" % (brand, model) if brand else model
    car = {
        "id": car_id(brand, model),
        "brand": brand or None,
        "model": model,
        "name": name,
        "image_url": image or None,
        "images": [image] if image else [],
        "stage": stage,
        "highlights": highlights,
        "specs": None,
        "timeline": timeline,
        "field_sources": {
            "brand": {"source": SOURCE_ID, "fetched_at": fetched_at},
            "model": {"source": SOURCE_ID, "fetched_at": fetched_at},
            "name": {"source": SOURCE_ID, "fetched_at": fetched_at},
            "image_url": {"source": SOURCE_ID, "fetched_at": fetched_at},
            "highlights": {"source": SOURCE_ID, "fetched_at": fetched_at},
        },
    }
    if series_url:
        car["series_url"] = series_url
    return car
