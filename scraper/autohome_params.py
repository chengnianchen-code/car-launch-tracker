"""汽车之家参数配置来源：车系参数 JSON 接口（web-main/car/param/getParamConf）。

背景：/config/series/{id}.html 的经典页面与 Next.js SPA 都有字体反爬
（参数值用私有字体渲染，HTML 里是空 span），但 SPA 自身取数用的公开接口
`https://www.autohome.com.cn/web-main/car/param/getParamConf?mode=1&site=1&seriesid=ID`
返回**明文 JSON**（实测 2026-10），无需登录/签名，带普通 UA 即可。
参数名（titleid）随车系动力类型变化，因此按"组名+条目名"匹配而非硬编码 id。

规则（详见 SOURCES.md）：
- 取 datalist 中第一个 specstatus==20 的款型（在售/即将销售，API 默认按
  年款新→旧、款型低→高排序）；无 20 取第一个 30；都没有取第一条。
- 值为 "-"/"暂无" 的字段视为查不到，整个字段省略（App 显示"—"）。
- 每个参数记录 {value, source, fetched_at, source_url}，绝不编造。
"""
import datetime
import json
import logging
import os
import re
import time

from normalize import merge_params

log = logging.getLogger("autohome_params")

SOURCE_ID = "autohome_params"
SOURCE_NAME = "汽车之家参数配置"
API = "https://www.autohome.com.cn/web-main/car/param/getParamConf"
CONFIG_PAGE = "https://www.autohome.com.cn/config/series/{sid}.html"
SERIES_RE = re.compile(r"config/series/(\d+)")
# 参数页缓存：避免重复抓（.gitignore 已排除 data/cache/）
CACHE_TTL = datetime.timedelta(days=7)
# 全量抓取时间预算（秒）：超时后跳过低优先级车系（无未来事件且近90天无节点）
BUDGET_SEC = 720
# 合并时"90 天内"的窗口
RECENT_DAYS = 90

# (组名包含, 条目名包含) -> (输出字段, 数值类型)
_FIELD_DEFS = [
    ("基本参数", "能源类型", "energy_detail", "text"),
    ("基本参数", "厂商指导价", "price_text", "text"),
    ("基本参数", "CLTC纯电续航里程", "range_km", "int"),
    ("电池/充电", "CLTC纯电续航里程", "range_km", "int"),
    ("基本参数", "长*宽*高", "lwh", "text"),
    ("车身", "长度(mm)", "length_mm", "int"),
    ("车身", "宽度(mm)", "width_mm", "int"),
    ("车身", "高度(mm)", "height_mm", "int"),
    ("车身", "轴距(mm)", "wheelbase_mm", "int"),
    ("发动机", "排量(L)", "displacement_l", "float"),
    ("发动机", "最大功率(kW)", "engine_kw", "int"),
    ("电动机", "电动机总功率(kW)", "motor_kw", "int"),
    ("电池/充电", "电池能量(kWh)", "battery_kwh", "float"),
]

# 无值占位（原文里的"没有这个参数"）
_NO_VALUE = {"-", "--", "暂无", "无", "", "null"}


def derive_energy(detail):
    """由能源类型原文推导能源三分类（schema v3）。

    - `bev`：纯电动/换电式纯电动（sub_type 不写）；燃料电池归 bev，
      sub_type=fcev 注明；
    - `hybrid`：插电式混合动力（sub_type=phev）/ 增程式（sub_type=erev）；
    - `hybrid`：油电混合 HEV（hev）、轻混（mhev）、插混、增程；
    - `ice`：纯汽油/柴油。
    判断顺序敏感（"插电式混合动力"要优先于"混合动力"）。
    判断不了返回 (None, None)（App 显示"待确认"）。
    """
    d = (detail or "").strip()
    if not d:
        return None, None
    if "非插电" in d or "不插电" in d:
        return "hybrid", "hev"
    if "插电" in d or "phev" in d.lower():
        return "hybrid", "phev"
    if "增程" in d or "erev" in d.lower() or "reev" in d.lower():
        return "hybrid", "erev"
    if "燃料电池" in d or "氢能" in d:
        return "bev", "fcev"
    if "纯电动" in d or "换电" in d:
        return "bev", None
    if "轻混" in d or "48v" in d.lower() or "mhev" in d.lower():
        return "hybrid", "mhev"
    if "混合" in d or "油电" in d or "汽油+电" in d or "hev" in d.lower():
        return "hybrid", "hev"
    if "汽油" in d or "柴油" in d:
        return "ice", None
    return None, None


def migrate_energy_v3(params):
    """schema v2 → v3：energy_type 旧值 "nev" 按 sub_type/energy_detail 迁移。

    - sub_type phev/reev → hybrid；fcev → bev（sub_type=fcev 保留）；
      bev → bev（纯电动 sub_type 不写，去掉冗余 sub_type）；
    - 无 sub_type 时按 energy_detail 原文重新推导；
    - 推导不出 → 删掉整个 energy_type（等价"判断不了"，App 显示待确认）。
    新值规范化，并把旧 ice/hev 和 energy_detail 中的混动迁为 hybrid。
    """
    if not isinstance(params, dict):
        return params
    rec = params.get("energy_type")
    if not isinstance(rec, dict):
        return params
    out = dict(params)
    new = dict(rec)
    st = rec.get("sub_type")
    detail = ((params.get("energy_detail") or {}).get("value") or "")
    dlow = detail.lower()
    if rec.get("value") == "ice" and st == "hev":
        new["value"] = "hybrid"
    elif any(x in dlow for x in ("混合", "混动", "轻混", "hev", "48v", "mhev")):
        etype, sub = derive_energy(detail)
        if etype == "hybrid":
            new["value"] = etype
            new["sub_type"] = sub
    elif rec.get("value") != "nev":
        return params
    elif st in ("phev", "reev"):
        new["value"] = "hybrid"
    elif st == "fcev":
        new["value"] = "bev"
    elif st == "bev":
        new["value"] = "bev"
        del new["sub_type"]
    else:
        detail = ((params.get("energy_detail") or {}).get("value") or "")
        etype, sub = derive_energy(detail)
        if not etype:
            out.pop("energy_type", None)
            return out
        new["value"] = etype
        if sub:
            new["sub_type"] = sub
        elif "sub_type" in new:
            del new["sub_type"]
    out["energy_type"] = new
    return out


def normalize_energy_v3(params):
    """能源三分类规范化：旧值 nev 迁移 + 去掉 bev 上冗余的 sub_type=bev。

    （早期迁移版本会把 nev/bev 迁成 bev + sub_type=bev；"同值保留旧记录"的
    合并规则会让它一直留存，因此每次运行前统一规范一次。）
    """
    out = migrate_energy_v3(params)
    rec = (out or {}).get("energy_type")
    if (isinstance(rec, dict) and rec.get("value") == "bev"
            and rec.get("sub_type") == "bev"):
        out = dict(out)
        new = dict(rec)
        del new["sub_type"]
        out["energy_type"] = new
    return out


def _clean_text(value):
    t = (value or "").strip()
    if t in _NO_VALUE:
        return None
    return t or None


def _to_number(value, kind):
    """"-"/"暂无" 之类返回 None；数字从原文里提取（容忍单位/空格）。"""
    t = _clean_text(value)
    if t is None:
        return None
    m = re.search(r"\d+(?:\.\d+)?", t.replace("，", ""))
    if not m:
        return None
    v = float(m.group(0))
    return int(v) if kind == "int" else v


def _lwh_to_dims(lwh):
    """'3000*1510*1630' -> (3000, 1510, 1630)；解析不出返回 (None, None, None)。"""
    t = _clean_text(lwh)
    if not t:
        return None, None, None
    parts = [p for p in re.split(r"[*×xX]", t) if p.strip()]
    if len(parts) != 3:
        return None, None, None
    nums = [_to_number(p, "int") for p in parts]
    if any(v is None for v in nums):
        return None, None, None
    return nums[0], nums[1], nums[2]


def parse_paramconf(result):
    """从 getParamConf 返回的 result 解析结构化参数。

    返回 dict（字段 -> 清洗后的值）或 None（无款型数据）。
    含 "spec_name"（选用的款型名，便于溯源）。
    """
    if not isinstance(result, dict):
        return None
    names = {}
    for g in result.get("titlelist") or []:
        gname = g.get("itemtype") or ""
        for it in g.get("items") or []:
            if it.get("titleid") is not None:
                names[it["titleid"]] = (gname, it.get("itemname") or "")
    specs = result.get("datalist") or []
    if not specs:
        return None
    # 第一个在售款型；没有就第一个 30；再没有就第一条
    spec = next((e for e in specs if e.get("specstatus") == 20), None)
    if spec is None:
        spec = next((e for e in specs if e.get("specstatus") == 30), None)
    if spec is None:
        spec = specs[0]
    vals = {pc.get("titleid"): pc for pc in spec.get("paramconflist") or []}
    out = {"spec_name": spec.get("specname")}
    for gname, iname, field, kind in _FIELD_DEFS:
        tid = next((t for t, (g, i) in names.items()
                    if iname in i and gname in g), None)
        if tid is None:
            continue
        pc = vals.get(tid)
        if not pc:
            continue
        if kind == "text":
            v = _clean_text(pc.get("itemname"))
        else:
            v = _to_number(pc.get("itemname"), kind)
        if v is not None:
            out[field] = v
    return out


def build_params(parsed, fetched_at, source_url):
    """把 parse_paramconf 的结果组装成 Car.params。

    拿不到的字段整体省略；每个参数带 {value, source, fetched_at, source_url}。
    """
    if not parsed:
        return {}
    params = {}

    def add(field, value, **extra):
        rec = {"value": value, "source": SOURCE_ID,
               "fetched_at": fetched_at, "source_url": source_url}
        rec.update(extra)
        params[field] = rec

    detail = parsed.get("energy_detail")
    etype, sub = derive_energy(detail)
    if etype:
        add("energy_type", etype, sub_type=sub) if sub else add(
            "energy_type", etype)
    if detail:
        add("energy_detail", detail)
    if parsed.get("price_text"):
        add("price_text", parsed["price_text"])
    if parsed.get("range_km") is not None:
        add("range_km", parsed["range_km"])
    for field in ("length_mm", "width_mm", "height_mm", "wheelbase_mm"):
        if parsed.get(field) is not None:
            add(field, parsed[field])
    if parsed.get("lwh"):
        l, w, h = _lwh_to_dims(parsed["lwh"])
        # 车身组有独立长度/宽度/高度时优先，长*宽*高只做兜底
        for dim, field in ((l, "length_mm"), (w, "width_mm"), (h, "height_mm")):
            if dim is not None and field not in params:
                add(field, dim)
    for field in ("battery_kwh", "motor_kw", "displacement_l", "engine_kw"):
        if parsed.get(field) is not None:
            add(field, parsed[field])
    return params


def _read_cache(cache_path, now):
    """读参数页缓存；新鲜（CACHE_TTL 内）返回 (result, fetched_at)，否则 None。"""
    try:
        with open(cache_path, encoding="utf-8") as f:
            data = json.load(f)
        fetched = datetime.datetime.fromisoformat(data["fetched_at"])
        if now - fetched < CACHE_TTL and data.get("result"):
            return data["result"], data["fetched_at"]
    except (OSError, ValueError, KeyError):
        pass
    return None


def _write_cache(cache_path, fetched_at, result):
    tmp = cache_path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump({"fetched_at": fetched_at, "result": result}, f,
                  ensure_ascii=False)
    os.replace(tmp, cache_path)


def fetch_series(session, cache_dir, seriesid, now=None):
    """取一个车系的参数 result（带缓存）。

    返回 (result, fetched_at, from_cache)；失败返回 (None, None, False)。
    """
    now = now or datetime.datetime.now().astimezone()
    cache_path = os.path.join(cache_dir, "autohome_params_%s.json" % seriesid)
    cached = _read_cache(cache_path, now)
    if cached:
        return cached[0], cached[1], True
    resp = session.get_json(API, params={"mode": 1, "site": 1,
                                         "seriesid": seriesid})
    if not resp or resp.get("returncode") != 0:
        log.warning("参数接口失败 seriesid=%s: %s", seriesid,
                    (resp or {}).get("message", "no response"))
        return None, None, False
    result = resp.get("result")
    if not result or not result.get("datalist"):
        log.info("车系 %s 无款型数据（datalist 为空）", seriesid)
        return None, None, False
    fetched_at = now.isoformat(timespec="seconds")
    _write_cache(cache_path, fetched_at, result)
    return result, fetched_at, False


def _has_future_event(car):
    return bool((car.get("next_event") or {}).get("date"))


def _has_recent_node(car, today):
    """近 90 天内有已发生节点 -> True。"""
    cutoff = today - datetime.timedelta(days=RECENT_DAYS)
    for e in car.get("timeline") or []:
        d = e.get("date")
        if not d:
            continue
        try:
            dt = datetime.date.fromisoformat(d[:10])
        except ValueError:
            continue
        if cutoff <= dt <= today:
            return True
    return False


def enrich(session, data_dir, cars, old_params=None):
    """给 cars 补充 params（汽车之家参数配置 + 上一次运行的旧值合并）。

    合并规则：旧值/已有值先垫底，新抓到的非空值覆盖并更新 fetched_at；
    空值永不覆盖（见 normalize.merge_params）。返回 (status, stats)。
    """
    now = datetime.datetime.now().astimezone()
    status = {"id": SOURCE_ID, "name": SOURCE_NAME, "url": API,
              "fetched_at": now.isoformat(timespec="seconds"),
              "ok": False, "count": 0, "error": None}
    cache_dir = os.path.join(data_dir, "cache")
    os.makedirs(cache_dir, exist_ok=True)

    # 先把上一次运行的 params 合并进来（所有车，含没车系链接的）
    for car in cars:
        base = merge_params((old_params or {}).get(car.get("id")),
                            car.get("params"))
        if base:
            car["params"] = base

    # 车系 id -> [cars]（同一车系只抓一次）
    series = {}
    for car in cars:
        m = SERIES_RE.search(car.get("series_url") or "")
        if m:
            series.setdefault(m.group(1), []).append(car)

    today = datetime.date.today()

    def priority(sid):
        """0=有未来事件（App 日历用）；1=近 90 天有节点；2=其余。"""
        if any(_has_future_event(c) for c in series[sid]):
            return 0
        if any(_has_recent_node(c, today) for c in series[sid]):
            return 1
        return 2

    ordered = sorted(series, key=priority)
    budget = time.monotonic() + BUDGET_SEC
    filled = failed = skipped = cached = 0
    for i, sid in enumerate(ordered):
        if time.monotonic() > budget and priority(sid) > 0:
            skipped += len(ordered) - i
            log.info("超出时间预算，跳过剩余 %d 个低优先级车系", skipped)
            break
        try:
            result, fetched_at, from_cache = fetch_series(
                session, cache_dir, sid, now)
            if not result:
                failed += 1
                continue
            if from_cache:
                cached += 1
            parsed = parse_paramconf(result)
            params = build_params(parsed, fetched_at,
                                  CONFIG_PAGE.format(sid=sid))
            if not params:
                failed += 1
                continue
            for car in series[sid]:
                car["params"] = merge_params(car.get("params"), params)
            filled += 1
        except Exception as exc:  # 单车失败不影响整体
            failed += 1
            log.warning("车系 %s 参数抓取失败: %s", sid, exc)

    status["count"] = filled
    status["ok"] = True
    log.info("参数抓取：成功 %d（含缓存 %d），失败 %d，跳过 %d，总车系 %d",
             filled, cached, failed, skipped, len(series))
    return status, compute_stats(cars)


# 统计用：params 里出现的字段名（不在列表里的忽略）
_STAT_FIELDS = ["energy_type", "energy_detail", "length_mm", "width_mm",
                "height_mm", "wheelbase_mm", "battery_kwh", "motor_kw",
                "displacement_l", "engine_kw", "price_text", "range_km"]


def compute_stats(cars):
    """参数覆盖率统计（写入 data/logs/ 并打印）。"""
    total = len(cars)
    stages = {}
    energy = {"bev": 0, "hybrid": 0, "ice": 0, "null": 0}
    fields = {f: 0 for f in _STAT_FIELDS}
    with_params = 0
    for car in cars:
        st = str(car.get("stage"))
        stages[st] = stages.get(st, 0) + 1
        params = car.get("params") or {}
        if params:
            with_params += 1
        et = ((params.get("energy_type") or {}).get("value"))
        if et in ("bev", "hybrid", "ice"):
            energy[et] += 1
        else:
            energy["null"] += 1
        for f in _STAT_FIELDS:
            if f in params:
                fields[f] += 1
    return {"total": total, "with_params": with_params,
            "stages": stages, "energy_type": energy, "fields": fields}
