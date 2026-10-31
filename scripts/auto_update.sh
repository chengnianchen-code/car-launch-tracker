#!/bin/zsh
# 每天 0 点由 launchd 调用：抓取工信部最近10批 + 汽车之家 + 审核 → data/cars.json；
# 合并真人提交的 EIDC 参数；生成 status.json / 补图页；新批次有缺项时发 macOS 通知。
# 失败或结果异常时恢复上一版 cars.json，App 不会拿到坏数据。
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LOGDIR="$ROOT/logs"; mkdir -p "$LOGDIR"
LOCK="$ROOT/data/.auto_update.lock"
PY="$ROOT/scraper/.venv/bin/python"
export PATH="/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin:$PATH"
exec >>"$LOGDIR/auto_update.log" 2>&1
echo "===== $(date '+%F %T') 开始自动更新 ====="
if ! mkdir "$LOCK" 2>/dev/null; then
  if [ -n "$(find "$LOCK" -maxdepth 0 -mmin +240 2>/dev/null)" ]; then rm -rf "$LOCK"; mkdir "$LOCK"; else echo "上一次还在跑，跳过"; exit 0; fi
fi
trap 'rm -rf "$LOCK"' EXIT
CARS="$ROOT/data/cars.json"; BAK="$ROOT/data/.cars.prev.json"
[ -f "$CARS" ] && cp -p "$CARS" "$BAK"
count() { "$PY" -c "import json,sys;print(len(json.load(open(sys.argv[1]))['cars']))" "$1" 2>/dev/null || echo 0; }
OLD=$( [ -f "$BAK" ] && count "$BAK" || echo 0 )
if "$ROOT/run_scraper.sh"; then
  NEW=$(count "$CARS")
  if [ "$NEW" -eq 0 ] || { [ "$OLD" -gt 0 ] && [ "$NEW" -lt $(( OLD / 2 )) ]; }; then
    echo "结果异常（旧 $OLD 辆 → 新 $NEW 辆），恢复上一版"; cp -p "$BAK" "$CARS"
  else
    echo "抓取完成：$OLD → $NEW 辆"
  fi
else
  echo "抓取失败，保留上一版"; [ -f "$BAK" ] && cp -p "$BAK" "$CARS"
fi
cd "$ROOT/scraper"
"$PY" miit_capture.py
OUT=$("$PY" miit_status.py --notify-state "$ROOT/data/.notify_state.json")
echo "$OUT"
MSG=$(echo "$OUT" | sed -n 's/^NOTIFY //p')
if [ -n "$MSG" ]; then
  /usr/bin/osascript -e "display notification \"$MSG\" with title \"新车宣发\" subtitle \"可选：运行 ./miit_verify.sh\"" || true
fi
echo "===== $(date '+%F %T') 结束 ====="
