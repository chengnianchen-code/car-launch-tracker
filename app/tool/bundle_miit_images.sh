#!/bin/zsh
set -eu
cd "$(dirname "$0")/.."
/usr/bin/python3 - <<'PY'
import json
import shutil
from pathlib import Path

data = Path("../data")
assets = Path("assets/miit")
assets.mkdir(parents=True, exist_ok=True)
photos = set()
for car in json.loads((data / "cars.json").read_text())["cars"]:
    for url in ((car.get("miit") or {}).get("photo_url"), car.get("image_url"), car.get("local_image")):
        if url and Path(url).parent == Path("images/miit"):
            photos.add(url)
for photo in sorted(photos):
    target = assets / Path(photo).name
    if (data / photo).is_file():
        shutil.copyfile(data / photo, target)
    if not target.is_file() or not target.stat().st_size:
        raise SystemExit(f"缺少快照引用的工信部图片：{photo}")
print(f"快照引用的 {len(photos)} 张工信部图片均已打包")
PY
