import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from autohome import _build_car, parse_title, is_ambiguous_roundup


class TestParseTitle(unittest.TestCase):
    MONTH = "2026年10月"

    def test_roundup_titles_filtered(self):
        self.assertTrue(is_ambiguous_roundup("小米 澎程/全新宝马iX3等 近30款新车抢先看", "澎程/全新宝马iX3"))
        self.assertTrue(is_ambiguous_roundup("2026新车大盘点", "某车"))
        self.assertTrue(is_ambiguous_roundup("多款新车亮相", "甲/乙等"))
        self.assertFalse(is_ambiguous_roundup("全新宝马iX3将于11月上市", "iX3"))

    def _evs(self, p):
        return [(e["type"], e["date"], e["confirmed"]) for e in p["events"]]

    def test_upcoming_with_date(self):
        p = parse_title("魏牌高山8 HEV将于10月26日上市 预售27.58万起 2.0T+双电机混动",
                        self.MONTH)
        self.assertEqual(p["brand"], "魏牌")
        self.assertEqual(p["model"], "高山8 HEV")
        # 两个节点：listed(10月26日) + presale(预售，无日期)
        self.assertIn(("listed", "2026-10-26", True), self._evs(p))
        self.assertIn(("presale", None, False), self._evs(p))
        self.assertEqual(p["price"], "预售27.58万起")
        self.assertNotIn("预售27.58万起", p["highlights"])

    def test_presale_then_listed(self):
        p = parse_title("别克世纪将于9月23日上市 已开启预订", "2026年09月")
        self.assertIn(("presale", None, False), self._evs(p))
        self.assertIn(("listed", "2026-09-23", True), self._evs(p))

    def test_listed_without_date(self):
        p = parse_title("限时售13.98万起 小鹏MONA L05上市 纯电+增程 增程版续航1310km",
                        self.MONTH)
        self.assertEqual(p["brand"], "小鹏")
        self.assertEqual(p["model"], "MONA L05")
        self.assertEqual(self._evs(p), [("listed", None, False)])
        self.assertEqual(p["price"], "限时售13.98万起")
        self.assertEqual(p["range"], "1310km")

    def test_year_modifier(self):
        p = parse_title("现款售11.59万起 2027款奕派007将于10月30日上市 或提升续航",
                        self.MONTH)
        self.assertEqual(p["brand"], "奕派")
        self.assertEqual(p["model"], "007")
        self.assertIn(("listed", "2026-10-30", True), self._evs(p))

    def test_leading_xin_before_foreign_brand(self):
        p = parse_title("外观内饰调整 智能座舱升级 新福特锐界L将于10月29日上市",
                        self.MONTH)
        self.assertEqual(p["brand"], "福特")
        self.assertEqual(p["model"], "锐界L")

    def test_tail_new_version_stripped(self):
        p = parse_title("搭猎鹰智驾方案 捷途山海L7 PLUS新版本车型将于10月24日上市",
                        self.MONTH)
        self.assertEqual(p["brand"], "捷途")
        self.assertEqual(p["model"], "山海L7 PLUS")

    def test_xin_model_kept(self):
        p = parse_title("新款吉利帝豪向上系列将于10月25日上市", self.MONTH)
        self.assertEqual(p["brand"], "吉利")
        self.assertEqual(p["model"], "帝豪向上系列")

    def test_liangxiang_is_launch_event(self):
        p = parse_title("奔腾小马五门版实车亮相 空间更大 外观内饰焕新 将于10月底上市",
                        self.MONTH)
        self.assertEqual(p["brand"], "奔腾")
        self.assertEqual(p["model"], "小马五门版")
        # 亮相（已发生，无日期）+ 月底上市（未来，估算）
        self.assertIn(("launch_event", None, False), self._evs(p))
        self.assertIn(("listed", "2026-10-31", False), self._evs(p))

    def test_official_images_events(self):
        p = parse_title("新款理想MEGA实车曝光 全新大饼轮圈 配后轮转向", self.MONTH)
        self.assertEqual(p["brand"], "理想")
        self.assertEqual(p["model"], "MEGA")
        self.assertIn(("official_images", None, False), self._evs(p))

    def test_no_brand_fallback(self):
        p = parse_title("GLC 53 4MATIC+正式上市", self.MONTH)
        self.assertIn(("listed", None, False), self._evs(p))
        self.assertTrue(p["model"])

    def test_price_and_range(self):
        p = parse_title("猛士X700将于10月25日上市 预售价24.98万起 最大涉水深度800mm",
                        self.MONTH)
        self.assertEqual(p["price"], "预售价24.98万起")
        self.assertIn("最大涉水深度800mm", p["highlights"])
        # "预售价"是价格说法，不是 presale 节点
        self.assertEqual([t for t, _, _ in self._evs(p)], ["listed"])

    def test_event_word_not_in_highlights(self):
        p = parse_title("魏牌高山智慧版将于9月23日上市 综合续航1199km 已开启预订",
                        "2026年09月")
        self.assertNotIn("已开启预订", p["highlights"])
        self.assertNotIn("综合续航1199km", p["highlights"])  # 与"续航"亮点重复


class TestEventKind(unittest.TestCase):
    """任务4：timeline 节点细分 presale_event / tech_event / launch_event_conf。"""

    MONTH = "2026年10月"

    def _kinds(self, title, month=None):
        p = parse_title(title, month or self.MONTH)
        return [(e["type"], e.get("kind")) for e in p["events"]]

    def test_presale_and_listed(self):
        self.assertEqual(
            self._kinds("魏牌高山8 HEV将于10月26日上市 预售27.58万起 2.0T+双电机混动"),
            [("listed", "launch_event_conf"), ("presale", "presale_event")])

    def test_tech_event(self):
        self.assertEqual(
            self._kinds("小米SU9技术发布会将于11月5日举行 搭载智驾新方案", "2026年11月"),
            [("launch_event", "tech_event")])
        self.assertEqual(
            self._kinds("吉利银河星舰9科技日将于11月20日开幕", "2026年11月"),
            [("launch_event", "tech_event")])

    def test_launch_conf(self):
        self.assertEqual(
            self._kinds("吉利银河TT将于11月15日上市发布会", "2026年11月"),
            [("launch_event", "launch_event_conf")])

    def test_plain_fabu_is_none(self):
        self.assertEqual(
            self._kinds("奇瑞风云A9将于11月20日正式发布", "2026年11月"),
            [("launch_event", None)])

    def test_presale_conf_part(self):
        """标题含"预售发布会"：presale 节点与"发布会"节点都记 presale_event。"""
        self.assertEqual(
            self._kinds("比亚迪海豹06预售发布会将于11月8日举行", "2026年11月"),
            [("presale", "presale_event"), ("launch_event", "presale_event")])


class TestBuildCarFields(unittest.TestCase):
    """_build_car：节点带 event_kind + title（新闻标题原文）+ source_url。"""

    def test_event_kind_title_source_url(self):
        ent = {"title": "魏牌高山8 HEV将于10月26日上市 预售27.58万起",
               "href": "https://www.autohome.com.cn/news/1.html",
               "img": "", "series": ""}
        p = parse_title(ent["title"], "2026年10月")
        car = _build_car(p, ent, "2026-10-31T10:00:00+08:00")
        kinds = {e["type"]: e.get("event_kind") for e in car["timeline"]}
        self.assertEqual(kinds, {"listed": "launch_event_conf",
                                 "presale": "presale_event"})
        for e in car["timeline"]:
            self.assertEqual(e["title"], ent["title"])
            self.assertEqual(e["source_url"], ent["href"])
            self.assertEqual(e["fetched_at"], "2026-10-31T10:00:00+08:00")


if __name__ == "__main__":
    unittest.main()
