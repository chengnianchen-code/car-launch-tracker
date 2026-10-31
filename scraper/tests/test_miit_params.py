import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import miit

FIXTURES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures")


def read_fixture(name):
    with open(os.path.join(FIXTURES, name), encoding="utf-8") as f:
        return f.read()


class TestEnergyFromVehicleType(unittest.TestCase):
    def test_phev(self):
        self.assertEqual(
            miit.energy_from_vehicle_type("插电式混合动力多用途乘用车"),
            ("hybrid", "phev", "插电式"))

    def test_reev_word_after_plug(self):
        """"插电式增程…"按增程（erev）记，归混动。"""
        self.assertEqual(miit.energy_from_vehicle_type("插电式增程混合动力厢式货车"),
                         ("hybrid", "erev", "增程"))

    def test_product_name_hybrid_beats_misaligned_fuel_text(self):
        """问界 M8（SKE6522）：产品名称写插电式增程，doc 燃料种类错位成纯电动，也必须是混动。"""
        txt = "SKE6522 燃料种类：纯电动 "
        row = {"model": "SKE6522", "vehicle_type": "插电式增程混合动力多用途乘用车"}
        orig = miit.extract_doc_params
        miit.extract_doc_params = lambda t, m: {"fuel_text": "纯电动"}
        try:
            params = miit._doc_params_for_row(txt, row, "u", "t")
        finally:
            miit.extract_doc_params = orig
        self.assertEqual(params["energy_type"]["value"], "hybrid")
        self.assertEqual(params["energy_type"]["sub_type"], "erev")
        self.assertNotEqual(params["energy_detail"]["value"], "纯电动")

    def test_fuel_text_plug_before_bev(self):
        self.assertEqual(miit.derive_energy_from_fuel("插电式混合动力（纯电动+汽油）"),
                         ("hybrid", "phev"))

    def test_reev(self):
        self.assertEqual(miit.energy_from_vehicle_type("增程式混合动力轿车"),
                         ("hybrid", "erev", "增程"))

    def test_bev(self):
        self.assertEqual(miit.energy_from_vehicle_type("纯电动轿车"),
                         ("bev", None, "纯电动"))

    def test_swap_bev(self):
        """换电式纯电动也是纯电动。"""
        self.assertEqual(miit.energy_from_vehicle_type("换电式纯电动轿车"),
                         ("bev", None, "纯电动"))

    def test_fcev(self):
        self.assertEqual(miit.energy_from_vehicle_type("燃料电池冷藏车"),
                         ("bev", "fcev", "燃料电池"))

    def test_hev(self):
        self.assertEqual(miit.energy_from_vehicle_type("混合动力轿车"),
                         ("hybrid", "hev", "混合动力"))

    def test_plain_unknown(self):
        """普通'多用途乘用车'无法判断燃料种类，不编造。"""
        self.assertEqual(miit.energy_from_vehicle_type("多用途乘用车"),
                         (None, None, None))
        self.assertEqual(miit.energy_from_vehicle_type("轿车"),
                         (None, None, None))


class TestDocParams(unittest.TestCase):
    def test_only_civilian_passenger_types(self):
        rows = miit.parse_doc_txt(read_fixture("miit_411_excerpt.txt"))
        self.assertTrue(rows)
        self.assertTrue(all(any(t in r["vehicle_type"] for t in
                                ("轿车", "多用途乘用车", "运动型乘用车", "越野乘用车"))
                            for r in rows))
        self.assertFalse(any(any(t in r["vehicle_type"] for t in
                                 ("货车", "客车", "公交", "仓栅", "厢式", "专用"))
                             for r in rows))

    def test_extract_from_gongshi_sample(self):
        """申报公示格式样例：尺寸/轴距/燃料/发动机/电机/电池都能解析。"""
        txt = read_fixture("miit_gongshi_sample.txt")
        p1 = miit.extract_doc_params(txt, "CA6500")
        self.assertEqual(p1["length_mm"], 5200)
        self.assertEqual(p1["width_mm"], 2000)
        self.assertEqual(p1["height_mm"], 1800)
        self.assertEqual(p1["wheelbase_mm"], 3100)
        self.assertEqual(p1["fuel_text"], "汽油/电混合动力")
        self.assertEqual(p1["displacement_l"], 1.989)
        self.assertEqual(p1["engine_kw"], 175)
        self.assertEqual(p1["motor_kw"], 125)
        self.assertEqual(p1["battery_kwh"], 25.7)
        p2 = miit.extract_doc_params(txt, "CC7002")
        self.assertEqual(p2["length_mm"], 4500)
        self.assertEqual(p2["fuel_text"], "纯电动")
        self.assertEqual(p2["motor_kw"], 160)
        self.assertEqual(p2["battery_kwh"], 60.5)
        self.assertNotIn("engine_kw", p2)  # 纯电无发动机
        self.assertNotIn("displacement_l", p2)

    def test_411_doc_has_no_fields(self):
        """真实第411批公告 doc 只有准入表，没有尺寸/燃料等字段 → {}。"""
        txt = read_fixture("miit_411_excerpt.txt")
        rows = miit.parse_doc_txt(txt)
        self.assertTrue(any(r["model"] == "CA6500" for r in rows))
        for r in rows:
            self.assertEqual(miit.extract_doc_params(txt, r["model"]), {})


class TestDocParamsForRow(unittest.TestCase):
    URL = "https://www.miit.gov.cn/jgsj/zbys/wjfb/art/1.html"
    FETCHED = "2026-10-31T10:00:00+08:00"

    def test_411_row_energy_only(self):
        """公告 doc：params 只有 energy_type/energy_detail，尺寸等字段省略。"""
        txt = read_fixture("miit_411_excerpt.txt")
        row = next(r for r in miit.parse_doc_txt(txt)
                   if r["model"] == "CA6500")
        params = miit._doc_params_for_row(txt, row, self.URL, self.FETCHED)
        self.assertEqual(params["energy_type"]["value"], "hybrid")
        self.assertEqual(params["energy_type"]["sub_type"], "phev")
        self.assertEqual(params["energy_type"]["source"], "miit")
        self.assertEqual(params["energy_type"]["source_url"], self.URL)
        self.assertEqual(params["energy_detail"]["value"], "插电式")
        for absent in ("length_mm", "wheelbase_mm", "battery_kwh",
                       "motor_kw", "displacement_l", "engine_kw"):
            self.assertNotIn(absent, params)

    def test_plain_ice_name_has_no_energy(self):
        """产品名称不含能源类型词 → params 为空。"""
        txt = read_fixture("miit_411_excerpt.txt")
        rows = miit.parse_doc_txt(txt)
        plain = next(r for r in rows if "多用途乘用车" == r["vehicle_type"])
        params = miit._doc_params_for_row(txt, plain, self.URL, self.FETCHED)
        self.assertEqual(params, {})

    def test_gongshi_row_full(self):
        """申报公示 doc：燃料种类推导 + 全部明细字段。"""
        txt = read_fixture("miit_gongshi_sample.txt")
        rows = miit.parse_doc_txt(txt)
        phev = next(r for r in rows if r["model"] == "CA6500")
        params = miit._doc_params_for_row(txt, phev, self.URL, self.FETCHED)
        # 产品名称写明插电式：以名称为准（插混），燃料种类不覆盖
        self.assertEqual(params["energy_type"]["value"], "hybrid")
        self.assertEqual(params["energy_type"]["sub_type"], "phev")
        self.assertEqual(params["energy_detail"]["value"], "插电式")
        self.assertEqual(params["length_mm"]["value"], 5200)
        self.assertEqual(params["wheelbase_mm"]["value"], 3100)
        self.assertEqual(params["engine_kw"]["value"], 175)
        self.assertEqual(params["battery_kwh"]["value"], 25.7)
        ev = next(r for r in rows if r["model"] == "CC7002")
        params2 = miit._doc_params_for_row(txt, ev, self.URL, self.FETCHED)
        self.assertEqual(params2["energy_type"]["value"], "bev")
        self.assertNotIn("sub_type", params2["energy_type"])
        self.assertEqual(params2["energy_detail"]["value"], "纯电动")
        self.assertEqual(params2["motor_kw"]["value"], 160)


class TestDeriveEnergyFromFuel(unittest.TestCase):
    def test_cases(self):
        self.assertEqual(miit.derive_energy_from_fuel("纯电动"),
                         ("bev", None))
        self.assertEqual(miit.derive_energy_from_fuel("汽油"), ("ice", None))
        self.assertEqual(miit.derive_energy_from_fuel("柴油"), ("ice", None))
        self.assertEqual(miit.derive_energy_from_fuel("汽油/电混合动力"),
                         ("hybrid", "hev"))
        self.assertEqual(miit.derive_energy_from_fuel("汽油/插电式混合动力"),
                         ("hybrid", "phev"))
        self.assertEqual(miit.derive_energy_from_fuel("增程式"),
                         ("hybrid", "erev"))
        self.assertEqual(miit.derive_energy_from_fuel("燃料电池"),
                         ("bev", "fcev"))
        self.assertEqual(miit.derive_energy_from_fuel(""), (None, None))


if __name__ == "__main__":
    unittest.main()
