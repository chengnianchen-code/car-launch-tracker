"""局域网数据服务：在 data/ 目录起 HTTP 服务，加 CORS 与 no-cache 头。

用法（在项目根目录）：./serve.sh
或手动：cd data && python3 ../scraper/serve_data.py 8787
"""
import fcntl
import json
import socket
import subprocess
from pathlib import Path

import functools
import html
import http.server
import os
import sys
import urllib.parse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

UPDATE_SCRIPT = Path(__file__).resolve().parents[1] / "scripts/auto_update.sh"


def lan_ip():
    for interface in ("en0", "en1"):
        result = subprocess.run(["/usr/sbin/ipconfig", "getifaddr", interface],
                                capture_output=True, text=True)
        if result.returncode == 0 and result.stdout.strip():
            return result.stdout.strip()
    return None


def update_lock(data_dir):
    lock = (data_dir / ".update.lock").open("a")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        lock.close()
        return None
    return lock


class CORSRequestHandler(http.server.SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Cache-Control", "no-store")
        super().end_headers()

    def send_json(self, code, **payload):
        body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path != "/health":
            return super().do_GET()
        data_dir = Path(self.directory)
        try:
            with (data_dir / "cars.json").open() as cars:
                stamp = json.load(cars)["generated_at"]
            lock = update_lock(data_dir)
            running = lock is None
            if lock:
                lock.close()
            self.send_json(200, ok=True, hostname=socket.gethostname(), ip=lan_ip(),
                           generated_at=stamp, update_running=running)
        except (OSError, ValueError, KeyError) as exc:
            self.send_json(503, ok=False, message=str(exc))

    def trigger_update(self):
        # 只接受原生客户端操作，阻止网页跨域表单触发抓取。
        if self.headers.get("Origin") or self.headers.get("Sec-Fetch-Site") == "cross-site":
            return self.send_json(403, ok=False, message="请在 App 设置内触发更新")
        lock = update_lock(Path(self.directory))
        if lock is None:
            return self.send_json(409, ok=False, status="running", message="正在更新中，请稍候")
        with lock:
            fd = lock.fileno()
            try:
                subprocess.Popen([str(UPDATE_SCRIPT), "--force"], pass_fds=(fd,),
                                 env=dict(os.environ, XINCHE_UPDATE_LOCK_FD=str(fd)),
                                 start_new_session=True)
            except OSError as exc:
                return self.send_json(503, ok=False, message=str(exc))
        self.send_json(202, ok=True, status="started", message="已触发 Mac 抓取，约 2-3 分钟后刷新查看")

    def do_POST(self):
        """/miit/capture：接收用户在自己浏览器里（已亲手过滑块）打开的 EIDC 参数页。"""
        if self.path == "/update/trigger":
            return self.trigger_update()
        if self.path.split("?")[0] != "/miit/capture":
            self.send_error(404)
            return
        length = int(self.headers.get("Content-Length") or 0)
        if length <= 0 or length > 15 * 1024 * 1024:
            self.send_error(413)
            return
        form = urllib.parse.parse_qs(self.rfile.read(length).decode("utf-8", "replace"))
        get = lambda k: (form.get(k) or [""])[0]
        try:
            import miit_capture
            with miit_capture.publish_lock():
                ok, msg = miit_capture.save_capture(get("html"), get("img"), get("url"))
                try:
                    import miit_status, json
                    with open(os.path.join(miit_capture.DATA_DIR, "cars.json"), encoding="utf-8") as f:
                        miit_status.build(json.load(f))
                except Exception:
                    pass
        except Exception as exc:  # 不让一次坏提交把服务弄挂
            ok, msg = False, "保存失败：%s" % exc
        body = ("<!doctype html><meta charset=utf-8><meta name=viewport content='width=device-width,initial-scale=1'>"
                "<body style='font:18px -apple-system,sans-serif;background:#111;color:#eee;padding:24px'>"
                "<h2>%s</h2><p>%s</p><p><a style='color:#0a84ff' href='/miit/helper.html'>回到补图页</a></p>"
                % ("已保存" if ok else "没保存", html.escape(msg))).encode("utf-8")
        self.send_response(200 if ok else 400)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, fmt, *args):
        sys.stderr.write("[%s] %s\n" % (self.log_date_time_string(), fmt % args))


if __name__ == "__main__":
    PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8787
    handler = functools.partial(CORSRequestHandler, directory=".")
    server = http.server.ThreadingHTTPServer(("0.0.0.0", PORT), handler)
    print("Serving data/ at http://0.0.0.0:%d (CORS enabled)" % PORT)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\nstopped")
