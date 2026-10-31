import json
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import autohome_params
from normalize import merge_params

FIXTURES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures")


def load_fixture(name):
    with open(os.path.join(FIXTURES, name), encoding="utf-8") as f:
        return json.load(f)["result"]


def value_of(params, field):
    rec = (params or {}).get(field)
    return rec["value"] if rec else None


def rec_of(params, field):
    return (params or {}).get(field)


class TestDeriveEnergy(unittest.TestCase):
    def test_bev(self):
        self.assertEqual(autohome_params.derive_energy("纯电动"), ("bev", None))
        self.assertEqual(autohome_params.derive_energy("换电式纯电动"),
                         ("bev", None))

    def test_fcev_is_bev(self):
        self.assertEqual(autohome_params.derive_energy("燃料电池"),
                         ("bev", "fcev"))

    def test_phev(self):
        self.assertEqual(autohome_params.derive_energy("插电式混合动力"),
                         ("hybrid", "phev"))

    def test_reev(self):
        self.assertEqual(autohome_params.derive_energy("增程式"),
                         ("hybrid", "erev"))

    def test_ice(self):
        self.assertEqual(autohome_params.derive_energy("汽油"), ("ice", None))
        self.assertEqual(autohome_params.derive_energy("柴油"), ("ice", None))

    def test_hev(self):
        self.assertEqual(autohome_params.derive_energy("油电混合"),
                         ("hybrid", "hev"))

    def test_mild_hybrid(self):
        self.assertEqual(autohome_params.derive_energy("汽油+48V轻混系统"),
                         ("hybrid", "mhev"))
        self.assertEqual(autohome_params.derive_energy("MHEV"),
                         ("hybrid", "mhev"))

    def test_hybrid_variants(self):
        for raw, expected in (("HEV", ("hybrid", "hev")),
                              ("油电式混合动力", ("hybrid", "hev")),
                              ("混合动力(非插电)", ("hybrid", "hev")),
                              ("汽油+电", ("hybrid", "hev")),
                              ("PHEV", ("hybrid", "phev")),
                              ("EREV", ("hybrid", "erev")),
                              ("REEV", ("hybrid", "erev")),
                              ("纯汽油", ("ice", None)),
                              ("柴油", ("ice", None))):
            self.assertEqual(autohome_params.derive_energy(raw), expected, raw)

    def test_unknown(self):
        self.assertEqual(autohome_params.derive_energy(""), (None, None))
        self.assertEqual(autohome_params.derive_energy(None), (None, None))


class TestMigrateEnergyV3(unittest.TestCase):
    """旧 schema v2 的 energy_type.value="nev" 迁移为三分类。"""

    def test_nev_bev_to_bev(self):
        params = {"energy_type": {"value": "nev", "sub_type": "bev",
                                  "source": "autohome_params"}}
        out = autohome_params.migrate_energy_v3(params)
        self.assertEqual(out["energy_type"]["value"], "bev")
        self.assertNotIn("sub_type", out["energy_type"])  # 纯电动不写 sub_type
        self.assertIsNot(out, params)  # 不改动原 dict

    def test_nev_fcev_keeps_subtype(self):
        out = autohome_params.migrate_energy_v3(
            {"energy_type": {"value": "nev", "sub_type": "fcev"}})
        self.assertEqual(out["energy_type"],
                         {"value": "bev", "sub_type": "fcev"})

    def test_nev_phev_reev_to_hybrid(self):
        for st in ("phev", "reev"):
            out = autohome_params.migrate_energy_v3(
                {"energy_type": {"value": "nev", "sub_type": st}})
            self.assertEqual(out["energy_type"]["value"], "hybrid")
            self.assertEqual(out["energy_type"]["sub_type"], st)

    def test_nev_no_subtype_uses_detail(self):
        out = autohome_params.migrate_energy_v3(
            {"energy_type": {"value": "nev"},
             "energy_detail": {"value": "插电式混合动力"}})
        self.assertEqual(out["energy_type"]["value"], "hybrid")
        self.assertEqual(out["energy_type"]["sub_type"], "phev")

    def test_nev_undeterminable_removed(self):
        out = autohome_params.migrate_energy_v3(
            {"energy_type": {"value": "nev"},
             "energy_detail": {"value": "其他"}})
        self.assertNotIn("energy_type", out)

    def test_v3_values_unchanged(self):
        for v in ("bev", "hybrid", "ice"):
            params = {"energy_type": {"value": v, "sub_type": "bev"}}
            self.assertEqual(autohome_params.migrate_energy_v3(params), params)

    def test_none_and_empty(self):
        self.assertIsNone(autohome_params.migrate_energy_v3(None))
        self.assertEqual(autohome_params.migrate_energy_v3({}), {})

    def test_normalize_strips_redundant_bev_subtype(self):
        """早期迁移产生的 bev + sub_type=bev 去掉冗余 sub_type。"""
        out = autohome_params.normalize_energy_v3(
            {"energy_type": {"value": "bev", "sub_type": "bev"}})
        self.assertEqual(out["energy_type"], {"value": "bev"})
        # 其他值不动
        self.assertEqual(
            autohome_params.normalize_energy_v3(
                {"energy_type": {"value": "hybrid", "sub_type": "phev"}}),
            {"energy_type": {"value": "hybrid", "sub_type": "phev"}})
        self.assertEqual(autohome_params.normalize_energy_v3(None), None)

    def test_legacy_ice_hev_and_detail_migrate_to_hybrid(self):
        cases = [({"value": "ice", "sub_type": "hev"}, "油电混合", "hev"),
                 ({"value": "ice"}, "汽油+48V轻混系统", "mhev"),
                 ({"value": "ice"}, "HEV", "hev")]
        for rec, detail, subtype in cases:
            out = autohome_params.normalize_energy_v3(
                {"energy_type": rec, "energy_detail": {"value": detail}})
            self.assertEqual(out["energy_type"]["value"], "hybrid")
            self.assertEqual(out["energy_type"]["sub_type"], subtype)


class TestParseParamconf(unittest.TestCase):
    def test_bev_series(self):
        """纯电：奔腾小马 7231。"""
        p = autohome_params.parse_paramconf(load_fixture("paramconf_7231.json"))
        self.assertIn("2026款", p["spec_name"])
        self.assertEqual(p["energy_detail"], "纯电动")
        self.assertEqual(p["price_text"], "3.49万")
        self.assertEqual(p["range_km"], 222)
        self.assertEqual(p["length_mm"], 3000)
        self.assertEqual(p["width_mm"], 1510)
        self.assertEqual(p["height_mm"], 1630)
        self.assertEqual(p["wheelbase_mm"], 1953)
        self.assertEqual(p["motor_kw"], 30)
        self.assertEqual(p["battery_kwh"], 18.11)
        self.assertNotIn("displacement_l", p)  # 纯电无排量
        self.assertNotIn("engine_kw", p)

    def test_ice_series(self):
        """燃油：福特锐界L 3615。电动机功率为'-'应省略。"""
        p = autohome_params.parse_paramconf(load_fixture("paramconf_3615.json"))
        self.assertEqual(p["energy_detail"], "汽油")
        self.assertEqual(p["price_text"], "22.98万")
        self.assertEqual(p["length_mm"], 5011)
        self.assertEqual(p["wheelbase_mm"], 2950)
        self.assertEqual(p["displacement_l"], 2.0)
        self.assertEqual(p["engine_kw"], 185)
        self.assertNotIn("motor_kw", p)  # "-" 视为查不到
        self.assertNotIn("battery_kwh", p)
        self.assertNotIn("range_km", p)

    def test_hev_series(self):
        """油电混合：魏牌高山8 8766。发动机+电机+小电池都有。"""
        p = autohome_params.parse_paramconf(load_fixture("paramconf_8766.json"))
        self.assertEqual(p["energy_detail"], "油电混合")
        self.assertEqual(p["displacement_l"], 2.0)
        self.assertEqual(p["engine_kw"], 175)
        self.assertEqual(p["motor_kw"], 215)
        self.assertEqual(p["battery_kwh"], 3.64)

    def test_phev_series(self):
        """插混：秦PLUS 5964。发动机+电机+电池都填。"""
        p = autohome_params.parse_paramconf(load_fixture("paramconf_5964.json"))
        self.assertEqual(p["energy_detail"], "插电式混合动力")
        self.assertEqual(p["displacement_l"], 1.5)
        self.assertEqual(p["engine_kw"], 74)
        self.assertEqual(p["motor_kw"], 120)
        self.assertEqual(p["battery_kwh"], 16.2)
        self.assertEqual(p["range_km"], 140)


class TestBuildParams(unittest.TestCase):
    FETCHED = "2026-10-31T10:00:00+08:00"
    URL = "https://www.autohome.com.cn/config/series/7231.html"

    def test_full_record(self):
        parsed = autohome_params.parse_paramconf(load_fixture("paramconf_7231.json"))
        params = autohome_params.build_params(parsed, self.FETCHED, self.URL)
        et = rec_of(params, "energy_type")
        self.assertEqual(et["value"], "bev")
        self.assertNotIn("sub_type", et)  # 纯电动 sub_type 不写
        self.assertEqual(et["source"], "autohome_params")
        self.assertEqual(et["fetched_at"], self.FETCHED)
        self.assertEqual(et["source_url"], self.URL)
        self.assertEqual(value_of(params, "energy_detail"), "纯电动")
        self.assertEqual(value_of(params, "length_mm"), 3000)
        self.assertEqual(value_of(params, "battery_kwh"), 18.11)
        self.assertEqual(value_of(params, "price_text"), "3.49万")

    def test_missing_fields_omitted(self):
        """拿不到的字段整体省略（params 里没有该 key）。"""
        parsed = autohome_params.parse_paramconf(load_fixture("paramconf_3615.json"))
        params = autohome_params.build_params(parsed, self.FETCHED, self.URL)
        for absent in ("motor_kw", "battery_kwh", "range_km"):
            self.assertNotIn(absent, params)
        et = rec_of(params, "energy_type")
        self.assertEqual(et["value"], "ice")
        self.assertNotIn("sub_type", et)


class TestMergeParams(unittest.TestCase):
    OLD = {
        "length_mm": {"value": 4780, "source": "autohome_params",
                      "fetched_at": "2026-10-01T10:00:00+08:00",
                      "source_url": "u"},
    }

    def test_empty_new_keeps_old(self):
        merged = merge_params(self.OLD, None)
        self.assertEqual(merged["length_mm"]["value"], 4780)
        self.assertEqual(merged["length_mm"]["fetched_at"],
                         "2026-10-01T10:00:00+08:00")

    def test_null_new_does_not_overwrite(self):
        new = {"length_mm": {"value": None, "source": "x", "fetched_at": "t",
                             "source_url": "u"},
               "motor_kw": {"value": "-", "source": "x", "fetched_at": "t",
                            "source_url": "u"}}
        merged = merge_params(self.OLD, new)
        self.assertEqual(merged["length_mm"]["value"], 4780)
        self.assertNotIn("motor_kw", merged)

    def test_new_nonnull_updates_and_refreshes_fetched_at(self):
        new = {"length_mm": {"value": 4800, "source": "autohome_params",
                             "fetched_at": "2026-10-31T10:00:00+08:00",
                             "source_url": "u2"},
               "motor_kw": {"value": 160, "source": "autohome_params",
                            "fetched_at": "2026-10-31T10:00:00+08:00",
                            "source_url": "u2"}}
        merged = merge_params(self.OLD, new)
        self.assertEqual(merged["length_mm"]["value"], 4800)
        self.assertEqual(merged["length_mm"]["fetched_at"],
                         "2026-10-31T10:00:00+08:00")
        self.assertEqual(merged["motor_kw"]["value"], 160)

    def test_same_value_keeps_original_fetched_at(self):
        new = {"length_mm": {"value": 4780, "source": "autohome_params",
                             "fetched_at": "2026-10-31T10:00:00+08:00",
                             "source_url": "u2"}}
        merged = merge_params(self.OLD, new)
        self.assertEqual(merged["length_mm"]["fetched_at"],
                         "2026-10-01T10:00:00+08:00")


class TestStats(unittest.TestCase):
    def test_compute_stats(self):
        cars = [
            {"id": "a", "stage": "listed",
             "params": {"energy_type": {"value": "hybrid"}}},
            {"id": "b", "stage": "miit", "params": {}},
            {"id": "c", "stage": "listed", "params": None},
        ]
        stats = autohome_params.compute_stats(cars)
        self.assertEqual(stats["total"], 3)
        self.assertEqual(stats["with_params"], 1)
        self.assertEqual(stats["stages"], {"listed": 2, "miit": 1})
        self.assertEqual(stats["energy_type"], {"bev": 0, "hybrid": 1,
                                                "ice": 0, "null": 2})
        self.assertEqual(stats["fields"]["energy_type"], 1)


if __name__ == "__main__":
    unittest.main()
