"""每日更新，验证候选文件后原子发布。"""
import argparse
from collections import deque
import datetime as dt
import fcntl
import json
import os
from pathlib import Path
import subprocess
import sys
import time

import requests

import miit_capture
import miit_status
from miit_capture import atomic_write

DATA = Path(miit_capture.DATA_DIR)
ROOT = DATA.parent
LOG = ROOT / "logs/auto_update.log"
STATE = DATA / ".last_update_state.json"
KEY_SOURCES = {"miit", "autohome", "autohome_upcoming", "xchuxing"}


def now():
    return dt.datetime.now().astimezone().isoformat(timespec="seconds")


def read(path):
    try:
        return json.loads(path.read_text())
    except FileNotFoundError:
        return {}


def due(state, started, force):
    return (force or state.get("last_success_date") != started[:10]
            or (state.get("retry_morning") and started[11:16] >= "07:30"))


def update_record(data, previous, sources, status, started, finished, trigger, error):
    def verified(doc):
        return {c["id"]: c["name"] for c in doc.get("cars", [])
                if c.get("verification", {}).get("status") == "verified"}
    current, old = verified(data), verified(previous)
    added = sorted(current.keys() - old.keys())
    total, prev = len(data.get("cars", [])), len(previous.get("cars", []))
    failed = [s["name"] for s in sources if not s["ok"]]
    return dict(status="partial" if status == "ok" and failed else status,
                started_at=started, finished_at=finished, trigger=trigger,
                data_generated_at=data.get("generated_at"), total_cars=total,
                prev_total_cars=prev, delta_cars=total-prev, added_count=len(added),
                added_ids=added[:20], added_names=[current[k] for k in added[:20]],
                removed_count=len(old.keys()-current.keys()), sources_total=len(sources),
                sources_ok=len(sources)-len(failed), failed_sources=failed, error=error,
                backup_path=".cars.prev.json" if previous else None)


def wait_network():
    deadline = time.monotonic() + 60
    while time.monotonic() < deadline:
        timeout = min(4, deadline - time.monotonic())
        try:
            # 任意 HTTP 响应说明网络可达，来源是否成功由抓取程序判断。
            requests.head("https://www.autohome.com.cn/", timeout=max(0.1, timeout))
            return True
        except requests.RequestException as exc:
            print("网络探测失败：", exc)
        time.sleep(max(0, min(5, deadline-time.monotonic())))
    return False


def in_ci():
    return os.getenv("CI", "").lower() == "true"


def notify(message):
    if in_ci():
        print(message)
        return
    subprocess.run(["/usr/bin/osascript", "-e", "on run argv", "-e",
                    'display notification (item 1 of argv) with title "新车宣发"',
                    "-e", "end run", message], check=False)


def update(force):
    started = now()
    if LOG.exists() and LOG.stat().st_size > 5*1024*1024:
        with LOG.open("rb") as stream:
            tail = deque(stream, maxlen=2000)
        # 保留当前重定向的日志 inode。
        with LOG.open("wb") as stream:
            stream.writelines(tail)
    try:
        state = read(STATE)
    except ValueError:
        print("上次更新记录无法读取，重新抓取")
        state = {}
    if not due(state, started, force):
        print(f"今日已于 {state.get('last_success_at', '')[11:16]} 完成更新，跳过补跑")
        return 0
    trigger = "manual" if force else ("scheduled" if started[11:13] == "00" else "catchup")
    print(f"{started} 开始更新（{trigger}）")
    live = DATA / "cars.json"
    previous = read(live)
    if previous:
        atomic_write(str(DATA / ".cars.prev.json"), json.dumps(previous, ensure_ascii=False, indent=2))
    candidate = DATA / ".cars.candidate.json"
    error, sources = None, []
    outcome = "failed"
    for attempt in range(2):
        sources = []
        try:
            if not wait_network():
                raise ValueError("等待网络 60 秒超时")
            candidate.unlink(missing_ok=True)
            # Actions 已在当前 Python 环境装好依赖，避免再建虚拟环境。
            command = ([sys.executable, "-u", str(ROOT / "scraper/main.py")]
                       if in_ci() else [str(ROOT / "run_scraper.sh")])
            subprocess.run(command, check=True,
                           env=dict(os.environ, XINCHE_CANDIDATE=str(candidate)))
            data = read(candidate)
            sources = data.get("sources", [])
            count = len(data["cars"])
            if not count or 2*count < len(previous.get("cars", [])):
                raise ValueError(f"车辆数异常：{len(previous.get('cars', []))} → {count}")
            if not any(s["ok"] and s["id"] in KEY_SOURCES for s in sources):
                raise ValueError("关键车型来源全部失败")
            outcome, error = "ok", None
            break
        except (OSError, ValueError, KeyError, subprocess.CalledProcessError) as exc:
            error = str(exc)
            print("本次抓取失败：", error)
            if attempt == 0:
                print("30 秒后重试")
                time.sleep(30)
    with miit_capture.publish_lock():
        if outcome == "ok":
            miit_capture.merge_into_cars(str(candidate))
            os.replace(candidate, live)
        elif previous:
            outcome = "rolled_back"
        candidate.unlink(missing_ok=True)
        data = read(live)
        finished = now()
        record = update_record(data, previous, sources, outcome, started, finished, trigger, error)
        latest, missing = miit_status.build(data, record)
        if outcome == "ok":
            retry_morning = finished[11:16] < "07:30" and any(
                s["id"] == "xchuxing" and (s.get("note") or not s["ok"]) for s in sources)
            atomic_write(str(STATE), json.dumps(dict(last_success_date=finished[:10],
                                                    last_success_at=finished, retry_morning=retry_morning)))
    print(f"{finished} {record['status']}，车辆 {record['prev_total_cars']} → {record['total_cars']}，异常来源 {record['failed_sources']}")
    if error:
        notify(f"{error}。详见 logs/auto_update.log")
        return 1
    notice = DATA / ".notify_state.json"
    if missing and latest > (read(notice).get("last_notified_batch") or 0):
        notify(f"第{latest}批有{len(missing)}款待补照片或参数")
        atomic_write(str(notice), json.dumps({"last_notified_batch": latest}))
    return 0


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--force", action="store_true")
    args = parser.parse_args()
    inherited = os.environ.pop("XINCHE_UPDATE_LOCK_FD", None)
    with (os.fdopen(int(inherited), "a") if inherited else (DATA / ".update.lock").open("a")) as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            print("上一次更新仍在运行")
        else:
            raise SystemExit(update(args.force))
