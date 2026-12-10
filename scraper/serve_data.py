"""局域网数据服务：在 data/ 目录起 HTTP 服务，加 CORS 与 no-cache 头。

用法（在项目根目录）：./serve.sh
或手动：cd data && python3 ../scraper/serve_data.py 8787
"""
import functools
import html
import http.server
import os
import sys
import urllib.parse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8787


class CORSRequestHandler(http.server.SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Cache-Control", "no-store")
        super().end_headers()

    def do_POST(self):
        """/miit/capture：接收用户在自己浏览器里（已亲手过滑块）打开的 EIDC 参数页。"""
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


handler = functools.partial(CORSRequestHandler, directory=".")
server = http.server.ThreadingHTTPServer(("0.0.0.0", PORT), handler)
print("Serving data/ at http://0.0.0.0:%d (CORS enabled)" % PORT)
try:
    server.serve_forever()
except KeyboardInterrupt:
    print("\nstopped")
