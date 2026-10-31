import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import eidc

FIXTURES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures")


class TestParseDetail(unittest.TestCase):
    def test_saved_parameter_page(self):
        with open(os.path.join(FIXTURES, "eidc_params_sample.html"), encoding="utf-8") as f:
            params = eidc.parse_detail(f.read())
        self.assertEqual(params["length_mm"], 5218)
        self.assertEqual(params["width_mm"], 1998)
        self.assertEqual(params["height_mm"], 1800)
        self.assertEqual(params["wheelbase_mm"], 3105)
        self.assertEqual(params["fuel_text"], "汽油/电混合动力")
        self.assertEqual(params["displacement_l"], 1.499)
        self.assertEqual(params["engine_kw"], 115)
        self.assertEqual(params["motor_kw"], 200)
        self.assertEqual(params["battery_kwh"], 44.5)

    def test_split_dimension_fields(self):
        with open(os.path.join(FIXTURES, "eidc_split_fields_sample.html"), encoding="utf-8") as f:
            params = eidc.parse_detail(f.read())
        self.assertEqual(params["length_mm"], 5135)
        self.assertEqual(params["width_mm"], 2000)
        self.assertEqual(params["height_mm"], 1800)
        self.assertEqual(params["wheelbase_mm"], 3045)
        self.assertEqual(params["curb_weight_kg"], 2450)
        self.assertEqual(params["displacement_l"], 1.499)
        self.assertEqual(params["engine_kw"], 115)
        self.assertEqual(params["fuel_text"], "汽油/电混合动力")


if __name__ == "__main__":
    unittest.main()
