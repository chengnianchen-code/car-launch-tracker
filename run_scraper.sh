#!/bin/zsh
# 一键抓取：创建/复用 venv、安装依赖（清华镜像）、运行抓取程序。
set -e
ROOT="$(cd "$(dirname "$0")" && pwd)"
VENV="$ROOT/scraper/.venv"
PY="$VENV/bin/python"
PIP="$VENV/bin/pip"

if [ ! -x "$PY" ]; then
    echo "[run_scraper] 创建虚拟环境 $VENV"
    python3 -m venv "$VENV"
fi
echo "[run_scraper] 安装依赖（清华镜像）"
"$PIP" install --quiet -i https://pypi.tuna.tsinghua.edu.cn/simple -r "$ROOT/scraper/requirements.txt"
echo "[run_scraper] 开始抓取"
"$PY" "$ROOT/scraper/main.py"
