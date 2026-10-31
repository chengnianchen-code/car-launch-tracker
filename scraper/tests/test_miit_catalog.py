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


if __name__ == "__main__":
    unittest.main()
