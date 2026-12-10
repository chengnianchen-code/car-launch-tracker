import json
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import auto_update as update
import miit_capture
import miit_status


def doc(ids, stamp):
    return {"generated_at": stamp, "sources": [{"id": "miit", "ok": True, "name": "工信部"}],
            "cars": [dict(id=i, name="车型"+i, verification={"status": "verified"}) for i in ids]}


@pytest.mark.parametrize("mode", ["ok", "partial", "rolled_back", "failed"])
def test_run(tmp_path, monkeypatch, mode):
    data = tmp_path / "data"
    data.mkdir()
    log = tmp_path / "auto_update.log"
    assert not log.exists()
    for key, value in dict(DATA=data, LOG=log, STATE=data/".last_update_state.json").items():
        monkeypatch.setattr(update, key, value)
    monkeypatch.setattr(miit_status, "DATA_DIR", str(data))
    monkeypatch.setattr(miit_capture, "DATA_DIR", str(data))
    monkeypatch.setattr(update, "wait_network", lambda: True)
    monkeypatch.setattr(update.time, "sleep", lambda _: None)
    messages = []
    monkeypatch.setattr(update, "notify", messages.append)
    live = data / "cars.json"
    if mode != "failed":
        live.write_text(json.dumps(doc(["a", "b"], "old")))
    attempts = []

    def scrape(argv, check, env):
        attempts.append(1)
        assert not live.exists() or json.loads(live.read_text())["generated_at"] == "old"
        result = doc(["b", "c"], "new")
        if mode == "partial":
            result["sources"].append(dict(id="xchuxing", ok=False, name="新出行"))
        if mode in ("rolled_back", "failed"):
            result["cars"] = []
        Path(env["XINCHE_CANDIDATE"]).write_text(json.dumps(result))

    monkeypatch.setattr(update.subprocess, "run", scrape)
    rc = update.update(True)
    status = update.read(data/"status.json")
    record = status["last_update"]
    assert record["status"] == mode
    if mode in ("ok", "partial"):
        assert rc == 0
        assert record["added_names"] == ["车型c"] and record["removed_count"] == 1
        assert record["failed_sources"] == (["新出行"] if mode == "partial" else [])
        assert update.update(False) == 0
        assert len(attempts) == 1
    else:
        assert rc == 1 and len(attempts) == 2 and messages
        assert not update.STATE.exists()
        assert record["data_generated_at"] == ("old" if mode == "rolled_back" else None)
    miit_status.build(update.read(live))
    assert update.read(data/"status.json")["last_update"] == record


def test_verified_diff_limit():
    new = doc([str(i) for i in range(30)], "new")
    new["cars"][0]["verification"]["status"] = "unverified"
    record = update.update_record(new, {}, [], "ok", "start", "end", "manual", None)
    assert record["added_count"] == 29
    assert len(record["added_ids"]) == len(record["added_names"]) == 20
    assert "0" not in record["added_ids"]


def test_morning_retry_only_after_scheduled_time():
    state = dict(last_success_date="2026-12-10", retry_morning=True)
    assert not update.due(state, "2026-12-10T07:29", False)
    assert update.due(state, "2026-12-10T07:30", False)
    state["retry_morning"] = False
    assert not update.due(state, "2026-12-10T09:00", False)
