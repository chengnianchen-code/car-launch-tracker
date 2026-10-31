import miit_capture as mc
import miit_status as ms

PAGE = """<table><tr><td>产品型号</td><td>CA6500HA6</td></tr>
<tr><td>外形尺寸（长×宽×高）</td><td>5035×1989×1778</td></tr>
<tr><td>轴距</td><td>3008</td></tr></table>
<img src="getPic?gid=V7131943&pc=366&zpname=a.jpg">"""


def test_parse_capture_page():
    assert mc.model_code_of(PAGE) == "CA6500HA6"
    assert mc.gid_of(PAGE) == "V7131943"


def test_save_rejects_captcha_page(tmp_path, monkeypatch):
    ok, msg = mc.save_capture("<html>访问行为验证</html>")
    assert not ok and "验证页" in msg


def test_apply_only_fills_empty_and_matches_split_codes():
    cars = [{"miit": {"model_code": "BJ6500、CA6500HA6"},
             "params": {"length_mm": {"value": 1, "source": "miit"}}},
            {"miit": {"model_code": "OTHER1"}}]
    caps = {"CA6500HA6": {"model": "CA6500HA6", "params": {"length_mm": 5035, "wheelbase_mm": 3008},
                          "photo_url": "images/miit/V1.jpg", "captured_at": "t", "page_url": "u"}}
    assert mc.apply_captures(cars, caps) == 1
    assert cars[0]["params"]["length_mm"]["value"] == 1  # 不覆盖已有
    assert cars[0]["params"]["wheelbase_mm"]["source"] == mc.SOURCE
    assert cars[0]["miit"]["photo_url"] == "images/miit/V1.jpg"
    assert "params" not in cars[1]


def test_missing_cars_latest_batch_only():
    data = {"cars": [
        {"name": "a", "miit": {"batch": 412, "model_code": "X1"}, "params": {}},
        {"name": "b", "miit": {"batch": 412, "model_code": "X2", "photo_url": "p"},
         "params": {"length_mm": {}, "wheelbase_mm": {}}},
        {"name": "c", "miit": {"batch": 411, "model_code": "X3"}}]}
    latest, miss = ms.missing_cars(data)
    assert latest == 412 and [m["name"] for m in miss] == ["a"]


def test_known_code_fallback(tmp_path):
    import json
    p = tmp_path / "cars.json"
    p.write_text(json.dumps({"cars": [{"miit": {"model_code": "LXA6530"}}]}), encoding="utf-8")
    page = "<div>车辆型号：LXA6530 外形尺寸 5255×2000×1810</div>"
    assert mc.model_code_of(page) is None
    assert mc.known_code_in(page, str(p)) == "LXA6530"
