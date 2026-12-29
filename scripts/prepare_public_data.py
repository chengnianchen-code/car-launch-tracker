"""把校验通过的公网文件同步到 data 分支工作目录，其他文件不发布。"""
import argparse
from datetime import datetime
import hashlib
import json
from pathlib import Path
import shutil


def read_json(path):
    doc = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(doc, dict):
        raise ValueError(f"{path.name} 顶层必须为对象")
    return doc


def validate_time(value):
    if not isinstance(value, str) or "T" not in value:
        raise ValueError("缺少有效的 ISO 时间")
    datetime.fromisoformat(value.removesuffix("Z") + ("+00:00" if value.endswith("Z") else ""))


def validate_cars(doc):
    version = doc.get("schema_version")
    if type(version) is not int or version != 5:
        raise ValueError("只发布 schema v5")
    validate_time(doc.get("generated_at"))
    cars = doc.get("cars")
    if not isinstance(cars, list) or not any(
        isinstance(c, dict) and c.get("id") and (c.get("name") or c.get("model"))
        and (c.get("verification") or {}).get("status") == "verified" for c in cars
    ):
        raise ValueError("没有有效的已核实车辆")


def business_hash(doc):
    # 事件、批次、参数的来源记录也会重复写入 fetched_at。
    def content(value):
        if isinstance(value, dict):
            return {k: content(v) for k, v in value.items() if k != "fetched_at"}
        if isinstance(value, list):
            return [content(v) for v in value]
        return value

    clean = content(doc)
    clean.pop("generated_at", None)
    for car in clean["cars"]:
        (car.get("verification") or {}).pop("checked_at", None)
    raw = json.dumps(clean, sort_keys=True, separators=(",", ":"), ensure_ascii=False, allow_nan=False)
    return hashlib.sha256(raw.encode("utf-8")).hexdigest()


def image_paths(cars):
    paths = set()
    for car in cars:
        urls = [car.get("local_image"), car.get("image_url"),
                (car.get("miit") or {}).get("photo_url"), *(car.get("images") or [])]
        for url in urls:
            if not isinstance(url, str) or not url.startswith("images/miit/"):
                continue
            path = Path(url)
            if path.parent != Path("images/miit") or path.suffix.lower() not in {
                ".jpg", ".jpeg", ".png", ".webp"
            }:
                raise ValueError(f"不合法的图片路径：{url}")
            paths.add(path)
    return paths


def prepare(source, target):
    if source.resolve() == target.resolve():
        raise ValueError("发布目录与抓取目录不能相同")
    new = read_json(source / "cars.json")
    validate_cars(new)
    status = read_json(source / "status.json")
    validate_time(status.get("checked_at"))
    status["miit_pending"]["helper_path"] = None
    record = status["last_update"]
    if record["data_generated_at"] != new["generated_at"]:
        raise ValueError("巡检记录与候选数据时间不一致")

    baseline = target / "cars.json"
    old = read_json(baseline) if baseline.exists() else None
    changed = old is None or business_hash(old) != business_hash(new)
    if record["status"] not in ("ok", "partial") and changed:
        raise ValueError("抓取失败，不能发布新车辆数据")

    if changed:
        paths = image_paths(new["cars"])
        for path in paths:
            image = source / path
            if (image.resolve().parent != source.resolve() / "images/miit"
                    or image.is_symlink() or not image.is_file() or not image.stat().st_size):
                raise ValueError(f"缺少有效图片：{path}")
        photos = target / "images/miit"
        photos.mkdir(parents=True, exist_ok=True)
        for image in photos.iterdir():
            if image.is_file() and image.relative_to(target) not in paths:
                image.unlink()
        for path in paths:
            shutil.copyfile(source / path, target / path)
        shutil.copyfile(source / "cars.json", baseline)
    else:
        # App 会比对这两个时间。只发状态时要指向保留的那份数据。
        record["data_generated_at"] = old["generated_at"]
    (target / "status.json").write_text(
        json.dumps(status, ensure_ascii=False, separators=(",", ":"), allow_nan=False) + "\n",
        encoding="utf-8")
    return changed


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, default=Path("data"))
    parser.add_argument("--target", type=Path, required=True)
    args = parser.parse_args()
    print("DATA_CHANGED=" + str(prepare(args.source, args.target)).lower())
