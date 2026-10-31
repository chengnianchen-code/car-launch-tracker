"""任务4B：最近 10 批选取（跨页去重）+ 单批 40 款上限。"""
import json
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import miit


def _it(batch, date="2026-01-01"):
    return {"title": "《道路机动车辆生产企业及产品》（第%d批）" % batch,
            "href": "/art/%d.html" % batch, "date": date}


class TestSelectBatches(unittest.TestCase):
    def test_pick_latest_10_deduped(self):
        """两页列表有重叠：按批次号去重后取最近 10 批（402–411）。"""
        page1 = [_it(b) for b in (411, 410, 409, 408, 407, 406, 405, 404, 403)]
        page2 = [_it(b) for b in (403, 402, 401, 400, 399)]
        picked = miit.select_batches(page1 + page2)
        self.assertEqual([miit._batch_no_of(i) for i in picked],
                         list(range(411, 401, -1)))

    def test_ignores_non_gonggao(self):
        items = [
            _it(411), {"title": "关于组织检查工作的通知", "href": "/x", "date": ""},
            {"title": "道路机动车辆生产企业及产品公告第410批拟发布内容的公示",
             "href": "/y", "date": ""},  # 申报公示：标题不以《…》开头，不匹配公告
            _it(410),
        ]
        picked = miit.select_batches(items, limit=10)
        self.assertEqual([miit._batch_no_of(i) for i in picked], [411, 410])

    def test_limit(self):
        items = [_it(b) for b in range(420, 410, -1)]
        self.assertEqual(len(miit.select_batches(items, limit=10)), 10)


class TestColumnPageParams(unittest.TestCase):
    def test_param_json_pagination(self):
        """翻页必须用 paramJson 协议（页面 page.js）；直接传 pageNo 无效。"""
        params = miit.FALLBACK_COLUMN_PARAMS
        p = miit._column_page_params(params, 2)
        self.assertEqual(json.loads(p["paramJson"]),
                         {"pageNo": 2, "pageSize": 24})
        p1 = miit._column_page_params(params, 1)
        self.assertEqual(json.loads(p1["paramJson"])["pageNo"], 1)
        # 原参数不被修改
        self.assertNotIn("paramJson", params)


class TestCapRows(unittest.TestCase):
    def test_under_limit(self):
        rows = [{"model": "A%d" % i} for i in range(10)]
        out, truncated = miit.cap_rows(rows)
        self.assertEqual(len(out), 10)
        self.assertFalse(truncated)

    def test_over_limit(self):
        n = miit.LIMIT_PER_BATCH
        rows = [{"model": "M%d" % i} for i in range(n + 5)]
        out, truncated = miit.cap_rows(rows)
        self.assertEqual(len(out), n)
        self.assertTrue(truncated)
        self.assertEqual(out[0]["model"], "M0")  # 保留 doc 里最前面的
        self.assertEqual(out[-1]["model"], "M%d" % (n - 1))

    def test_limit_is_generous(self):
        # 不再查 EIDC，上限只防异常；正常一批乘用车不会被截掉
        self.assertGreaterEqual(miit.LIMIT_PER_BATCH, 150)


if __name__ == "__main__":
    unittest.main()
