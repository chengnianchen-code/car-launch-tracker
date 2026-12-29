import json
from pathlib import Path
import sys

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import auto_update
import miit_status
from scripts.prepare_public_data import prepare

STAMP = "2026-12-29T07:35:00+08:00"
NEXT = "2026-12-30T00:15:00+08:00"


def test_ci(monkeypatch, capsys):
    monkeypatch.setenv("CI", "true")
    monkeypatch.setattr(auto_update.subprocess, "run", lambda *a, **kw: pytest.fail("不调用系统命令"))
    monkeypatch.setattr(auto_update.requests, "head", lambda url, timeout: None)
    assert auto_update.wait_network()
    auto_update.notify("本次抓取失败")
    assert "本次抓取失败" in capsys.readouterr().out


@pytest.fixture
def docs(tmp_path, monkeypatch):
    monkeypatch.setenv("XINCHE_PUBLIC_MODE", "1")
    monkeypatch.setattr(miit_status, "DATA_DIR", str(tmp_path))
    photos = tmp_path / "images/miit"
    photos.mkdir(parents=True)
    (photos / "甲.jpg").write_bytes(b"photo")
    (photos / "乙.jpg").write_bytes(b"unused")
    return dict(schema_version=5, generated_at=STAMP, sources=[dict(fetched_at=STAMP)],
                cars=[dict(id="1", name="甲", verification=dict(status="verified", checked_at=STAMP),
                           image_url="images/miit/甲.jpg")])


def write(source, doc, state="ok"):
    (source / "cars.json").write_text(json.dumps(doc))
    miit_status.build(doc, dict(data_generated_at=doc["generated_at"], status=state))


def test_publish_and_heartbeat(tmp_path, docs):
    target = tmp_path / "public"
    write(tmp_path, docs)
    assert prepare(tmp_path, target)
    assert not (tmp_path / "miit/helper.html").exists()
    assert [p.name for p in (target / "images/miit").iterdir()] == ["甲.jpg"]
    baseline = (target / "cars.json").read_bytes()
    docs["generated_at"] = NEXT
    docs["sources"][0]["fetched_at"] = NEXT
    docs["cars"][0]["verification"]["checked_at"] = NEXT
    write(tmp_path, docs, "partial")
    assert not prepare(tmp_path, target)
    assert (target / "cars.json").read_bytes() == baseline
    status = json.loads((target / "status.json").read_text())
    assert status["miit_pending"]["helper_path"] is None and status["checked_at"]
    assert status["last_update"] == dict(status="partial", data_generated_at=STAMP)
    docs["cars"][0].update(name="乙", image_url="images/miit/乙.jpg")
    write(tmp_path, docs)
    assert prepare(tmp_path, target)
    assert [p.name for p in (target / "images/miit").iterdir()] == ["乙.jpg"]
    write(tmp_path, docs, "rolled_back")
    assert not prepare(tmp_path, target)
    with pytest.raises(ValueError):
        prepare(tmp_path, tmp_path / "empty")


@pytest.mark.parametrize("bad", [dict(schema_version=4), dict(schema_version=5.0),
                                 dict(generated_at="2026-02-30T00:00:00Z"), dict(cars=[]),
                                 dict(cars=[{"id": "bad", "verification": {"status": "rejected"}}])])
def test_invalid(tmp_path, docs, bad):
    write(tmp_path, {**docs, **bad})
    with pytest.raises(ValueError):
        prepare(tmp_path, tmp_path / "public")


def test_missing_photo_and_invalid_utf8(tmp_path, docs):
    docs["cars"][0]["image_url"] = "images/miit/缺.jpg"
    write(tmp_path, docs)
    with pytest.raises(ValueError):
        prepare(tmp_path, tmp_path / "public")
    (tmp_path / "cars.json").write_bytes(b"\xff")
    with pytest.raises(UnicodeDecodeError):
        prepare(tmp_path, tmp_path / "public")


@pytest.mark.parametrize("cause", ["车辆数异常", "关键车型来源全部失败"])
def test_ci_rollback(tmp_path, docs, monkeypatch, cause):
    monkeypatch.setenv("CI", "true")
    monkeypatch.setattr(auto_update, "DATA", tmp_path)
    monkeypatch.setattr(auto_update, "STATE", tmp_path / "state")
    monkeypatch.setattr(auto_update, "LOG", tmp_path / "log")
    monkeypatch.setattr(auto_update.miit_capture, "DATA_DIR", str(tmp_path))
    monkeypatch.setattr(auto_update, "wait_network", lambda: True)
    pauses, attempts = [], []
    monkeypatch.setattr(auto_update.time, "sleep", pauses.append)
    docs["cars"] = [dict(docs["cars"][0], id=str(i)) for i in range(3)]
    live = tmp_path / "cars.json"
    original = json.dumps(docs)
    live.write_text(original)

    def scrape(command, check, env):
        assert command[0] == sys.executable and command[-1].endswith("scraper/main.py")
        attempts.append(command)
        candidate = dict(docs, generated_at=NEXT)
        drop = cause == "车辆数异常"
        candidate["sources"] = [dict(name="工信部", id="miit", ok=drop)]
        if drop:
            candidate["cars"] = docs["cars"][:1]
        Path(env["XINCHE_CANDIDATE"]).write_text(json.dumps(candidate))

    monkeypatch.setattr(auto_update.subprocess, "run", scrape)
    assert auto_update.update(True) == 1
    assert len(attempts) == 2 and pauses == [30]
    assert live.read_text() == original
    record = json.loads((tmp_path / "status.json").read_text())["last_update"]
    assert record["status"] == "rolled_back" and cause in record["error"]
