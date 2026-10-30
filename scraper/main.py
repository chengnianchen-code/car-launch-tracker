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
import autohome_upcoming
import miit
from http_util import PoliteSession
from normalize import merge_cars

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DATA_DIR = os.path.join(ROOT, "data")
LOG_DIR = os.path.join(DATA_DIR, "logs")
SCHEMA_VERSION = 1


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
