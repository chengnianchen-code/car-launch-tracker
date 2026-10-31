import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import miit_catalog

FIXTURE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures",
                       "miit_catalog_excerpt.txt")


class TestMiitCatalog(unittest.TestCase):
    def setUp(self):
        with open(FIXTURE, encoding="utf-8") as f:
            self.rows = miit_catalog.parse_catalog_txt(f.read().replace("\\x07", "\x07"))
        for row in self.rows:
            row["source_url"] = "https://www.miit.gov.cn/article"

    def test_passenger_catalog_tables_and_columns(self):
        self.assertEqual(len(self.rows), 4)
        self.assertEqual(self.rows[0]["model"], "CA6500A1PHEV")
        self.assertEqual(self.rows[0]["battery_kwh"], "25.7")
        self.assertEqual(self.rows[2]["displacement_ml"], "1499")
        self.assertEqual(self.rows[3]["battery_kwh"], "68.2")

    def test_prefix_and_company_match_no_cross_company(self):
        car = {"brand": "甲", "miit": {"company": "甲汽车有限公司",
               "brand": "甲", "model_code": "CA6500"}}
        self.assertEqual(len(miit_catalog.match_row(car, self.rows)), 2)
        car["miit"]["company"], car["miit"]["brand"] = "陌生公司有限公司", "陌生"
        self.assertEqual(miit_catalog.match_row(car, self.rows), [])

    def test_apply_ranges_and_provenance(self):
        car = {"brand": "甲", "model": "CA6500", "name": "甲 CA6500",
               "miit": {"batch": 411, "company": "甲汽车有限公司",
                        "brand": "甲", "model_code": "CA6500"}}
        miit_catalog.apply_catalog([car], self.rows, "2026-10-31T12:00:00+08:00")
        self.assertEqual(car["miit"]["common_name"], "甲 i6")
        self.assertEqual(car["name"], "甲 i6")
        self.assertEqual(car["params"]["curb_weight_kg"]["value"], [1800, 1850, 1900])
        self.assertEqual(car["params"]["battery_kwh"]["source"], "miit_catalog")
        self.assertEqual(car["params"]["battery_kwh"]["source_url"],
                         "https://www.miit.gov.cn/article")

    def test_merged_company_and_trademark_cells_are_inherited(self):
        txt = ("附件2\x07序号\x07企业名称\x07商标\x07产品型号\x07通用名称\x07"
               "整车整备质量(kg)\x07发动机排量(ml)\x07动力蓄电池总能量(kWh)\x07备注\x07"
               "\x07\x071\x07奇瑞汽车有限公司\x07爱咖牌\x07NEQ6500A1\x07V27\x071800\x071499\x0735\x07\x07"
               "\x072\x07\x07\x07NEQ6500A2\x07V27\x071850\x071499\x0736\x07\x07")
        rows = miit_catalog.parse_catalog_txt(txt)
        self.assertEqual(len(rows), 2)
        self.assertEqual(rows[1]["company"], "奇瑞汽车有限公司")
        self.assertEqual(rows[1]["brand"], "爱咖牌")

    def test_model_prefix_does_not_match_digit_continuation(self):
        rows = [{"company": "吉利汽车有限公司", "brand": "吉利牌",
                 "model": "MR6521DCHEV116", "common_name": "银河M8"}]
        car = {"brand": "吉利", "miit": {"company": "吉利汽车有限公司",
                "brand": "吉利", "model_code": "MR652"}}
        self.assertEqual(miit_catalog.match_row(car, rows), [])
        car["miit"]["model_code"] = "MR6521"
        self.assertEqual(len(miit_catalog.match_row(car, rows)), 1)

    def test_brand_must_match_exactly_and_company_is_required(self):
        rows = [{"company": "吉利汽车有限公司", "brand": "吉利牌",
                 "model": "MR6521A", "common_name": "银河M8"}]
        car = {"brand": "银河", "miit": {"company": "吉利汽车有限公司",
                "brand": "银河", "model_code": "MR6521"}}
        self.assertEqual(miit_catalog.match_row(car, rows), [])
        rows[0]["brand"] = "银河牌"
        self.assertEqual(len(miit_catalog.match_row(car, rows)), 1)
        car["miit"]["company"] = "其他公司"
        self.assertEqual(miit_catalog.match_row(car, rows), [])

    def test_invalid_and_repeated_common_names(self):
        for name in ("牌", "...", "A", "吉利"):
            self.assertFalse(miit_catalog._valid_common_name(name, "吉利牌"))
        self.assertEqual(miit_catalog._clean_common_name("环游者,环游者"), "环游者")

    def test_ambiguous_common_names_do_not_change_car_or_write_params(self):
        car = {"brand": "甲", "name": "原始名称", "params": {},
               "miit": {"company": "甲汽车有限公司", "brand": "甲",
                        "model_code": "CA6500"}}
        rows = [{"company": "甲汽车有限公司", "model": "CA6500A", "common_name": "甲 i6",
                 "curb_weight_kg": "1800", "source_url": "url"},
                {"company": "甲汽车有限公司", "model": "CA6500B", "common_name": "甲 i7",
                 "curb_weight_kg": "1900", "source_url": "url"}]
        miit_catalog.apply_catalog([car], rows, "2026-10-31T12:00:00+08:00")
        self.assertEqual(car["name"], "原始名称")
        self.assertNotIn("common_name", car["miit"])
        self.assertEqual(car["params"], {})

    def test_repeated_alias_is_deduplicated_before_apply(self):
        car = {"brand": "捷途", "name": "原始", "miit": {
            "company": "奇瑞汽车有限公司", "brand": "捷途", "model_code": "SQR6450"}}
        rows = [{"company": "奇瑞汽车有限公司", "model": "SQR6450A",
                 "common_name": "捷途环游者,环游者", "curb_weight_kg": "1800",
                 "source_url": "url"}]
        miit_catalog.apply_catalog([car], rows, "2026-10-31T12:00:00+08:00")
        self.assertEqual(car["miit"]["common_name"], "捷途环游者")
        self.assertEqual(car["name"], "捷途 环游者")


if __name__ == "__main__":
    unittest.main()


def test_common_name_ending_with_pai_is_rejected():
    import miit_catalog as mc
    assert not mc._valid_common_name("问界牌", "")
    assert not mc._valid_common_name("问界", "问界")
    assert mc._valid_common_name("V9X,远山", "魏牌")


def test_display_name_uses_first_alias():
    import miit_catalog as mc
    car = {"brand": "魏牌", "name": "魏牌 CC6530",
           "miit": {"brand": "魏牌", "company": "长城汽车股份有限公司", "model_code": "CC6530"}}
    rows = [{"company": "长城汽车股份有限公司", "brand": "魏牌牌", "model": "CC6530BJ01",
             "common_name": "V9X,远山", "curb_weight_kg": "2650", "source_url": "u"}]
    mc.apply_catalog([car], rows, "t")
    assert car["name"] == "魏牌 V9X"
    assert car["miit"]["common_name"] == "V9X,远山"


def test_display_name_strips_brand_from_first_alias():
    import miit_catalog as mc
    car = {"brand": "比亚迪", "name": "比亚迪 BYD7153",
           "miit": {"brand": "比亚迪", "company": "比亚迪汽车工业有限公司", "model_code": "BYD7153"}}
    rows = [{"company": "比亚迪汽车工业有限公司", "brand": "比亚迪牌", "model": "BYD7153ST5HEV",
             "common_name": "比亚迪秦PLUS,比亚迪秦L", "curb_weight_kg": "1500", "source_url": "u"}]
    mc.apply_catalog([car], rows, "t")
    assert car["name"] == "比亚迪 秦PLUS"
