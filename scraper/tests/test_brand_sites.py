"""任务4B：Wikidata 品牌官网匹配与 official_url 填充规则。"""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import brand_sites


def _row(label, url, entity="http://www.wikidata.org/entity/Q1"):
    return {"label": label, "url": url, "entity": entity}


class TestMapBrands(unittest.TestCase):
    def test_unique_match(self):
        out = brand_sites.map_brands([
            _row("比亚迪", "https://www.bydglobal.com"),
            _row("小鹏汽车", "https://www.xiaopeng.com"),
        ])
        self.assertEqual(out["比亚迪"]["value"], "https://www.bydglobal.com")
        self.assertEqual(out["比亚迪"]["source_url"],
                         "https://www.wikidata.org/wiki/Q1")
        self.assertIn("小鹏汽车", out)

    def test_case_insensitive(self):
        """英文品牌大小写不敏感（MINI ↔ Mini）。"""
        out = brand_sites.map_brands([_row("Mini", "https://www.mini.com")])
        self.assertEqual(out["mini"]["value"], "https://www.mini.com")

    def test_ambiguous_entity_skipped(self):
        """品牌名命中多个不同实体（品牌名有歧义）→ 不填。"""
        out = brand_sites.map_brands([
            _row("东风", "https://a.example.com",
                 "http://www.wikidata.org/entity/Q1"),
            _row("东风", "https://b.example.com",
                 "http://www.wikidata.org/entity/Q2"),
        ])
        self.assertNotIn("东风", out)

    def test_multi_site_one_entity_prefers_cn(self):
        """同一实体的多个官网（区域版本）：优先 .cn 域名，否则取第一个。"""
        out = brand_sites.map_brands([
            _row("丰田", "https://global.toyota/en/"),
            _row("丰田", "https://toyota.jp/"),
        ])
        self.assertEqual(out["丰田"]["value"], "https://global.toyota/en/")
        out = brand_sites.map_brands([
            _row("奇瑞", "http://www.cheryinternational.com/"),
            _row("奇瑞", "https://www.chery.cn/"),
        ])
        self.assertEqual(out["奇瑞"]["value"], "https://www.chery.cn/")

    def test_pick_url(self):
        self.assertEqual(
            brand_sites._pick_url(["https://a.de/", "https://b.com.cn/"]),
            "https://b.com.cn/")
        self.assertEqual(
            brand_sites._pick_url(["https://a.de/", "https://b.com/"]),
            "https://a.de/")


class TestApplyBrandUrls(unittest.TestCase):
    NOW = "2026-10-31T12:00:00+08:00"

    def _cars(self):
        return [
            {"id": "a", "stage": "listed", "brand": "比亚迪",
             "params": {}},
            {"id": "b", "stage": "on_sale", "brand": "小鹏",
             "params": {}},
            {"id": "c", "stage": "teaser", "brand": "比亚迪",
             "params": {}},  # 非已上市，不补
            {"id": "d", "stage": "listed", "brand": "不存在品牌",
             "params": {}},
            {"id": "e", "stage": "listed", "brand": "比亚迪",
             "params": {"official_url": {
                 "value": "https://byd.com/m3", "kind": "model",
                 "source": "autohome_params"}}},  # 已有车型页链接，不覆盖
        ]

    def test_apply(self):
        cars = self._cars()
        brand_map = {"比亚迪": {"value": "https://www.bydglobal.com",
                                "source_url": "https://www.wikidata.org/wiki/Q1"}}
        applied = brand_sites.apply_brand_urls(cars, brand_map, self.NOW)
        self.assertEqual(applied, 1)  # 只有 a：b 品牌不在映射，c 非已上市
        rec = cars[0]["params"]["official_url"]
        self.assertEqual(rec["value"], "https://www.bydglobal.com")
        self.assertEqual(rec["kind"], "brand")
        self.assertEqual(rec["source"], "wikidata")
        self.assertEqual(rec["source_url"], "https://www.wikidata.org/wiki/Q1")
        self.assertEqual(rec["fetched_at"], self.NOW)
        # d 的品牌没匹配到 → 无 official_url；e 保持原 model 链接
        self.assertNotIn("official_url", cars[3]["params"])
        self.assertEqual(cars[4]["params"]["official_url"]["kind"], "model")

    def test_apply_uses_cache_fetched_at(self):
        cars = [{"id": "a", "stage": "listed", "brand": "比亚迪",
                 "params": {}}]
        brand_map = {"比亚迪": {"value": "https://www.bydglobal.com",
                                "source_url": "https://www.wikidata.org/wiki/Q1",
                                "fetched_at": "2026-10-30T08:00:00+08:00"}}
        brand_sites.apply_brand_urls(cars, brand_map, self.NOW)
        self.assertEqual(
            cars[0]["params"]["official_url"]["fetched_at"],
            "2026-10-30T08:00:00+08:00")


class TestSparqlQuery(unittest.TestCase):
    def test_query_contains_labels_and_p856(self):
        q = brand_sites._sparql_query(["比亚迪", "小鹏"])
        self.assertIn('"比亚迪"', q)
        self.assertIn("wdt:P856", q)
        self.assertIn("skos:altLabel", q)
        # 标签带语言标签（"比亚迪"@zh），必须 STR() 去标签再比（实测教训）
        self.assertIn("STR(?label) = ?name", q)

    def test_quotes_escaped(self):
        q = brand_sites._sparql_query(['a"b'])
        self.assertNotIn('"a"b"', q)


def _entity(eid, title, urls):
    """拼一条 wbgetentities 返回的实体。"""
    claims = {"P856": [{"mainsnak": {"snaktype": "value",
                                     "datavalue": {"value": u}}}
                       for u in urls]} if urls else {}
    return {"id": eid, "type": "item", "claims": claims,
            "sitelinks": {"zhwiki": {"title": title}}}


class _FakeSession:
    """按 title 返回预置实体的假 session（记录每次请求的 titles）。"""

    def __init__(self, entities):
        self.entities = {t: e for t, e in entities.items()}
        self.calls = []

    def get_json(self, url, **kwargs):
        import urllib.parse
        q = urllib.parse.parse_qs(urllib.parse.urlparse(url).query)
        titles = q.get("titles", [""])[0].split("|")
        self.calls.append(titles)
        resp = {"entities": {}}
        for t in titles:
            if t in self.entities:
                ent = self.entities[t]
                resp["entities"][ent["id"]] = ent
            else:
                resp["entities"]["-1"] = {"site": "zhwiki", "title": t,
                                          "missing": ""}
        return resp


class TestApiFallback(unittest.TestCase):
    def _session(self):
        return _FakeSession({
            "比亚迪": _entity("Q1", "比亚迪", ["https://www.bydglobal.com/"]),
            # 小鹏汽车：同一实体多个官网 → _pick_url 取第一个
            "小鹏汽车": _entity("Q2", "小鹏汽车",
                                ["https://www.xpeng.com/",
                                 "https://www.xiaopeng.com/"]),
            # 特斯拉：歧义页实体无 P856 → 跳过
            "特斯拉": _entity("Q3", "特斯拉", []),
            # 丰田：原名词条不存在，变体"丰田汽车"能查到（多官网取第一个）
            "丰田汽车": _entity("Q4", "丰田汽车",
                                ["https://global.toyota/en/",
                                 "https://toyota.jp/"]),
        })

    def test_fallback_two_pass(self):
        s = self._session()
        out = brand_sites._query_api_fallback(
            s, ["比亚迪", "小鹏汽车", "特斯拉", "丰田", "不存在的品牌"])
        self.assertEqual(out["比亚迪"]["value"], "https://www.bydglobal.com/")
        self.assertEqual(out["比亚迪"]["source_url"],
                         "https://www.wikidata.org/wiki/Q1")
        self.assertEqual(out["丰田"]["value"], "https://global.toyota/en/")
        self.assertEqual(out["小鹏汽车"]["value"], "https://www.xpeng.com/")
        self.assertNotIn("特斯拉", out)
        self.assertNotIn("不存在的品牌", out)
        # 第一轮查原名；第二轮查所有未命中品牌的"品牌+汽车"变体
        first = s.calls[0]
        second = s.calls[1]
        self.assertIn("丰田", first)
        self.assertNotIn("丰田汽车", first)
        self.assertEqual(set(second),
                         {"丰田汽车", "特斯拉汽车", "不存在的品牌汽车"})

    def test_batch_splits_over_45(self):
        brands = ["B%02d" % i for i in range(60)]
        s = _FakeSession({"B%02d" % i: _entity("Q%d" % i, "B%02d" % i,
                                               ["https://b%02d.example" % i])
                          for i in range(60)})
        out = brand_sites._query_api_fallback(s, brands)
        self.assertEqual(len(out), 60)
        self.assertEqual([len(c) for c in s.calls], [45, 15])

    def test_api_batch_bad_titles_marked_missing(self):
        s = _FakeSession({})
        got = brand_sites._api_batch(s, ["不存在"])
        self.assertEqual(got, {})
        self.assertEqual(s.calls, [["不存在"]])


if __name__ == "__main__":
    unittest.main()
