import datetime
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import xchuxing
import normalize
import verify


MONTH = datetime.date(2026, 12, 1)
PAGE = (Path(__file__).parent / "fixtures/xchuxing.html").read_text()


def parse(page=PAGE):
    return xchuxing.parse(page, "https://www.xchuxing.com/article/1", MONTH, "2026-12-10")


def test_month():
    assert xchuxing.target_months(MONTH)[1] == datetime.date(2027, 1, 1)
    assert not xchuxing.matches("2025 年 12 月新车上市汇总", MONTH)
    assert xchuxing.matches("12 月新车上市汇总", MONTH, "2026-12-01")


def test_parse():
    cars = parse()
    assert [c["model"] for c in cars] == ["G6", "L9", "ET5"]
    assert cars[0]["params"]["price_text"]["value"] == "售价 19.98-24.98 万元"
    assert "params" not in cars[1]
    assert [e["date"] for e in cars[1]["timeline"]] == ["2026-12-12", "2026-12-18"]
    assert cars[2]["timeline"][0]["date"] is None
    assert parse('<script>' + json.dumps({"content": PAGE}) + '</script>') == cars


def test_verify_merge():
    cars = parse()
    other = dict(cars[1], model="L 9", timeline=[dict(cars[1]["timeline"][0], source="autohome_upcoming", title="理想 L9 开启预售", source_url="news")])
    merged = normalize.merge_cars(cars + [other], MONTH)
    verify.verify_all(merged, MONTH, no_net=True)
    by_model = {c["model"]: c for c in merged}
    assert len(merged) == 3
    assert by_model["G6"]["image_source"]["kind"] == "xchuxing_article"
    assert by_model["G6"]["verification"]["tier"] == "xchuxing_calendar"
    assert by_model["L9"]["verification"]["status"] == "verified"
    assert len(by_model["L9"]["timeline"]) == 2
    event = by_model["L9"]["timeline"][0]
    assert event["title"] == "理想 L9 开启预售" and event["source_url"] == "news"
    assert event["also_reported"][0]["source"] == "xchuxing"
    assert not by_model["ET5"]["pending"]


def test_discovery_cache_and_article_title(tmp_path, monkeypatch):
    class Clock(datetime.date):
        @classmethod
        def today(cls):
            return cls(2026, 12, 10)

    class Session:
        def __init__(self):
            self.calls = []

        def get_json(self, url, params):
            self.calls.append(url)
            return {"data": [
                {"id": 10, "title": "2026 年 12 月新车上市汇总"},
                {"id": 11, "title": "2027 年 1 月新车上市汇总"},
            ]}

        def get_text(self, url, encoding):
            self.calls.append(url)
            # 搜索结果标题与实际文章不一致，拒绝纳入一月。
            return "<title>2026 年 12 月新车上市汇总</title>" + PAGE

    monkeypatch.setattr(xchuxing.dt, "date", Clock)
    session = Session()
    cars, status = xchuxing.fetch(session, tmp_path)
    assert len(cars) == 3
    assert status["articles"] == ["https://www.xchuxing.com/article/10"]
    fresh = Session()
    assert xchuxing.fetch(fresh, tmp_path)[0][0]["id"] == cars[0]["id"]
    assert not fresh.calls


def test_invalid_date_and_related_content():
    page = PAGE.replace("12月5日", "12月32日").replace(
        "</article>", '<div class="editor-summary"><h2>小鹏 G9</h2></div></article>')
    cars = parse(page)
    assert len(cars) == 3
    assert not cars[0]["timeline"][0]["confirmed"]
    assert cars[0]["timeline"][0]["date"] is None


def test_empty_month_cache_and_unavailable_site(tmp_path, monkeypatch):
    calls = []

    class Session:
        response = {"data": []}

        def get_json(self, url, params):
            calls.append(params["keyword"])
            return self.response

    session = Session()
    monkeypatch.setattr(xchuxing.media_sources, "_search", lambda *_: [])
    cars, status = xchuxing.fetch(session, tmp_path)
    assert cars == status["articles"] == []
    assert status["count"] == 0 and status["ok"] and status["error"] is None
    assert calls == ["重磅新车上市规划汇总", "新车上市规划"]
    age = next((tmp_path / "cache").glob("*search_v2*")).stat().st_mtime
    monkeypatch.setattr(xchuxing.time, "time", lambda: age + 7199)
    xchuxing.fetch(session, tmp_path)
    assert len(calls) == 2
    monkeypatch.setattr(xchuxing.time, "time", lambda: age + 7201)
    session.response = None
    _, status = xchuxing.fetch(session, tmp_path)
    assert len(calls) == 4 and not status["ok"] and status["error"]


def test_next_january_and_date_text():
    cars = parse(PAGE.replace("12月12日", "将于1月2日").replace("上市时间：12月中旬", "时间待公布"))
    event = cars[1]["timeline"][0]
    assert event["date"] == "2027-01-02" and event["date_text"] == "将于1月2日"
    assert cars[2]["timeline"][0]["date_text"] == "待上市"
