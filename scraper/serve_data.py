"""局域网数据服务：在 data/ 目录起 HTTP 服务，加 CORS 与 no-cache 头。

用法（在项目根目录）：./serve.sh
或手动：cd data && python3 ../scraper/serve_data.py 8787
"""
import functools
import http.server
import sys

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8787


class CORSRequestHandler(http.server.SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Cache-Control", "no-store")
        super().end_headers()

    def log_message(self, fmt, *args):
        sys.stderr.write("[%s] %s\n" % (self.log_date_time_string(), fmt % args))


handler = functools.partial(CORSRequestHandler, directory=".")
server = http.server.ThreadingHTTPServer(("0.0.0.0", PORT), handler)
print("Serving data/ at http://0.0.0.0:%d (CORS enabled)" % PORT)
try:
    server.serve_forever()
except KeyboardInterrupt:
    print("\nstopped")
