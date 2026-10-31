import datetime
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import miit
import verify


TODAY = datetime.date(2026, 10, 31)


class TestEnergySourceText(unittest.TestCase):
    def test_miit_energy_names(self):
        cases = {
            "HEV多用途乘用车": ("hybrid", "hev"),
            "油电混合多用途乘用车": ("hybrid", "hev"),
            "油电式混合动力轿车": ("hybrid", "hev"),
            "混合动力(非插电)轿车": ("hybrid", "hev"),
            "汽油+电运动型乘用车": ("hybrid", "hev"),
            "48V轻混多用途乘用车": ("hybrid", "mhev"),
            "汽油+48V轻混系统轿车": ("hybrid", "mhev"),
            "MHEV轿车": ("hybrid", "mhev"),
            "插电式混合动力轿车": ("hybrid", "phev"),
            "增程式多用途乘用车": ("hybrid", "erev"),
            "REEV多用途乘用车": ("hybrid", "erev"),
            "纯电动轿车": ("bev", None),
            "燃料电池多用途乘用车": ("bev", "fcev"),
            "纯汽油轿车": (None, None),
        }
        for raw, expected in cases.items():
            actual = miit.energy_from_vehicle_type(raw)[:2]
            self.assertEqual(actual, expected, raw)


class TestVerification(unittest.TestCase):
    def run_car(self, car):
        verify.verify_all([car], TODAY, session=None, no_net=True,
                          data_dir="/tmp/car-launch-tracker-test")
        return car

    def test_news_title_fragment_rejected(self):
        car = self.run_car({"brand": "蔚来", "model": "ES8完成第120000台新车交付",
                            "name": "蔚来 ES8完成第120000台新车交付",
                            "timeline": [{"source": "autohome", "type": "listed",
                                          "date": "2026-11-03", "confirmed": True}]})
        self.assertEqual(car["verification"]["status"], "rejected")

    def test_news_without_independent_source_unverified(self):
        car = self.run_car({"brand": "测试", "model": "新车", "name": "测试 新车",
                            "timeline": [{"source": "autohome", "type": "listed",
                                          "date": "2026-11-03", "confirmed": True}]})
        self.assertEqual(car["verification"]["status"], "unverified")

    def test_past_presale_rejected_or_library_confirmed_listed(self):
        base = {"brand": "测试", "model": "新车", "name": "测试 新车", "stage": "presale",
                "timeline": [{"source": "autohome", "type": "presale", "date": "2026-06-01",
                              "confirmed": True}]}
        car = self.run_car(dict(base))
        self.assertEqual(car["verification"]["status"], "rejected")
        listed = dict(base, series_url="https://www.autohome.com.cn/config/series/7450.html",
                      series_state="在售")
        listed = self.run_car(listed)
        self.assertEqual(listed["stage"], "listed")

    def test_no_explicit_date_not_pending(self):
        car = self.run_car({"brand": "测试", "model": "新车", "name": "测试 新车",
                            "timeline": [{"source": "autohome_upcoming", "type": "listed",
                                          "date": "2026-11-03", "date_text": "11月初",
                                          "confirmed": False}]})
        self.assertFalse(car["pending"])

    def test_expired_june_not_pending(self):
        car = self.run_car({"brand": "测试", "model": "新车", "name": "测试 新车",
                            "timeline": [{"source": "autohome", "type": "presale",
                                          "date": "2026-06-20", "confirmed": True}]})
        self.assertFalse(car["pending"])

    def test_november_calendar_pending(self):
        car = self.run_car({"brand": "测试", "model": "新车", "name": "测试 新车",
                            "timeline": [{"source": "autohome_upcoming", "type": "listed",
                                          "date": "2026-11-03", "confirmed": True}]})
        self.assertTrue(car["pending"])
        self.assertEqual(car["pending_date"], "2026-11-03")
        self.assertEqual(car["verification"]["tier"], "autohome_calendar")

    def test_next_data_parsing(self):
        page = ('<script id="__NEXT_DATA__" type="application/json">'
                '{"props":{"pageProps":{"seriesBaseInfo":{"id":7450,'
                '"pngLogo":"//x.test/car.png","logo":"//x.test/logo.jpg"}}}}'
                '</script>')
        self.assertEqual(verify.parse_next_data(page)["id"], 7450)
        self.assertIsNone(verify.parse_next_data("<html></html>"))


if __name__ == "__main__":
    unittest.main()
