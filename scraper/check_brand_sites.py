"""抽查品牌官网可用性：从 cars.json 取已上市车的 official_url（kind=brand），
随机抽 8 个用 curl 查 HTTP 状态码，结果写 data/logs/brand_sites_check-*.json。

用法：scraper/.venv/bin/python scraper/check_brand_sites.py
"""
import datetime
import json
import os
import random
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DATA = os.path.join(ROOT, "data")
LOG_DIR = os.path.join(DATA, "logs")


def main():
    with open(os.path.join(DATA, "cars.json"), encoding="utf-8") as f:
        data = json.load(f)
    urls = []
    for c in data.get("cars") or []:
        if c.get("stage") not in ("listed", "on_sale"):
            continue
        rec = (c.get("params") or {}).get("official_url") or {}
        if rec.get("value") and rec.get("kind") == "brand":
            urls.append((c.get("brand"), rec["value"]))
    # 按品牌去重后随机抽 8 个
    seen, uniq = set(), []
    for brand, url in urls:
        if url in seen:
            continue
        seen.add(url)
        uniq.append((brand, url))
    random.seed(20261031)
    sample = random.sample(uniq, min(8, len(uniq)))
    checks = []
    for brand, url in sample:
        proc = subprocess.run(
            ["curl", "-s", "-o", "/dev/null", "-w", "%{http_code}",
             "-L", "--max-time", "10", url],
            capture_output=True, text=True, timeout=60)
        code = proc.stdout.strip() or ("curl 失败: %s" % proc.stderr.strip()[:80])
        checks.append({"brand": brand, "url": url, "http_code": code})
        print("%s %s -> %s" % (brand, url, code))
    stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
    path = os.path.join(LOG_DIR, "brand_sites_check-%s.json" % stamp)
    os.makedirs(LOG_DIR, exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        json.dump({"generated_at": datetime.datetime.now().astimezone()
                   .isoformat(timespec="seconds"),
                   "total_brand_urls": len(uniq),
                   "sampled": checks},
                  f, ensure_ascii=False, indent=2)
    print("抽查结果已写入 %s（共 %d 个品牌官网链接）" % (path, len(uniq)))


if __name__ == "__main__":
    sys.exit(main())
