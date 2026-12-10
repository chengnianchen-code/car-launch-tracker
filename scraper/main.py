"""抓取主程序：依次运行各来源，合并输出 data/cars.json。

用法：scraper/.venv/bin/python scraper/main.py （或 ./run_scraper.sh）
"""
import datetime
import json
import logging
import os
import sys
import traceback

import autohome
import autohome_params
import autohome_upcoming
import brand_sites
import miit
import miit_catalog
import normalize
import verify
import xchuxing
from http_util import PoliteSession
from normalize import merge_cars

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DATA_DIR = os.path.join(ROOT, "data")
LOG_DIR = os.path.join(DATA_DIR, "logs")
SCHEMA_VERSION = 5


def setup_logging():
    os.makedirs(LOG_DIR, exist_ok=True)
    stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
    logfile = os.path.join(LOG_DIR, "scrape-%s.log" % stamp)
    fmt = "%(asctime)s %(levelname)s [%(name)s] %(message)s"
    logging.basicConfig(level=logging.INFO, format=fmt,
                        handlers=[
                            logging.FileHandler(logfile, encoding="utf-8"),
                            logging.StreamHandler(sys.stdout),
                        ])
    return logfile


def load_old_params():
    """读取上一次的 data/cars.json，返回 {car_id: params}。

    用途：多次抓取间合并参数（旧值保留，新抓到的非空值覆盖）。
    """
    path = os.path.join(DATA_DIR, "cars.json")
    try:
        with open(path, encoding="utf-8") as f:
            old = json.load(f)
        # miit_catalog 字段每次都按公告附件重算，不沿用旧值（避免旧的错配留下来）
        return {c.get("id"): {k: v for k, v in c.get("params").items()
                              if not (isinstance(v, dict) and v.get("source") == "miit_catalog")}
                for c in old.get("cars") or []
                if c.get("params")}
    except (OSError, ValueError):
        return {}


def load_old_miit_photos():
    """只保留 data/ 内确实存在的旧工信部照片地址。"""
    path = os.path.join(DATA_DIR, "cars.json")
    try:
        with open(path, encoding="utf-8") as f:
            old = json.load(f)
        result = {}
        for car in old.get("cars") or []:
            photo = ((car.get("miit") or {}).get("photo_url"))
            if not photo:
                continue
            local = photo if os.path.isabs(photo) else os.path.join(DATA_DIR, photo)
            if os.path.commonpath([os.path.abspath(local), os.path.abspath(DATA_DIR)]) == os.path.abspath(DATA_DIR) and os.path.isfile(local):
                result[car.get("id")] = photo
        return result
    except (OSError, ValueError):
        return {}


def compute_task4_stats(merged, miit_batches):
    """任务4 统计（A 能源三分类 / B 官网链接 / C 工信部批次 / D 发布会细分 /
    E 月份修正）。"""
    total = len(merged)

    # A：能源三分类
    energy = {"bev": 0, "hybrid": 0, "ice": 0, "null": 0}
    for c in merged:
        et = ((c.get("params") or {}).get("energy_type") or {}).get("value")
        energy[et if et in energy else "null"] += 1

    # B：官网链接（已上市车；目前各来源都抓不到官方网址，见 SOURCES.md）
    official = {"model": 0, "brand": 0, "none": 0}
    for c in merged:
        if c.get("stage") not in ("listed", "on_sale"):
            continue
        rec = (c.get("params") or {}).get("official_url") or {}
        if rec.get("value"):
            official[rec["kind"] if rec.get("kind") in ("model", "brand")
                     else "model"] += 1
        else:
            official["none"] += 1

    # C：工信部批次
    miit_cars = [c for c in merged if c.get("miit")]
    miit_stats = {
        "batches": [b.get("batch") for b in miit_batches if b.get("batch")],
        "per_batch": {b.get("batch"): b.get("count", 0) for b in miit_batches},
        "truncated_batches": [b.get("batch") for b in miit_batches
                              if b.get("truncated")],
        "miit_cars": len(miit_cars),
        "with_photo": sum(1 for c in miit_cars
                          if (c.get("miit") or {}).get("photo_url")
                          or c.get("image_url")),
        "with_dims": sum(1 for c in miit_cars
                         if (c.get("params") or {}).get("length_mm")),
        "with_energy": sum(1 for c in miit_cars
                           if (c.get("params") or {}).get("energy_type")),
    }

    # D：发布会细分（待发布车 timeline 节点级统计 + 三类全无覆盖）
    kinds = {"presale_event": 0, "tech_event": 0, "launch_event_conf": 0}
    pending = [c for c in merged if c.get("stage") in
               ("official_images", "teaser", "launch_event", "presale")]
    pending_with_kind = set()
    for c in pending:
        has_kind = False
        for e in c.get("timeline") or []:
            k = e.get("event_kind")
            if k in kinds:
                kinds[k] += 1
                has_kind = True
        if has_kind:
            pending_with_kind.add(c.get("id"))
    d_stats = dict(kinds)
    d_stats["pending_cars"] = len(pending)
    d_stats["pending_without_any_kind"] = len(pending) - len(pending_with_kind)

    # E：月份已过修正（date=null 且月份已过去的节点不再算未来）
    month_fixed = 0
    for c in merged:
        for e in c.get("timeline") or []:
            if e.get("date") is None and normalize.month_of_text_passed(
                    e.get("date_text"), datetime.date.today()):
                if "将于" in (e.get("date_text") or ""):
                    month_fixed += 1
    return {
        "total": total,
        "energy_type": energy,
        "official_url": official,
        "miit": miit_stats,
        "event_kind": d_stats,
        "month_rule_fixed_nodes": month_fixed,
    }


def print_stats(log, stats, task4):
    """打印参数覆盖率统计 + 任务4 统计（并写入 data/logs/）。"""
    total = stats["total"]
    log.info("=== 参数覆盖率统计 ===")
    lines = [
        "总车数: %d（其中 %d 辆有 params）" % (total, stats["with_params"]),
        "各 stage 车数: %s" % json.dumps(stats["stages"], ensure_ascii=False,
                                        sort_keys=True),
        "能源三分类: bev %d / hybrid %d / ice %d / null(待确认) %d" % (
            task4["energy_type"]["bev"], task4["energy_type"]["hybrid"],
            task4["energy_type"]["ice"], task4["energy_type"]["null"]),
    ]
    field_lines = ["参数字段覆盖率:"]
    for field, n in stats["fields"].items():
        pct = ("%.1f%%" % (100.0 * n / total)) if total else "0%"
        field_lines.append("  %s: %d (%s)" % (field, n, pct))
    lines.append("\n".join(field_lines))
    log.info("=== 任务4 统计 ===")
    lines.append("官网链接（已上市车）: 车型页 %d / 品牌官网 %d / 都没有 %d" % (
        task4["official_url"]["model"], task4["official_url"]["brand"],
        task4["official_url"]["none"]))
    lines.append("工信部批次: %s（共 %d 辆条目，白底图 %d，有尺寸 %d，"
                 "有能源类型 %d；超过 40 款截断的批次: %s）" % (
        task4["miit"]["batches"], task4["miit"]["miit_cars"],
        task4["miit"]["with_photo"], task4["miit"]["with_dims"],
        task4["miit"]["with_energy"], task4["miit"]["truncated_batches"]))
    lines.append("发布会细分（待发布车节点数）: 预售 %d / 技术 %d / 上市 %d；"
                 "待发布车 %d 辆，其中三类全无 %d 辆" % (
        task4["event_kind"]["presale_event"],
        task4["event_kind"]["tech_event"],
        task4["event_kind"]["launch_event_conf"],
        task4["event_kind"]["pending_cars"],
        task4["event_kind"]["pending_without_any_kind"]))
    lines.append("月份已过阶段修正: %d 个 date=null 节点不再算未来" % (
        task4["month_rule_fixed_nodes"]))
    for line in lines:
        print(line)
        log.info(line)
    # 写入 data/logs/params_stats-*.json
    stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
    stats_path = os.path.join(LOG_DIR, "params_stats-%s.json" % stamp)
    with open(stats_path, "w", encoding="utf-8") as f:
        json.dump({"generated_at": datetime.datetime.now().astimezone()
                   .isoformat(timespec="seconds"),
                   "stats": stats, "task4": task4},
                  f, ensure_ascii=False, indent=2)
    log.info("统计已写入 %s", stats_path)


def main():
    logfile = setup_logging()
    log = logging.getLogger("main")
    log.info("抓取开始，日志文件: %s", logfile)
    session = PoliteSession()
    old_miit_photos = load_old_miit_photos()
    sources = [miit, xchuxing, autohome, autohome_upcoming]
    statuses = []
    all_cars = []
    miit_batches = []
    for mod in sources:
        try:
            cars, status = mod.fetch(session, DATA_DIR)
        except Exception as exc:  # 单个来源挂了不影响其他来源
            traceback.print_exc()
            now = datetime.datetime.now().astimezone().isoformat(timespec="seconds")
            status = {"id": getattr(mod, "SOURCE_ID", "?"),
                      "name": getattr(mod, "SOURCE_NAME", "?"),
                      "url": getattr(mod, "URL", ""),
                      "fetched_at": now, "ok": False, "count": 0,
                      "error": str(exc)[:300]}
            cars = []
        statuses.append(status)
        if mod is miit and status.get("media_sources"):
            media_stats = status["media_sources"]
            statuses.append({
                "id": "media_sources", "name": "媒体申报文章补充",
                "url": "https://www.xchuxing.com/",
                "fetched_at": status.get("fetched_at"), "ok": True,
                "count": media_stats.get("batch_412_records", 0)
                        + media_stats.get("fields", 0), "error": None})
        all_cars.extend(cars)
        if mod is miit:
            miit_batches = sorted(
                status.get("batches") or [],
                key=lambda batch: batch.get("batch") or 0,
                reverse=True,
            )[:5]
        line = "%s (%s): %s 条%s" % (
            status["name"], status["id"], status["count"],
            "" if status["ok"] else "  [失败: %s]" % status["error"])
        print(line)
        log.info(line)
        # 用工信部商标名补充汽车之家品牌词典（在 autohome 运行前生效）
        if mod is miit and status["ok"]:
            autohome.extra_brands(c["brand"] for c in cars if c.get("brand"))
    merged = merge_cars(all_cars)
    active_batches = {b.get("batch") for b in miit_batches if b.get("batch")}
    merged = [c for c in merged if not c.get("miit") or
              (c.get("miit") or {}).get("batch") in active_batches]
    for car in merged:
        photo = old_miit_photos.get(car.get("id"))
        if photo and car.get("miit") and not (car.get("miit") or {}).get("photo_url"):
            car["miit"]["photo_url"] = photo
    log.info("合并后共 %d 条车型记录", len(merged))

    # 车辆基本参数：读取上一次的 params 做合并（旧 schema v2 的
    # energy_type "nev" 先迁移为三分类），再抓汽车之家参数配置
    old_params = {cid: autohome_params.normalize_energy_v3(p)
                  for cid, p in load_old_params().items()}
    try:
        params_status, stats = autohome_params.enrich(
            session, DATA_DIR, merged, old_params)
    except Exception as exc:  # 参数来源挂了不影响主流程
        traceback.print_exc()
        now = datetime.datetime.now().astimezone().isoformat(timespec="seconds")
        params_status = {"id": autohome_params.SOURCE_ID,
                         "name": autohome_params.SOURCE_NAME,
                         "url": autohome_params.API,
                         "fetched_at": now, "ok": False, "count": 0,
                         "error": str(exc)[:300]}
        stats = autohome_params.compute_stats(merged)
    statuses.append(params_status)
    line = "%s (%s): %s 个车系%s" % (
        params_status["name"], params_status["id"], params_status["count"],
        "" if params_status["ok"] else "  [失败: %s]" % params_status["error"])
    print(line)
    log.info(line)
    # 品牌官网（Wikidata P856）：已上市车补 kind=brand 的 official_url（任务4B）
    try:
        brand_status, _ = brand_sites.enrich(session, DATA_DIR, merged)
    except Exception as exc:  # Wikidata 挂了不影响主流程
        traceback.print_exc()
        now = datetime.datetime.now().astimezone().isoformat(timespec="seconds")
        brand_status = {"id": brand_sites.SOURCE_ID,
                        "name": brand_sites.SOURCE_NAME,
                        "url": brand_sites.SPARQL_URL,
                        "fetched_at": now, "ok": False, "count": 0,
                        "error": str(exc)[:300]}
    statuses.append(brand_status)
    line = "%s (%s): %s 个品牌%s" % (
        brand_status["name"], brand_status["id"], brand_status["count"],
        "" if brand_status["ok"] else "  [失败: %s]" % brand_status["error"])
    print(line)
    log.info(line)
    # 能源三分类最后统一规范（去掉 bev 上冗余的 sub_type=bev 等）
    for c in merged:
        if c.get("params"):
            c["params"] = autohome_params.normalize_energy_v3(c["params"])
    verify.verify_all(merged, datetime.date.today(), session)
    print_stats(log, stats, compute_task4_stats(merged, miit_batches))

    # 按最终 cars.json 统计批次输出；passenger_cars 保留附件原始准入数供对照。
    coverage_rows = miit_catalog.coverage(
        [c for c in merged if c.get("miit")], miit_batches)
    coverage_path = os.path.join(LOG_DIR, "coverage.json")
    coverage_doc = {"generated_at": datetime.datetime.now().astimezone()
                    .isoformat(timespec="seconds"), "batches": coverage_rows}
    with open(coverage_path, "w", encoding="utf-8") as f:
        json.dump(coverage_doc, f, ensure_ascii=False, indent=2)
    log.info("工信部目录覆盖统计: %s", json.dumps(coverage_rows, ensure_ascii=False))
    log.info("覆盖统计已写入 %s", coverage_path)
    print("工信部目录覆盖统计: %s" % json.dumps(coverage_rows, ensure_ascii=False))

    output = {
        "schema_version": SCHEMA_VERSION,
        "generated_at": datetime.datetime.now().astimezone().isoformat(
            timespec="seconds"),
        "sources": statuses,
        "cars": merged,
    }
    if miit_batches:
        output["miit_batches"] = miit_batches
    os.makedirs(DATA_DIR, exist_ok=True)
    out_path = os.environ.get("XINCHE_CANDIDATE") or os.path.join(DATA_DIR, "cars.json")
    # 合并用户在浏览器里亲手过滑块后提交的 EIDC 参数页（只补空字段）
    try:
        import miit_capture
        n = miit_capture.apply_captures(output.get("cars") or [], miit_capture.load_captures())
        if n:
            log.info("合并真人提交的 EIDC 参数：%d 辆", n)
    except Exception:
        traceback.print_exc()
    # 原子写入：先写临时文件再改名，App 拉数据时不会读到写了一半的文件
    tmp_path = out_path + ".tmp"
    with open(tmp_path, "w", encoding="utf-8") as f:
        json.dump(output, f, ensure_ascii=False, indent=2)
    os.replace(tmp_path, out_path)
    log.info("已写入 %s", out_path)


if __name__ == "__main__":
    main()
