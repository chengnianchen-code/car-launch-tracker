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
import miit
from http_util import PoliteSession
from normalize import merge_cars

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DATA_DIR = os.path.join(ROOT, "data")
LOG_DIR = os.path.join(DATA_DIR, "logs")
SCHEMA_VERSION = 2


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
        return {c.get("id"): c.get("params")
                for c in old.get("cars") or []
                if c.get("params")}
    except (OSError, ValueError):
        return {}


def print_stats(log, stats):
    """打印参数覆盖率统计（并写入 data/logs/）。"""
    total = stats["total"]
    log.info("=== 参数覆盖率统计 ===")
    lines = [
        "总车数: %d（其中 %d 辆有 params）" % (total, stats["with_params"]),
        "各 stage 车数: %s" % json.dumps(stats["stages"], ensure_ascii=False,
                                        sort_keys=True),
        "energy_type 有值: %d（nev %d / ice %d%s）" % (
            stats["energy_type"]["nev"] + stats["energy_type"]["ice"],
            stats["energy_type"]["nev"], stats["energy_type"]["ice"],
            "，未知值 %d" % stats["energy_type"]["unknown"]
            if stats["energy_type"]["unknown"] else ""),
    ]
    field_lines = ["参数字段覆盖率:"]
    for field, n in stats["fields"].items():
        pct = ("%.1f%%" % (100.0 * n / total)) if total else "0%"
        field_lines.append("  %s: %d (%s)" % (field, n, pct))
    lines.append("\n".join(field_lines))
    for line in lines:
        print(line)
        log.info(line)
    # 写入 data/logs/params_stats-*.json
    stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
    stats_path = os.path.join(LOG_DIR, "params_stats-%s.json" % stamp)
    with open(stats_path, "w", encoding="utf-8") as f:
        json.dump({"generated_at": datetime.datetime.now().astimezone()
                   .isoformat(timespec="seconds"),
                   "stats": stats}, f, ensure_ascii=False, indent=2)
    log.info("参数统计已写入 %s", stats_path)


def main():
    logfile = setup_logging()
    log = logging.getLogger("main")
    log.info("抓取开始，日志文件: %s", logfile)
    session = PoliteSession()
    sources = [miit, autohome, autohome_upcoming]
    statuses = []
    all_cars = []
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
        all_cars.extend(cars)
        line = "%s (%s): %s 条%s" % (
            status["name"], status["id"], status["count"],
            "" if status["ok"] else "  [失败: %s]" % status["error"])
        print(line)
        log.info(line)
        # 用工信部商标名补充汽车之家品牌词典（在 autohome 运行前生效）
        if mod is miit and status["ok"]:
            autohome.extra_brands(c["brand"] for c in cars if c.get("brand"))
    merged = merge_cars(all_cars)
    log.info("合并后共 %d 条车型记录", len(merged))

    # 车辆基本参数：读取上一次的 params 做合并，再抓汽车之家参数配置
    old_params = load_old_params()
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
    print_stats(log, stats)

    output = {
        "schema_version": SCHEMA_VERSION,
        "generated_at": datetime.datetime.now().astimezone().isoformat(
            timespec="seconds"),
        "sources": statuses,
        "cars": merged,
    }
    os.makedirs(DATA_DIR, exist_ok=True)
    out_path = os.path.join(DATA_DIR, "cars.json")
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(output, f, ensure_ascii=False, indent=2)
    log.info("已写入 %s", out_path)


if __name__ == "__main__":
    main()
