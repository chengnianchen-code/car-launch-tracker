"""工信部 EIDC 型号查询：用正常会话提交前端验证字段读取参数页。"""
import datetime
import html
import json
import logging
import re
import urllib.parse

log = logging.getLogger("miit_eidc")
BASE = "https://service.miit-eidc.org.cn/miitxxgk/gonggao/xxgk/"
LIST_URL = BASE + "doCpQueryByeOne"
DETAIL_URL = BASE + "queryCpData"
INDEX_URL = BASE + "index?querylb=cp"
SOURCE = "miit"
MAX_LOOKUPS = 30
PAUSE_SECONDS = 1.5

_LABELS = {
    "外形尺寸长": ("length_mm",), "外形尺寸宽": ("width_mm",),
    "外形尺寸高": ("height_mm",), "整备质量": ("curb_weight_kg",),
    "排量": ("displacement_l",),
    "外形尺寸（长×宽×高）": ("length_mm", "width_mm", "height_mm"),
    "外形尺寸(长×宽×高)": ("length_mm", "width_mm", "height_mm"),
    "轴距": ("wheelbase_mm",), "发动机排量": ("displacement_l",),
    "发动机最大净功率": ("engine_kw",), "发动机功率": ("engine_kw",),
    "电动机峰值功率": ("motor_kw",), "储能装置总能量": ("battery_kwh",),
    "储能装置能量": ("battery_kwh",), "燃料种类": ("fuel_text",),
}


def _text(value):
    return re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]+>", " ", value or ""))).strip()


def _number(value):
    m = re.search(r"\d+(?:\.\d+)?", value or "")
    return float(m.group()) if m else None


def parse_detail(html_text):
    """解析 EIDC 参数页 HTML，返回字段到原始值的映射。"""
    text = _text(html_text)
    out = {}
    # table 行/定义列表是参数页当前常见结构；兼容字段名和值分置标签。
    cells = [_text(x) for x in re.findall(r"<(?:td|th|dt|dd)\b[^>]*>(.*?)</(?:td|th|dt|dd)>", html_text or "", re.I | re.S)]
    for i, cell in enumerate(cells):
        label = cell.rstrip("：:")
        key = next((k for k in _LABELS if k in label), None)
        if not key or i + 1 >= len(cells):
            continue
        val = cells[i + 1]
        fields = _LABELS[key]
        if len(fields) == 3:
            nums = re.findall(r"\d+(?:\.\d+)?", val)
            if len(nums) >= 3:
                out.update(zip(fields, map(lambda x: int(float(x)), nums[:3])))
        elif fields[0] == "fuel_text":
            out[fields[0]] = val
        else:
            num = _number(val)
            if num is not None:
                if fields[0] == "displacement_l" and num > 20:
                    num = round(num / 1000, 3)
                out[fields[0]] = int(num) if num.is_integer() else num
    # Some pages render dimensions inline in a single label/value cell.
    for label, value in zip(cells, cells[1:]):
        if "外形尺寸" in label:
            nums = re.findall(r"\d+(?:\.\d+)?", value)
            if len(nums) >= 3:
                out.update(dict(zip(("length_mm", "width_mm", "height_mm"), map(lambda x: int(float(x)), nums[:3]))))
    return out


def _cp_list(payload):
    if isinstance(payload, dict):
        for key in ("cpList", "data", "result"):
            value = payload.get(key)
            if isinstance(value, list):
                return value
            if isinstance(value, dict):
                found = _cp_list(value)
                if found:
                    return found
    return []


def fetch_model(session, model, fetched_at=None, captcha_token=None):
    """查询一型号。失败返回 (None, reason)，不重试验证/WAF失败。"""
    headers = {"Origin": "https://service.miit-eidc.org.cn", "Referer": INDEX_URL,
               "X-Requested-With": "XMLHttpRequest"}
    # 先访问查询入口，建立正常 Cookie 会话。
    index = session.get(INDEX_URL)
    if index is None:
        return None, "入口页请求失败（HTTP/网络错误）"
    payload = session.post(LIST_URL, data={"querylb": "cp", "querydata": model,
                            "pageSize": "10", "pageNum": "1"}, headers=headers)
    if payload is None:
        return None, "型号列表请求失败（HTTP/网络错误）"
    try:
        rows = _cp_list(payload.json())
    except (ValueError, AttributeError):
        return None, "型号列表响应不是 JSON"
    row = next((r for r in rows if str(r.get("clxh", "")).strip() == model), rows[0] if rows else None)
    if not row:
        return None, "型号列表无匹配记录"
    params = {k: row.get(k, "") for k in ("dataTag", "gid", "pc")}
    # 参数页前有网易易盾滑块。只接受真人在浏览器里完成滑块后得到的 token；
    # 不再自己生成随机 token 冒充验证结果（那等于绕过验证码，项目禁止）。
    if not captcha_token:
        return None, "参数页需要滑块验证，未提供真人验证 token，跳过（不伪造验证）"
    params["NECaptchaValidate"] = captcha_token
    detail = session.post(DETAIL_URL, data=params, headers=headers)
    if detail is None:
        return None, "参数页 POST 失败（HTTP/网络错误或验证未通过）"
    body = detail.text
    if "访问行为验证" in body and "外形尺寸" not in body:
        return None, "参数页仍返回访问行为验证页"
    parsed = parse_detail(body)
    if not parsed:
        return None, "参数页未解析到参数"
    now = fetched_at or datetime.datetime.now().astimezone().isoformat(timespec="seconds")
    url = DETAIL_URL + "?" + urllib.parse.urlencode({k: row.get(k, "") for k in ("dataTag", "gid", "pc")})
    out = {k: {"value": v, "source": SOURCE, "fetched_at": now, "source_url": url}
           for k, v in parsed.items()}
    pic = re.search(r"(?:src|href)=[\"']([^\"']*getPic\?[^\"']+)", body, re.I)
    if pic:
        photo_url = urllib.parse.urljoin(BASE, html.unescape(pic.group(1)))
        image = session.get(photo_url, headers=headers)
        if image is not None and (image.headers.get("Content-Type", "").lower().startswith("image/")
                                  or image.content[:3] == b"\xff\xd8\xff"
                                  or image.content.startswith(b"\x89PNG")):
            out["_photo_url"] = photo_url
        else:
            out["_photo_error"] = "getPic 未返回图片（HTTP/会话限制）；仅记录参数"
    else:
        out["_photo_error"] = "参数页没有识别到 getPic 地址"
    return out, None


def enrich(session, cars, fetched_at=None, limit=MAX_LOOKUPS, captcha_token=None):
    """最近批次优先少量补参；已有非空字段不覆盖。

    没有真人滑块 token 时不发任何请求（参数页需验证，不伪造）。
    """
    if not captcha_token:
        return {"attempted": 0, "succeeded": 0, "failed": 0, "fields": 0,
                "photos": 0, "photo_failures": 0, "skipped": True,
                "errors": ["参数页需要滑块验证；未提供真人验证 token，本次不查询"]}
    eligible = sorted((c for c in cars if c.get("miit")),
                      key=lambda c: (-(c["miit"].get("batch") or 0), c.get("model") or ""))
    count = attempted = failed = succeeded = photos = photo_failures = 0
    errors = []
    for car in eligible[:limit]:
        attempted += 1
        result, err = fetch_model(session, car.get("model") or "", fetched_at, captcha_token)
        if err:
            failed += 1
            errors.append("%s: %s" % (car.get("model"), err))
            continue
        succeeded += 1
        params = car.setdefault("params", {})
        photo = result.pop("_photo_url", None)
        photo_error = result.pop("_photo_error", None)
        for key, value in result.items():
            cur = params.get(key)
            if not cur or cur.get("value") in (None, "", "-", "暂无"):
                params[key] = value
                count += 1
        if photo and not (car.get("miit") or {}).get("photo_url"):
            car["miit"]["photo_url"] = photo
            photos += 1
        elif photo_error:
            photo_failures += 1
            errors.append("%s 照片: %s" % (car.get("model"), photo_error))
    return {"attempted": attempted, "succeeded": succeeded, "failed": failed, "fields": count,
            "photos": photos, "photo_failures": photo_failures,
            "errors": errors[:10]}
