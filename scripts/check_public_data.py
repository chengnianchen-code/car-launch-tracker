"""用 curl 实测四个公网源。--local 仅在回环地址模拟相同路径，不改本机 data。"""
import argparse
from contextlib import contextmanager
import gzip
from http.server import BaseHTTPRequestHandler, HTTPServer
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
from threading import Thread
from urllib.parse import urlsplit

from prepare_public_data import image_paths, prepare, read_json, validate_cars, validate_time

ROOT = Path(__file__).resolve().parents[1]
REPO = "chengnianchen-code/car-launch-tracker"
SERVERS = [f"https://{node}.jsdelivr.net/gh/{REPO}@data"
           for node in ("cdn", "fastly", "gcore")] + [f"https://raw.githubusercontent.com/{REPO}/data"]


@contextmanager
def simulation(work):
    source = work / "source"
    source.mkdir()
    (source / "cars.json").symlink_to(ROOT / "data/cars.json")
    (source / "images/miit").mkdir(parents=True)
    for image in image_paths(read_json(source / "cars.json")["cars"]):
        shutil.copyfile(ROOT / "data" / image, source / image)
    status = read_json(ROOT / "data/status.json")
    status["checked_at"] = status["generated_at"]
    (source / "status.json").write_text(json.dumps(status))
    public = work / "public"
    prepare(source, public)
    files = {f"/{urlsplit(s).netloc}{urlsplit(s).path}/{name}":
             gzip.compress((public / name).read_bytes(), mtime=0)
             for s in SERVERS for name in ("cars.json", "status.json")}

    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            if self.path not in files:
                return self.send_error(404)
            body = files[self.path]
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Encoding", "gzip")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

    with HTTPServer(("127.0.0.1", 0), Handler) as server:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            yield f"http://127.0.0.1:{server.server_port}/"
        finally:
            server.shutdown()


def check(work, prefix=""):
    ok = True
    for server in SERVERS:
        base = prefix + server.removeprefix("https://") if prefix else server
        stamp = None
        for name in ("cars.json", "status.json"):
            path = work / name
            result = subprocess.run([
                "curl", "-q", "-sSL", "--max-time", "15", "--compressed", "-H", "Accept-Encoding: gzip",
                "-o", str(path), "-D", str(work / "headers"),
                "-w", "%{http_code} %{content_type} %{size_download}B %{time_total}s", f"{base}/{name}"
            ], capture_output=True, text=True)
            print("模拟" if prefix else "公网", urlsplit(server).netloc, name, result.stdout, end=" ")
            if result.returncode or not result.stdout.startswith("200 "):
                print("请求失败", result.stderr.strip())
                ok = False
                continue
            headers = (work / "headers").read_text(encoding="latin1").lower()
            print("gzip" if "content-encoding: gzip" in headers else "未使用 gzip", end=" ")
            try:
                doc = read_json(path)
                if name == "cars.json":
                    validate_cars(doc)
                    stamp = doc["generated_at"]
                    print("v5", stamp, doc["cars"][0]["name"])
                else:
                    validate_time(doc["checked_at"])
                    validate_time(doc["generated_at"])
                    if (doc["miit_pending"]["helper_path"] is not None or not stamp
                            or doc["last_update"]["data_generated_at"] != stamp):
                        raise ValueError("补图入口或数据时间不匹配")
                    print(doc["generated_at"], "巡检", doc["checked_at"], doc["last_update"]["status"])
            except (KeyError, ValueError, TypeError, AttributeError) as exc:
                print("校验失败", exc)
                ok = False
    return ok


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--local", action="store_true")
    args = parser.parse_args()
    (ROOT / ".scratch").mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=ROOT / ".scratch") as directory:
        folder = Path(directory)
        if args.local:
            with simulation(folder) as prefix:
                success = check(folder, prefix)
        else:
            success = check(folder)
    raise SystemExit(0 if success else 1)
