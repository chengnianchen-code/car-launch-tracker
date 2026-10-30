import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import main


def _car(cid, stage, timeline, params=None):
    return {"id": cid, "stage": stage, "timeline": timeline,
            "params": params}


def _node(typ, kind=None, date=None, date_text=""):
    return {"type": typ, "date": date, "confirmed": bool(date),
            "date_text": date_text, "source": "test", "source_url": "",
            "fetched_at": "", "note": "", "event_kind": kind}


class TestComputeTask4Stats(unittest.TestCase):
    """任务4 统计：能源三分类 / 官网链接 / 发布会细分 / 月份修正。"""

    def setUp(self):
        self.cars = [
            _car("bev", "miit", [], {"energy_type": {"value": "bev"}}),
            _car("hyb", "presale", [],
                 {"energy_type": {"value": "hybrid", "sub_type": "phev"}}),
            _car("ice", "listed", [], {"energy_type": {"value": "ice"}}),
            _car("nop", "listed", []),  # 无 params
            _car("m", "listed", [],
                 {"official_url": {"value": "https://a.cn/car", "kind": "model"}}),
            _car("b", "on_sale", [],
                 {"official_url": {"value": "https://b.cn", "kind": "brand"}}),
            _car("p1", "presale",
                 [_node("presale", "presale_event"),
                  _node("listed", "launch_event_conf", "2026-11-15")], {}),
            _car("p2", "teaser",
                 [_node("launch_event", "tech_event", "2026-11-05")], {}),
            _car("p3", "launch_event",
                 [_node("launch_event", None, "2026-11-20")], {}),
        ]

    def test_energy_and_official(self):
        t4 = main.compute_task4_stats(self.cars, [])
        self.assertEqual(t4["energy_type"],
                         {"bev": 1, "hybrid": 1, "ice": 1, "null": 6})
        # 官网只统计已上市车（listed/on_sale）：ice/nop 没有，m 车型页，b 品牌
        self.assertEqual(t4["official_url"],
                         {"model": 1, "brand": 1, "none": 2})

    def test_event_kind_over_pending(self):
        t4 = main.compute_task4_stats(self.cars, [])
        ek = t4["event_kind"]
        self.assertEqual(ek["presale_event"], 1)
        self.assertEqual(ek["tech_event"], 1)
        self.assertEqual(ek["launch_event_conf"], 1)
        self.assertEqual(ek["pending_cars"], 4)  # hyb/p1/p2/p3
        self.assertEqual(ek["pending_without_any_kind"], 2)  # hyb（无节点）、p3

    def test_month_rule_fixed_nodes(self):
        """date=null 且月份已完全过去的节点计入修正数（用很旧的月份保证稳定）。"""
        cars = [
            _car("tt", "listed",
                 [_node("listed", "launch_event_conf", None,
                        "2025年1月 · 将于1月上市")], {}),
        ]
        t4 = main.compute_task4_stats(cars, [])
        self.assertEqual(t4["month_rule_fixed_nodes"], 1)

    def test_miit_batches(self):
        t4 = main.compute_task4_stats(
            [], [{"batch": 411, "count": 42}, {"batch": 410, "count": 3}])
        self.assertEqual(t4["miit"]["batches"], [411, 410])
        self.assertEqual(t4["miit"]["per_batch"], {411: 42, 410: 3})
        self.assertEqual(t4["miit"]["miit_cars"], 0)


if __name__ == "__main__":
    unittest.main()
