"""品牌/车型名归一化、车条目合并与阶段计算。"""
import datetime
import re
import unicodedata

# 阶段枚举（按宣发流程先后排序，rank 越大越靠后）
STAGES = ["miit", "official_images", "teaser", "launch_event",
          "presale", "listed", "on_sale"]
STAGE_RANK = {s: i for i, s in enumerate(STAGES)}

# 年款/修饰词（出现在车型名开头时去掉）。
# 注意：不含单独的"新"字，避免误伤"新特"等真实品牌名。
_YEAR_PREFIX = re.compile(
    r"^(?:20\d{2}款|全新一代|新一代|全新|新款|换代|改款)\s*")
# 车型名尾部无意义的修饰（"新版本车型"），注意不要去掉"系列"等真实名称成分
_TAIL_JUNK = re.compile(r"\s*(?:新版本车型|新版本)$")


def normalize_name(s):
    """归一化品牌/车型名：全角转半角、小写、去空格标点、去年款修饰。"""
    if not s:
        return ""
    s = unicodedata.normalize("NFKC", str(s)).lower().strip()
    s = _YEAR_PREFIX.sub("", s)
    s = _TAIL_JUNK.sub("", s)
    # 只保留中日韩文字与字母数字
    s = re.sub(r"[^0-9a-z一-鿿]+", "", s)
    return s


def clean_model(brand, model):
    """去掉车型名开头与品牌重复的部分，再做通用归一化。"""
    m = normalize_name(model)
    b = normalize_name(brand) if brand else ""
    if b and len(m) > len(b) and m.startswith(b):
        m = m[len(b):]
    return m


def car_key(brand, model):
    """合并匹配键：归一化后的 品牌|车型。"""
    return "%s|%s" % (normalize_name(brand), clean_model(brand, model))


def car_id(brand, model):
    """稳定 id：归一化品牌+车型。"""
    return "%s-%s" % (normalize_name(brand), clean_model(brand, model))


def compute_stage(timeline, today=None):
    """按时间线推导当前阶段。

    规则：
    - 已发生事件（日期 <= 今天，或已完成但无确切日期）取其中最靠后的阶段；
    - 未来事件中，"上市/开售"未到来之前视为 launch_event（即将上市），
      其余未来事件按事件本身的类型计。
    """
    today = today or datetime.date.today()

    def _as_date(d):
        if isinstance(d, datetime.date):
            return d
        if isinstance(d, str):
            try:
                return datetime.date.fromisoformat(d[:10])
            except ValueError:
                return None
        return None

    ranks = []
    for e in timeline or []:
        t = e.get("type")
        if t not in STAGE_RANK:
            continue
        d = _as_date(e.get("date"))
        if d and d > today and t in ("listed", "on_sale"):
            ranks.append(STAGE_RANK["launch_event"])
        else:
            ranks.append(STAGE_RANK[t])
    if not ranks:
        return None
    return STAGES[max(ranks)]


def next_event(timeline, today=None):
    """下一个未发生的事件（date 在未来且最小）；没有则返回 None。"""
    today = today or datetime.date.today()
    future = []
    for e in timeline or []:
        d = e.get("date")
        d = datetime.date.fromisoformat(d[:10]) if isinstance(d, str) else d
        if d and d > today:
            future.append((d, e))
    if not future:
        return None
    return min(future, key=lambda de: de[0])[1]


def _dedupe(items, keyfn):
    seen = set()
    out = []
    for it in items:
        k = keyfn(it)
        if k not in seen:
            seen.add(k)
            out.append(it)
    return out


def merge_cars(cars, today=None):
    """按 品牌+车型 归一化键合并同车型的多条记录（跨来源/跨批次）。"""
    today = today or datetime.date.today()
    merged = {}
    for car in cars:
        key = car_key(car.get("brand"), car.get("model"))
        if key in merged:
            _merge_into(merged[key], car, today)
        else:
            merged[key] = dict(car)
    result = list(merged.values())

    def sort_key(c):
        nx = next_event(c.get("timeline") or [], today)
        if nx:
            return (0, nx["date"])
        dates = []
        for e in c.get("timeline") or []:
            d = e.get("date")
            if isinstance(d, str):
                try:
                    d = datetime.date.fromisoformat(d[:10])
                except ValueError:
                    d = None
            if d:
                dates.append(d)
        if dates:
            return (1, -max(dates).toordinal())
        return (2, 0)

    result.sort(key=sort_key)
    return result


def _merge_into(dst, src, today):
    dst["timeline"] = _dedupe(
        (dst.get("timeline") or []) + (src.get("timeline") or []),
        keyfn=lambda e: (e.get("type"), e.get("date"),
                         e.get("date_text") or "", e.get("note") or ""),
    )
    dst["timeline"].sort(key=lambda e: e.get("date") or "1970-01-01")
    dst["highlights"] = _dedupe(
        (dst.get("highlights") or []) + (src.get("highlights") or []),
        keyfn=lambda h: (h.get("title") or "", h.get("detail") or ""),
    )
    dst["images"] = _dedupe(
        (dst.get("images") or []) + (src.get("images") or []),
        keyfn=lambda u: u,
    )
    if not dst.get("image_url") and src.get("image_url"):
        dst["image_url"] = src["image_url"]
    if not dst.get("brand") and src.get("brand"):
        dst["brand"] = src["brand"]
    if not dst.get("model") and src.get("model"):
        dst["model"] = src["model"]
    if not dst.get("name") and src.get("name"):
        dst["name"] = src["name"]
    if not dst.get("specs") and src.get("specs"):
        dst["specs"] = src["specs"]
    if src.get("series_url") and not dst.get("series_url"):
        dst["series_url"] = src["series_url"]
    # field_sources：保留 fetched_at 最新的一条
    dst_fs = dst.get("field_sources") or {}
    for field, info in (src.get("field_sources") or {}).items():
        cur = dst_fs.get(field)
        if not cur or (info.get("fetched_at") or "") > (cur.get("fetched_at") or ""):
            dst_fs[field] = info
    if dst_fs:
        dst["field_sources"] = dst_fs
    # 按规则重算当前阶段
    dst["stage"] = compute_stage(dst.get("timeline"), today)
