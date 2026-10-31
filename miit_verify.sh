#!/bin/zsh
# 打开「补工信部照片和参数」页（可选步骤）。滑块要你自己拖，程序不代过验证。
# 手机：连同一个 Wi-Fi，浏览器打开 http://MacBook-Air-3.local:8787/miit/helper.html
ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT/scraper" && ./.venv/bin/python miit_status.py >/dev/null
IP="$(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null)"
echo "补图页（电脑）：http://127.0.0.1:8787/miit/helper.html"
[ -n "$IP" ] && echo "补图页（手机）：http://$IP:8787/miit/helper.html 或 http://$(scutil --get LocalHostName).local:8787/miit/helper.html"
open "http://127.0.0.1:8787/miit/helper.html"
