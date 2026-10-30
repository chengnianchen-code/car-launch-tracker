import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from autohome import parse_title


class TestParseTitle(unittest.TestCase):
    MONTH = "2026年10月"

    def test_upcoming_with_date(self):
        p = parse_title("魏牌高山8 HEV将于10月26日上市 预售27.58万起 2.0T+双电机混动",
                        self.MONTH)
        self.assertEqual(p["brand"], "魏牌")
        self.assertEqual(p["model"], "高山8 HEV")
        self.assertEqual(p["type"], "listed")
        self.assertEqual(p["date"], "2026-10-26")
        self.assertIn("预售27.58万起", p["highlights"])

    def test_listed_without_date(self):
        p = parse_title("限时售13.98万起 小鹏MONA L05上市 纯电+增程 增程版续航1310km",
                        self.MONTH)
        self.assertEqual(p["brand"], "小鹏")
        self.assertEqual(p["model"], "MONA L05")
        self.assertEqual(p["type"], "listed")
        self.assertIsNone(p["date"])
        self.assertIn("限时售13.98万起", p["highlights"])

    def test_year_modifier(self):
        p = parse_title("现款售11.59万起 2027款奕派007将于10月30日上市 或提升续航",
                        self.MONTH)
        self.assertEqual(p["brand"], "奕派")
        self.assertEqual(p["model"], "007")
        self.assertEqual(p["date"], "2026-10-30")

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

    def test_presale_event(self):
        p = parse_title("深蓝S09将于11月2日开启预售 预售价21.99万起", "2026年11月")
        self.assertEqual(p["brand"], "深蓝")
        self.assertEqual(p["model"], "S09")
        self.assertEqual(p["type"], "presale")
        self.assertEqual(p["date"], "2026-11-02")

    def test_no_brand_fallback(self):
        p = parse_title("GLC 53 4MATIC+正式上市", self.MONTH)
        self.assertEqual(p["type"], "listed")
        self.assertTrue(p["model"])

    def test_price_and_range(self):
        p = parse_title("猛士X700将于10月25日上市 预售价24.98万起 最大涉水深度800mm",
                        self.MONTH)
        self.assertEqual(p["price"], "预售价24.98万起")
        self.assertIn("最大涉水深度800mm", p["highlights"])


if __name__ == "__main__":
    unittest.main()
