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

from normalize import car_id, compute_stage, next_event, normalize_name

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

# 事件短语 -> timeline type。一个标题可命中多个事件，每个生成一个时间线节点。
# 顺序敏感：更具体/更长的短语排前面（如"上市发布会"在"发布会"前，"正式上市"在"上市"前）。
_EVENT_ALTERNATION = [
    (r"官图发布|官方图片发布|官图", "official_images"),
    (r"曝光|谍照", "official_images"),
    (r"开启预售|启动预售|预售开启", "presale"),
    (r"开启预订|开启预定|预订开启|预定开启", "presale"),
    (r"开启盲订|正式开启盲订|盲订", "presale"),
    # 裸"预售"也算 presale（如"预售27.58万起"=预售已开启）；"预售价"是价格说法不算
    (r"预售(?!价)", "presale"),
    (r"上市发布会|技术发布会|发布会", "launch_event"),
    (r"技术日|科技日|技术品鉴", "launch_event"),
    # "上市权益价/上市一口价" 是价格说法，不是上市事件
    (r"正式上市|上市(?!权益价|一口价|价)", "listed"),
    (r"价格公布|售价公布|国内售价|新增[^ ，,：:]{0,10}车型", "listed"),
    (r"开启交付|开始交付|开售", "on_sale"),
    (r"全球首发|首发", "launch_event"),
    (r"亮相", "launch_event"),
    (r"发布", "launch_event"),
    (r"将推出|一文看懂|抢先看|预热", "teaser"),
]
# 带日期的形式：将于10月26日上市 / 有望4月28日上市 / 将于10月底上市 …
# "有望/预计"是推测措辞：日期保留但 confirmed=False
_RE_EVENT_WITH_DATE = re.compile(
    r"(将于|有望于|有望)((?:20\d{2}年)?\d{1,2}月(?:\d{1,2}日|底)?)??"
    r"(官图发布|官方图片发布|官图|开启预售|启动预售|预售开启|开启预订|开启预定"
    r"|预订开启|预定开启|开启盲订|正式开启盲订|盲订|预售(?!价)|上市发布会"
    r"|技术发布会|发布会|技术日|科技日|技术品鉴"
    r"|正式上市|上市(?!权益价|一口价|价)|价格公布|售价公布|国内售价|开启交付"
    r"|开始交付|开售|全球首发|首发|亮相|发布|将推出|一文看懂|抢先看|预热)")


def _event_kind(title, etype):
    """宣发节点细分（任务4）：presale_event / tech_event / launch_event_conf。

    依据新闻标题关键词（对完整标题匹配，见 SCHEMA.md）：
    - presale（预售/预订/盲订/预售发布会）→ presale_event；
    - listed（上市）→ launch_event_conf；
    - launch_event 且含"技术发布会/技术日/科技日/技术品鉴" → tech_event，
      含"上市发布会" → launch_event_conf，含"预售发布会" → presale_event；
    - 其余（如纯"发布/亮相/首发"）→ null（不属于三类）。
    """
    t = title or ""
    if etype == "presale":
        return "presale_event"
    if etype == "listed":
        return "launch_event_conf"
    if etype == "launch_event":
        if re.search(r"技术发布会|技术日|科技日|技术品鉴", t):
            return "tech_event"
        if re.search(r"上市发布会", t):
            return "launch_event_conf"
        if re.search(r"预售发布会", t):
            return "presale_event"
    return None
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


# 品牌后面紧跟这些词说明是公司/描述语境（如"岚图汽车7月交付"），不是车名
_BRAND_SKIP_AFTER = re.compile(r"^(汽车|来了|确认|官方|宣布|公布|集团|高管|CEO)")


def _find_brand(title):
    """在标题里找最早的品牌匹配；返回 (brand, start)。

    若品牌后紧跟"汽车/来了/确认"等词（如"岚图汽车7月交付…岚图追光S上市"），
    跳过该匹配，找下一个（即真正的车名品牌）。
    """
    best = None
    for m in _BRAND_RE.finditer(title):
        if best is None:
            best = m
        after = title[m.end():m.end() + 2]
        if _BRAND_SKIP_AFTER.match(after):
            continue
        return m.group(0), m.start()
    if best is None:
        return None, None
    return best.group(0), best.start()


def _split_segments(text):
    """把标题片段切成亮点小段（丢弃单字符噪音如"！"）。"""
    parts = re.split(r"[\s/，,、；;|！]", text or "")
    return [p.strip(" ：:。．·") for p in parts
            if len(p.strip(" ：:。．·")) >= 2]


def _event_type(text):
    for pat, typ in _EVENT_ALTERNATION:
        if re.search(pat, text):
            return typ
    return None


def _parse_event_date(part, month_text):
    """解析事件携带的日期部分（"10月26日"/"10月底"/"11月"/None）。

    返回 (date, has_day)。date 为 "YYYY-MM-DD" 或 None；has_day 表示
    有完整到"日"的日期（月底估算、只有月份时都为 False）。
    """
    gm = _RE_MONTH.search(month_text or "")
    year = int(gm.group(1)) if gm else None
    if not part:
        return None, False
    dm = _RE_DATE.search(part)
    if dm:
        if dm.group(1):
            year = int(dm.group(1))
        if year:
            return "%04d-%02d-%02d" % (year, int(dm.group(2)),
                                       int(dm.group(3))), True
        return None, False
    mm = re.search(r"(\d{1,2})月底", part)
    if mm and year:
        import calendar
        last = calendar.monthrange(year, int(mm.group(1)))[1]
        return "%04d-%02d-%02d" % (year, int(mm.group(1)), last), False
    return None, False  # 只有月份（如"将于11月上市"）：date 留空


def parse_title(title, month_text):
    """解析一条上市日历标题。

    返回 dict：brand/model/name_region/events/highlights/price/range/month。
    events 为该标题产生的全部时间线节点信息，每个含：
      type / date / confirmed / date_text（原文）/ future_text（是否含"将于"）。
    事件可能位于车名之后（常见），也可能位于标题开头（车名在事件后），
    两种布局都处理。
    """
    t = (title or "").strip()
    # 1. 找出所有事件匹配（每个事件生成一个时间线节点）
    nodes = []
    spans = []  # 已占用的字符区间（带日期事件）
    for m in _RE_EVENT_WITH_DATE.finditer(t):
        uncertain = m.group(1) == "有望" or m.group(1) == "有望于"
        date, has_day = _parse_event_date(m.group(2), month_text)
        confirmed = has_day and not uncertain
        nodes.append({
            "type": _event_type(m.group(3)),
            "date": date,
            "confirmed": confirmed,
            "date_text": m.group(0),
            "future_text": True,
            "start": m.start(),
            "end": m.end(),
            "has_day": has_day,
            "approx": bool(m.group(2)) and not has_day,
            "text": m.group(0),
        })
        spans.append((m.start(), m.end()))
    for m in _RE_EVENT_ANY.finditer(t):
        # 与带日期事件重叠的跳过（同一处文字）
        if any(s <= m.start() < e for s, e in spans):
            continue
        nodes.append({
            "type": _event_type(m.group(0)),
            "date": None,
            "confirmed": False,
            "date_text": m.group(0),
            "future_text": False,
            "start": m.start(),
            "end": m.end(),
            "has_day": False,
            "approx": False,
            "text": m.group(0),
        })
    if not nodes:
        return {"brand": None, "model": None, "name_region": t,
                "events": [], "highlights": [], "price": None,
                "range": None, "month": month_text}
    # 主事件（用于车名定位）：完整日期 > 模糊日期 > 无日期；同级取最靠后的
    primary = max(nodes, key=lambda e: ((2 if e["has_day"] else
                                         1 if e["approx"] else 0), e["start"]))
    estart, eend, event = primary["start"], primary["end"], primary["text"]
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

    # 3. 价格/续航结构化提取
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
    # 4. 亮点：车名前 + 事件后的片段；只保留卖点——
    #    事件词、与价格/续航结构化亮点重复的片段不进亮点
    highlights = []
    for seg in _split_segments(before) + _split_segments(tail):
        if seg in (price, rng):
            continue
        if re.fullmatch(r"20\d{2}款|新款|全新|新一代|换代|改款|新", seg):
            continue
        if _RE_PRICE.fullmatch(seg):
            continue
        if re.search(r"续航.{0,4}\d", seg):
            continue
        if _RE_EVENT_ANY.search(seg):
            continue
        highlights.append(seg)
    events = []
    for nd in nodes:
        events.append({k: nd[k] for k in
                       ("type", "date", "confirmed", "date_text",
                        "future_text")}
                      | {"kind": _event_kind(t, nd["type"])})
    return {
        "brand": brand, "model": model, "name_region": name_region,
        "events": events, "highlights": highlights[:8], "price": price,
        "range": rng, "month": month_text,
    }


# 车名区域内的截断点：次要事件词 + 预告类短语 + 描述性尾巴
_RE_INNER_CUT = re.compile(
    "|".join("(?:%s)" % pat for pat, _ in _EVENT_ALTERNATION)
    + r"|更多预告|预告|新增预售权益|预扣款信息|公众亮相|公众|有望")

# 车名尾部可去掉的描述性成分（循环去掉，如"…预告 预计新车"）
_TAIL_JUNK_LOOP = re.compile(
    r"\s*(?:新版本车型|新版本|更多预告|实车|预告|预计新车|新车"
    r"|全新内饰配色|内饰配色|预扣款信息|公众|新增车型)$")


def _clean_model(model):
    model = re.sub(r"^(?:20\d{2}款|全新一代|新一代|全新|新款|换代|改款"
                   r"|发布|预告)\s*", "", (model or "").strip())
    for _ in range(4):  # 循环剥离，处理"…预告 预计新车"这类连续尾巴
        new = _TAIL_JUNK_LOOP.sub("", model)
        if new == model:
            break
        model = new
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
        # 跨年时当年页面只有新年月份，需补抓上一年页面凑满最近几个月
        # （如 2027-01 页面只有 2027年01月，上一年 10-12 月在 ?year=2026）
        today = datetime.date.today()
        urls = [URL]
        if today.month <= RECENT_MONTHS:
            urls.append("%s?year=%d" % (URL, today.year - 1))
        groups = []
        for url in urls:
            html_text = session.get_text(url, encoding="gb2312")
            if not html_text:
                raise RuntimeError("页面抓取失败")
            p = _NewBrandParser()
            p.feed(html_text)
            # 修复 dt 后紧跟空 months 的情况
            groups.extend((m, items) for m, items in p.months if m and items)
        if not groups:
            raise RuntimeError("页面解析结果为空（结构可能变化）")
        # 页面月份按时间倒序排列，取最近 RECENT_MONTHS 个月
        for month_text, entries in groups[:RECENT_MONTHS]:
            for ent in entries:
                if is_ambiguous_roundup(ent.get("title"), ent.get("title")):
                    skipped += 1
                    continue
                parsed = parse_title(ent["title"], month_text)
                if not parsed["events"] or not parsed["model"]:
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


_ROUNDUP_TITLE = re.compile(r"(?:大盘点|探馆汇总|抢先看|近\s*\d+\s*款|\d+\s*款.{0,8}盘点)")


def is_ambiguous_roundup(title, model=None):
    """合集/盘点稿不代表一辆明确车型，避免落入待发布列表。"""
    title = title or ""
    model = model or ""
    if _ROUNDUP_TITLE.search(title):
        return True
    if re.search(r"等|多款|近\s*\d+\s*款|汇总|探馆|盘点|抢先看", title) and ("/" in model or re.search(r"[/、，,]", model)):
        return True
    return bool(re.search(r"[/、，,]", model) and re.search(r"等|盤點|盘点|汇总|探馆|抢先看", title))


_EVENT_ACTION = {"listed": "上市", "presale": "预售", "on_sale": "开售",
                 "launch_event": "发布/亮相", "official_images": "官图",
                 "teaser": "预热"}


def _build_car(parsed, ent, fetched_at):
    brand = parsed["brand"] or ""
    model = parsed["model"]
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
    timeline = []
    for nd in parsed["events"]:
        etype = nd["type"]
        date = nd["date"]
        if date and nd["confirmed"]:
            d = datetime.date.fromisoformat(date)
            note = ("日期来自汽车之家标题，为计划日期" if d > today
                    else "日期来自汽车之家标题")
        elif date and "有望" in nd["date_text"]:
            note = "标题写'%s'，日期为推测（confirmed=false）" % nd["date_text"]
        elif date:  # 月底估算
            note = "标题仅写'%s'，日期为估算" % nd["date_text"]
        elif nd["future_text"]:
            note = "标题仅写'%s'，具体日期未定" % nd["date_text"]
        else:
            note = "已在%s内%s，具体日期标题未标注" % (
                parsed["month"], _EVENT_ACTION.get(etype, "发布"))
        timeline.append({
            "type": etype,
            "date": date,
            "date_text": "%s · %s" % (parsed["month"], nd["date_text"]),
            "confirmed": nd["confirmed"],
            "source": SOURCE_ID,
            "source_url": article_url,
            "fetched_at": fetched_at,
            "note": note,
            # 节点细分（任务4）：presale_event/tech_event/launch_event_conf
            "event_kind": nd.get("kind"),
            # 新闻标题原文（出处为真实文章链接 article_url）
            "title": ent["title"],
        })
    # 去重：同一类型同日期同细分只留一条（先按事件在标题中的出现顺序保留）
    seen = set()
    unique_timeline = []
    for e in timeline:
        k = (e["type"], e["date"], e.get("event_kind"))
        if k not in seen:
            seen.add(k)
            unique_timeline.append(e)
    timeline = unique_timeline

    # 亮点：parse_title 已过滤事件词与重复片段，这里只做结构化插入
    highlights = []
    for seg in parsed["highlights"]:
        highlights.append({"title": seg, "detail": None,
                           "source": SOURCE_ID, "fetched_at": fetched_at})
    if parsed["price"]:
        highlights.insert(0, {"title": "价格", "detail": parsed["price"],
                              "source": SOURCE_ID, "fetched_at": fetched_at})
    if parsed["range"]:
        highlights.insert(0, {"title": "续航", "detail": parsed["range"],
                              "source": SOURCE_ID, "fetched_at": fetched_at})

    name = "%s %s" % (brand, model) if brand else model
    car = {
        "id": car_id(brand, model),
        "brand": brand or None,
        "model": model,
        "name": name,
        "image_url": image or None,
        "images": [image] if image else [],
        "stage": compute_stage(timeline, today),
        "next_event": next_event(timeline, today),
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
