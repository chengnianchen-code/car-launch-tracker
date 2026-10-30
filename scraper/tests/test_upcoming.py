import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from autohome_upcoming import parse_coming

PROBE_HTML = os.path.join(
    os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))),
    ".probe", "ah_newbrand_utf8.html")


@unittest.skipUnless(os.path.exists(PROBE_HTML), "需要 .probe 页面样本")
class TestParseComing(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        t = open(PROBE_HTML, encoding="utf-8", errors="replace").read()
        cls.items = parse_coming(t)

    def test_entries_found(self):
        self.assertGreaterEqual(len(self.items), 5)

    def test_date_format(self):
        for it in self.items:
            self.assertIsNotNone(it["date"])
            self.assertRegex(it["date"], r"\d{4}-\d{2}-\d{2}")

    def test_known_entries(self):
        by_name = {it["name"]: it for it in self.items}
        self.assertIn("神行者8", by_name)
        self.assertEqual(by_name["神行者8"]["date"], "2026-10-31")
        self.assertIn("银河星耀6", by_name)
        self.assertEqual(by_name["银河星耀6"]["date"], "2026-11-03")
        self.assertTrue(by_name["神行者8"]["href"].startswith("http"))
        self.assertTrue(by_name["神行者8"]["img"].startswith("https"))


if __name__ == "__main__":
    unittest.main()
