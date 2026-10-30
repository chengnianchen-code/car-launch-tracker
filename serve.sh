#!/bin/zsh
# 在 data/ 目录启动局域网 HTTP 服务（端口 8787，带 CORS 头），并打印手机访问地址。
ROOT="$(cd "$(dirname "$0")" && pwd)"
PORT="${1:-8787}"
cd "$ROOT/data"

IP="$(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null || true)"
echo "=============================================="
echo " 新车追踪数据服务"
echo " 本机地址: http://127.0.0.1:$PORT/cars.json"
if [ -n "$IP" ]; then
    echo " 局域网地址（手机填写这个）: http://$IP:$PORT/cars.json"
else
    echo " 未检测到局域网 IP，请用 ipconfig getifaddr en0 查看"
fi
echo " 提示: 手机需与本机连同一 Wi-Fi；若手机打不开，"
echo "       请在 macOS 系统设置→网络→防火墙 中允许 Python 接受传入连接。"
echo " 停止服务: Ctrl+C"
echo "=============================================="
exec python3 "$ROOT/scraper/serve_data.py" "$PORT"
