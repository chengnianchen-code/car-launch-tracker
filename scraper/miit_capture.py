"""工信部 EIDC 参数页「真人查看后由浏览器提交」的接收与合并（可选补充步骤）。

流程（不绕过任何验证码）：
1. 用户在自己的浏览器（电脑或手机）打开 EIDC 查询页，自己拖滑块，看到某车型参数页；
2. 在参数页点书签「存到新车宣发」，浏览器把当前页面 HTML 和已显示的车辆照片
   以普通表单提交到 Mac 上的数据服务 /miit/capture；
3. 本模块解析这份 HTML（复用 eidc.parse_detail），存到 data/miit_manual/<型号>.json，
   照片存 data/images/miit/<gid>.jpg；之后 merge_into_cars() 合并进 cars.json。
程序本身不向 EIDC 发任何请求。
"""
from contextlib import contextmanager
import fcntl
import base64
import datetime
import html as htmllib
import json
import os
import re
import tempfile

import eidc

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DATA_DIR = os.path.join(ROOT, "data")
MANUAL_DIR = os.path.join(DATA_DIR, "miit_manual")
IMG_DIR = os.path.join(DATA_DIR, "images", "miit")
SOURCE = "miit_eidc_manual"


@contextmanager
def publish_lock():
    with open(os.path.join(DATA_DIR, ".publish.lock"), "a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        yield


def _cells(page):
    return [eidc._text(x) for x in re.findall(
        r"<(?:td|th|dt|dd)\b[^>]*>(.*?)</(?:td|th|dt|dd)>", page or "", re.I | re.S)]


def model_code_of(page):
    cells = _cells(page)
    for i, c in enumerate(cells[:-1]):
        if c.rstrip("：:") in ("产品型号", "车辆型号", "型号"):
            m = re.match(r"[A-Za-z0-9]{3,}", cells[i + 1].strip())
            if m:
                return m.group(0).upper()
    return None


def known_code_in(page, cars_path=None):
    """参数页里没认出「产品型号」标签时，用 cars.json 里已知的工信部型号在页面文字里找（取最长的）。"""
    try:
        with open(cars_path or os.path.join(DATA_DIR, "cars.json"), encoding="utf-8") as f:
            cars = json.load(f).get("cars") or []
    except (OSError, ValueError):
        return None
    text = eidc._text(page).upper()
    hits = [c for car in cars for c in _codes(car) if len(c) >= 5 and c in text]
    return max(hits, key=len) if hits else None


def gid_of(page):
    m = re.search(r"getPic\?[^\"'<>\s]*gid=([A-Za-z0-9]+)", htmllib.unescape(page or ""))
    return m.group(1) if m else None


def atomic_write(path, data, mode="w"):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".tmp_")
    with os.fdopen(fd, "wb" if "b" in mode else "w", **({} if "b" in mode else {"encoding": "utf-8"})) as f:
        f.write(data)
    os.chmod(tmp, 0o644)
    os.replace(tmp, path)


def save_capture(page, img_data_url="", page_url=""):
    """保存一次浏览器提交。返回 (ok, 说明)。"""
    if "访问行为验证" in (page or "") and "外形尺寸" not in (page or ""):
        return False, "提交的是验证页，不是参数页：请先在查询页完成滑块，打开参数页后再点书签。"
    model = model_code_of(page) or known_code_in(page)
    params = eidc.parse_detail(page)
    if not model or not params:
        return False, "没在这页里认出产品型号或参数，请确认是 EIDC 车辆参数页。"
    now = datetime.datetime.now().astimezone().isoformat(timespec="seconds")
    gid = gid_of(page)
    photo = None
    m = re.match(r"data:image/(jpeg|png);base64,(.+)$", img_data_url or "", re.S)
    if m:
        raw = base64.b64decode(m.group(2))
        if raw[:3] == b"\xff\xd8\xff" or raw.startswith(b"\x89PNG"):
            name = "%s.%s" % (gid or model, "jpg" if m.group(1) == "jpeg" else "png")
            atomic_write(os.path.join(IMG_DIR, name), raw, "wb")
            photo = "images/miit/" + name
    rec = {"model": model, "gid": gid, "params": params, "photo_url": photo,
           "captured_at": now, "page_url": page_url or eidc.DETAIL_URL}
    atomic_write(os.path.join(MANUAL_DIR, model + ".json"),
                 json.dumps(rec, ensure_ascii=False, indent=1))
    n = merge_into_cars()
    return True, "已保存 %s：%d 项参数%s；已更新 %d 辆车。" % (
        model, len(params), "，含照片" if photo else "，没拿到照片", n)


def load_captures():
    out = {}
    if not os.path.isdir(MANUAL_DIR):
        return out
    for fn in os.listdir(MANUAL_DIR):
        if fn.endswith(".json"):
            try:
                with open(os.path.join(MANUAL_DIR, fn), encoding="utf-8") as f:
                    rec = json.load(f)
                out[rec["model"].upper()] = rec
            except (OSError, ValueError, KeyError):
                continue
    return out


def _codes(car):
    code = ((car.get("miit") or {}).get("model_code") or "")
    return [c.strip().upper() for c in re.split(r"[、，,/\s]+", code) if c.strip()]


def apply_captures(cars, captures):
    """把真人提交的参数并到 cars（只补空字段，不覆盖别的官方来源）。返回更新车数。"""
    n = 0
    for car in cars:
        recs = [captures[c] for c in _codes(car) if c in captures]
        if not recs:
            continue
        rec = recs[0]
        params = car.setdefault("params", {})
        changed = False
        for k, v in rec["params"].items():
            if k not in params or params[k] in (None, {}):
                params[k] = {"value": v, "source": SOURCE, "fetched_at": rec["captured_at"],
                             "source_url": rec.get("page_url")}
                changed = True
        if rec.get("photo_url") and not (car.get("miit") or {}).get("photo_url"):
            car.setdefault("miit", {})["photo_url"] = rec["photo_url"]
            if not car.get("image_url"):
                car["image_url"] = rec["photo_url"]
                car["images"] = [rec["photo_url"]]
            changed = True
        n += changed
    return n


def merge_into_cars(path=None):
    path = path or os.path.join(DATA_DIR, "cars.json")
    captures = load_captures()
    if not captures or not os.path.isfile(path):
        return 0
    with open(path, encoding="utf-8") as f:
        data = json.load(f)
    n = apply_captures(data.get("cars") or [], captures)
    if n:
        atomic_write(path, json.dumps(data, ensure_ascii=False, indent=2))
    return n


if __name__ == "__main__":
    print("合并真人提交：更新 %d 辆车" % merge_into_cars())
