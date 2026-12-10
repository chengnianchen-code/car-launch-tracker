"""品牌/车型名归一化、车条目合并与阶段计算。"""
import calendar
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


def _as_date(d):
    if isinstance(d, datetime.date):
        return d
    if isinstance(d, str):
        try:
            return datetime.date.fromisoformat(d[:10])
        except ValueError:
            return None
    return None


_RE_MONTH_FULL = re.compile(r"(20\d{2})年(\d{1,2})月")
_RE_MONTH_BARE = re.compile(r"(?<!\d)(\d{1,2})月(?!\d)")


def month_of_text_passed(date_text, today):
    """date=null 的节点：date_text 里的"年月"是否已完全过去（月末 < 今天）。

    - "2026年9月"/"将于9月上市" → 该月已过 → 视为已发生，不再作为未来节点
      （阶段修正，见 SCHEMA.md）；
    - 年缺失时按 今天所在年 推断，但"明年/去年"与无未来意图的补正：
      今天1月、文本"12月上市"（完成态）→ 去年 12 月；
      今天10月、文本"将于11月上市" → 今年 11 月（还没到，不算已过去）；
    - 无法解析出月份 → False。
    """
    t = date_text or ""
    m = _RE_MONTH_FULL.search(t)
    if m:
        year, month = int(m.group(1)), int(m.group(2))
    else:
        m = _RE_MONTH_BARE.search(t)
        if not m:
            return False
        month = int(m.group(1))
        pre = t[:m.start()]
        year = today.year
        if "明年" in pre:
            year += 1
        elif "去年" in pre:
            year -= 1
        elif month > today.month and not re.search(r"将于|有望", t):
            # 完成态且月份比今天晚 → 去年（如今天1月、文本"12月上市"）
            year -= 1
    last = calendar.monthrange(year, month)[1]
    return datetime.date(year, month, last) < today


def _is_future(e, today):
    """节点是否为未来事件。

    - date > 今天 → 未来；
    - date=null 且 date_text 能解析出"年月"且该月已完全过去（月末 < 今天）
      → 已发生（如"将于9月上市"到了10月31日）；
    - date=null 且 date_text 含"将于/有望"（如"将于11月上市"）→ 未来；
    - date=null 且无"将于/有望"（如"XX上市"，完成态表述）→ 已发生。
    """
    d = _as_date(e.get("date"))
    if d is not None:
        return d > today
    if month_of_text_passed(e.get("date_text"), today):
        return False
    return bool(re.search(r"将于|有望", e.get("date_text") or ""))


# 全部节点都未发生时，stage 取"最早未来节点类型的前一合理状态"
PRE_STAGE = {
    "on_sale": "listed",          # 开售/交付前：已上市
    "listed": "teaser",           # 将于X日上市：预热中
    "presale": "launch_event",    # 即将预售：发布会前后
    "launch_event": "teaser",     # 即将发布：预热中
    "teaser": "official_images",  # 即将预热：官图阶段
    "official_images": "miit",    # 即将发布官图：工信部申报阶段
}


def compute_stage(timeline, today=None):
    """按时间线推导当前阶段。

    规则（详见 SCHEMA.md）：
    - 已发生节点（date <= 今天，或 date=null 且 date_text 不含"将于"）
      取其中流程最靠后的类型；
    - 若全部节点都在未来/未发生，取最早未来节点类型的前一合理状态
      （PRE_STAGE 表，如只有"将于X日上市"→ teaser 预热中）。
    """
    today = today or datetime.date.today()
    achieved = [e for e in timeline or []
                if e.get("type") in STAGE_RANK and not _is_future(e, today)]
    if achieved:
        return max(achieved, key=lambda e: STAGE_RANK[e["type"]])["type"]
    future = [e for e in timeline or []
              if e.get("type") in STAGE_RANK and _is_future(e, today)]
    if not future:
        return None
    future.sort(key=lambda e: (_as_date(e.get("date")) is None,
                               _as_date(e.get("date")) or datetime.date.max))
    return PRE_STAGE.get(future[0]["type"], "teaser")


def next_event(timeline, today=None):
    """最近的未来节点，输出 {type, date, confirmed}；没有则 None。

    date=null 的未来节点（如"将于11月上市"）排在所有有日期节点之后。
    """
    today = today or datetime.date.today()
    future = [e for e in timeline or [] if _is_future(e, today)]
    if not future:
        return None
    future.sort(key=lambda e: (_as_date(e.get("date")) is None,
                               _as_date(e.get("date")) or datetime.date.max))
    e = future[0]
    return {"type": e.get("type"), "date": e.get("date"),
            "confirmed": bool(e.get("confirmed"))}


def _dedupe(items, keyfn):
    seen = set()
    out = []
    for it in items:
        k = keyfn(it)
        if k not in seen:
            seen.add(k)
            out.append(it)
    return out


def merge_params(old_params, new_params):
    """合并两版 params（跨来源/跨次抓取）。

    规则（见 SCHEMA.md）：
    - 新值为空（None/""/"-"/"暂无"）时不覆盖已有值；
    - 新值非空且与已有值不同才更新（fetched_at 随之更新）；
    - 新值非空且与已有值相同则保持原样（不刷新 fetched_at）。
    """
    merged = dict(old_params or {})
    for field, info in (new_params or {}).items():
        if not isinstance(info, dict):
            continue
        v = info.get("value")
        if v is None or v in ("", "-", "暂无"):
            continue
        cur = merged.get(field)
        if cur and cur.get("value") == v:
            continue
        merged[field] = dict(info)
    return merged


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
    for c in result:
        c["stage"] = compute_stage(c.get("timeline"), today)
        c["next_event"] = next_event(c.get("timeline"), today)

    def sort_key(c):
        nx = c.get("next_event")
        if nx and nx.get("date"):
            return (0, nx["date"])
        if nx:
            return (0, datetime.date.max.isoformat())
        dates = [d for e in c.get("timeline") or []
                 if (d := _as_date(e.get("date"))) is not None]
        if dates:
            return (1, -max(dates).toordinal())
        return (2, 0)

    result.sort(key=sort_key)
    return result


def _merge_into(dst, src, today):
    dst["timeline"] = _dedupe(
        (dst.get("timeline") or []) + (src.get("timeline") or []),
        keyfn=lambda e: (e.get("type"), e.get("date"),
                         e.get("date_text") or "", e.get("note") or "",
                         e.get("event_kind") or "", e.get("source")),
    )
    dated = {}
    unique = []
    for event in dst["timeline"]:
        key = (event.get("type"), event.get("date"), event.get("event_kind"))
        prior = dated.get(key)
        if prior and event.get("date") and prior.get("source") != event.get("source"):
            if (prior.get("source") == "xchuxing" and " · " in (prior.get("title") or "")
                    and event.get("source") == "autohome_upcoming" and event.get("title")):
                # 标题链接和来源随报道一起切换，原来的报道保留在 also_reported 中。
                original = dict(prior)
                prior.update(event)
                event = original
            provenance = {k: event.get(k) for k in ("source", "source_url", "fetched_at")}
            if provenance not in prior.setdefault("also_reported", []):
                prior["also_reported"].append(provenance)
        else:
            unique.append(event)
            dated[key] = event
    dst["timeline"] = unique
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
        if src.get("image_source"):
            dst["image_source"] = src["image_source"]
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
    # miit：保留批次号更大（更新）的一条
    if src.get("miit") and (
            not dst.get("miit")
            or (src["miit"].get("batch") or 0) > (dst["miit"].get("batch") or 0)):
        dst["miit"] = src["miit"]
    # params：跨来源合并（空值不覆盖，非空新值覆盖）
    if src.get("params"):
        dst["params"] = merge_params(dst.get("params"), src["params"])
    # field_sources：保留 fetched_at 最新的一条
    dst_fs = dst.get("field_sources") or {}
    for field, info in (src.get("field_sources") or {}).items():
        cur = dst_fs.get(field)
        if not cur or (info.get("fetched_at") or "") > (cur.get("fetched_at") or ""):
            dst_fs[field] = info
    if dst_fs:
        dst["field_sources"] = dst_fs
    # 合并后统一重算当前阶段与下一事件（merge_cars 里还会再算一次）
    dst["stage"] = compute_stage(dst.get("timeline"), today)
    dst["next_event"] = next_event(dst.get("timeline"), today)
