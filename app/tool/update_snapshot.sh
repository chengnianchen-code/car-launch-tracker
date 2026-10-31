#!/bin/zsh
# 把最新的真实抓取数据复制进 App 内置快照（assets/snapshot/cars.json）。
# 数据更新后重跑本脚本，再重新打包 App，即可让无网络时首次启动也有数据。
set -e
cd "$(dirname "$0")/.."   # 进入 app/
./tool/bundle_miit_images.sh
mkdir -p assets/snapshot
cp ../data/cars.json assets/snapshot/cars.json
SIZE=$(wc -c < assets/snapshot/cars.json | tr -d ' ')
COUNT=$(/usr/bin/python3 -c "import json;print(len(json.load(open('assets/snapshot/cars.json'))['cars']))")
echo "快照已更新: assets/snapshot/cars.json (${SIZE} 字节, ${COUNT} 辆车)"
