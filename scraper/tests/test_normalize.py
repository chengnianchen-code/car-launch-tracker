import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from normalize import (STAGES, car_id, car_key, clean_model,
                       compute_stage, merge_cars, month_of_text_passed,
                       next_event, normalize_name)


class TestNormalizeName(unittest.TestCase):
    def test_case_and_space(self):
        self.assertEqual(normalize_name("MONA L05"), "monal05")
        self.assertEqual(normalize_name("  Mona  L05 "), "monal05")

    def test_fullwidth_to_halfwidth(self):
        self.assertEqual(normalize_name("２０２５款"), normalize_name("2025款"))
        self.assertEqual(normalize_name("ＧＬＣ"), "glc")

    def test_year_modifier_removed(self):
        self.assertEqual(normalize_name("2027款奕派007"), "奕派007")
        self.assertEqual(normalize_name("2026款"), "")
        self.assertEqual(normalize_name("新款帝豪向上系列"), "帝豪向上系列")
        self.assertEqual(normalize_name("全新奔驰E级"), "奔驰e级")
        self.assertEqual(normalize_name("新一代哈弗H9"), "哈弗h9")

    def test_punctuation_removed(self):
        self.assertEqual(normalize_name("阿维塔07L Max"), "阿维塔07lmax")
        self.assertEqual(normalize_name("GLC-53"), "glc53")

    def test_tail_junk_removed(self):
        self.assertEqual(normalize_name("山海L7 PLUS新版本车型"),
                         "山海l7plus")
        self.assertEqual(normalize_name("山海L7 PLUS新版本"), "山海l7plus")


class TestCleanModelAndKey(unittest.TestCase):
    def test_brand_prefix_duplication(self):
        self.assertEqual(clean_model("红旗", "红旗G919"), "g919")
        self.assertEqual(clean_model("小鹏", "小鹏MONA L05"), "monal05")

    def test_car_key_matches_across_formats(self):
        self.assertEqual(
            car_key("小鹏", "MONA L05"),
            car_key("小鹏", "mona-l05"),
        )
        self.assertEqual(
            car_key("魏牌", "高山8 HEV"),
            car_key("魏牌", "高山8hev"),
        )
        self.assertEqual(
            car_key("红旗", "G919"),
            car_key("红旗", "红旗G919"),
        )

    def test_car_key_differs(self):
        self.assertNotEqual(car_key("理想", "i6"), car_key("理想", "i8"))
        self.assertNotEqual(car_key("理想", "i6"), car_key("小鹏", "i6"))

    def test_car_id_stable(self):
        self.assertEqual(car_id("小鹏", "MONA L05"), "小鹏-monal05")


class TestComputeStage(unittest.TestCase):
    def _entry(self, typ, date=None, confirmed=False, date_text=""):
        return {"type": typ, "date": date, "confirmed": confirmed,
                "source": "test", "source_url": "", "fetched_at": "",
                "note": "", "date_text": date_text}

    def test_past_listed(self):
        tl = [self._entry("listed", "2026-10-26")]
        self.assertEqual(compute_stage(tl, date(2026, 10, 30)), "listed")

    def test_future_listed_is_teaser(self):
        tl = [self._entry("listed", "2026-11-15")]
        self.assertEqual(compute_stage(tl, date(2026, 10, 30)), "teaser")

    def test_future_presale_is_launch_event(self):
        tl = [self._entry("presale", "2026-11-15")]
        self.assertEqual(compute_stage(tl, date(2026, 10, 30)), "launch_event")

    def test_future_launch_event_is_teaser(self):
        tl = [self._entry("launch_event", "2026-11-15")]
        self.assertEqual(compute_stage(tl, date(2026, 10, 30)), "teaser")

    def test_listed_no_date_is_achieved(self):
        tl = [self._entry("listed", None, date_text="限时售13.98万起 X上市")]
        self.assertEqual(compute_stage(tl, date(2026, 10, 30)), "listed")

    def test_future_no_date_by_yujiang(self):
        tl = [self._entry("listed", None, date_text="2026年11月 · 将于11月上市")]
        self.assertEqual(compute_stage(tl, date(2026, 10, 30)), "teaser")

    def test_miit_then_upcoming_launch(self):
        tl = [self._entry("miit", "2026-10-16"),
              self._entry("listed", "2026-11-15")]
        self.assertEqual(compute_stage(tl, date(2026, 10, 30)), "miit")

    def test_presale_achieved_then_future_listed(self):
        tl = [self._entry("presale", "2026-10-20"),
              self._entry("listed", "2026-11-15")]
        self.assertEqual(compute_stage(tl, date(2026, 10, 30)), "presale")


class TestMonthRule(unittest.TestCase):
    """任务4：date=null 且 date_text 的"年月"已完全过去 → 视为已发生。"""

    def _entry(self, typ, date_text):
        return {"type": typ, "date": None, "confirmed": False,
                "source": "test", "source_url": "", "fetched_at": "",
                "note": "", "date_text": date_text}

    def test_month_of_text_passed(self):
        today = date(2026, 10, 31)
        self.assertTrue(month_of_text_passed("2026年9月 · 将于9月上市", today))
        # 月末当天不算"已完全过去"（月末 < 今天），次日才算
        self.assertFalse(month_of_text_passed("已于10月上市", today))
        self.assertTrue(month_of_text_passed("已于10月上市", date(2026, 11, 1)))
        self.assertFalse(month_of_text_passed("将于11月上市", today))
        self.assertFalse(month_of_text_passed("2026年10月 · 将于10月上市", today))
        self.assertFalse(month_of_text_passed("上市", today))

    def test_year_inference(self):
        # 今天1月、"12月上市"（完成态）→ 去年12月，已过去
        self.assertTrue(month_of_text_passed("12月上市", date(2026, 1, 15)))
        # 今天10月、"将于11月上市" → 今年11月，未过去（不是去年11月）
        self.assertFalse(month_of_text_passed("将于11月上市", date(2026, 10, 31)))
        # 明年/去年
        self.assertFalse(month_of_text_passed("明年3月上市", date(2026, 10, 31)))
        self.assertTrue(month_of_text_passed("去年12月上市", date(2026, 1, 15)))

    def test_galaxy_tt_like_stage(self):
        """吉利银河TT："将于9月上市"到了10月底 → 已上市（listed）。"""
        tl = [self._entry("listed", "2026年9月 · 将于9月上市")]
        self.assertEqual(compute_stage(tl, date(2026, 10, 31)), "listed")

    def test_next_month_yujiang_still_future(self):
        """"将于11月上市"在10月 → 仍是未来，stage 预热中。"""
        tl = [self._entry("listed", "2026年10月 · 将于11月上市")]
        self.assertEqual(compute_stage(tl, date(2026, 10, 31)), "teaser")
        self.assertEqual(next_event(tl, date(2026, 10, 31))["type"], "listed")


class TestNextEvent(unittest.TestCase):
    def _entry(self, typ, date=None, confirmed=False, date_text=""):
        return {"type": typ, "date": date, "confirmed": confirmed,
                "source": "test", "source_url": "", "fetched_at": "",
                "note": "", "date_text": date_text}

    def test_next_event_future_date(self):
        tl = [self._entry("listed", "2026-10-20"),
              self._entry("listed", "2026-11-15", True),
              self._entry("presale", "2026-11-05", True)]
        nx = next_event(tl, date(2026, 10, 30))
        self.assertEqual(nx, {"type": "presale", "date": "2026-11-05",
                              "confirmed": True})

    def test_next_event_none(self):
        tl = [self._entry("listed", "2026-10-20")]
        self.assertIsNone(next_event(tl, date(2026, 10, 30)))

    def test_next_event_no_date_future(self):
        tl = [self._entry("listed", None, date_text="2026年11月 · 将于11月上市")]
        nx = next_event(tl, date(2026, 10, 30))
        self.assertEqual(nx, {"type": "listed", "date": None,
                              "confirmed": False})


def date(y, m, d):
    import datetime
    return datetime.date(y, m, d)


class TestMergeCars(unittest.TestCase):
    TODAY = date(2026, 10, 30)

    def _car(self, brand, model, typ, d, note=""):
        return {
            "id": car_id(brand, model), "brand": brand, "model": model,
            "name": "%s %s" % (brand, model), "image_url": None,
            "images": [], "stage": typ,
            "highlights": [{"title": "亮点%s" % d, "detail": None,
                            "source": "t", "fetched_at": d}],
            "specs": None,
            "timeline": [{"type": typ, "date": d, "date_text": d,
                          "confirmed": True, "source": "t",
                          "source_url": "", "fetched_at": d, "note": note}],
            "field_sources": {"name": {"source": "t", "fetched_at": d}},
        }

    def _merge(self, cars):
        return merge_cars(cars, today=self.TODAY)

    def test_same_key_merged(self):
        a = self._car("小鹏", "MONA L05", "listed", "2026-10-28", "上市")
        b = self._car("小鹏", "mona l05", "miit", "2026-09-10", "申报")
        out = self._merge([a, b])
        self.assertEqual(len(out), 1)
        self.assertEqual(len(out[0]["timeline"]), 2)
        self.assertEqual(len(out[0]["highlights"]), 2)
        self.assertEqual(out[0]["stage"], "listed")
        self.assertIsNone(out[0]["next_event"])

    def test_brand_dup_form_merged(self):
        a = self._car("红旗", "G919", "listed", "2026-10-27")
        b = self._car("红旗", "红旗G919", "presale", "2026-10-20")
        out = self._merge([a, b])
        self.assertEqual(len(out), 1)

    def test_diff_keys_kept(self):
        a = self._car("理想", "i6", "listed", "2026-10-28")
        b = self._car("理想", "i8", "listed", "2026-10-28")
        out = self._merge([a, b])
        self.assertEqual(len(out), 2)

    def test_duplicate_timeline_deduped(self):
        a = self._car("理想", "i6", "listed", "2026-10-28", "同")
        b = self._car("理想", "i6", "listed", "2026-10-28", "同")
        out = self._merge([a, b])
        self.assertEqual(len(out), 1)
        self.assertEqual(len(out[0]["timeline"]), 1)

    def test_upcoming_sorted_first(self):
        past = self._car("理想", "i6", "listed", "2026-10-28")
        upcoming = self._car("小鹏", "G9", "listed", "2026-11-20")
        out = self._merge([past, upcoming])
        self.assertEqual(out[0]["brand"], "小鹏")
        self.assertEqual(out[0]["stage"], "teaser")
        self.assertEqual(out[0]["next_event"]["date"], "2026-11-20")


if __name__ == "__main__":
    unittest.main()
