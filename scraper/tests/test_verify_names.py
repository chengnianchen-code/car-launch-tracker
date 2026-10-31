"""审核：车型名规则（版本名合法；新闻碎片/多车型/工信部多型号）。"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import verify  # noqa: E402


def _car(brand, model, miit=None):
    return {"brand": brand, "model": model, "name": "%s %s" % (brand, model), "miit": miit or {}}


def test_trim_names_are_valid():
    for b, m in [("魏牌", "高山8 HEV"), ("捷途", "山海L7 PLUS"), ("梅赛德斯", "AMG GLC 53 4MATIC+"),
                 ("红旗", "HS6 PHEV 152智享版"), ("斯巴鲁", "BRZ水平对置60周年限量版")]:
        assert not verify._name_rejected(_car(b, m)), m


def test_news_fragments_rejected():
    for b, m in [("蔚来", "ES8完成第120000台新车交付"), ("萤火虫", "长续航60kWh电池正式"),
                 ("理想", "自研电池 2026款理想i6将于四季度推出 11月初"), ("智己", "LS9 Hyper 7月16日"),
                 ("极越", "野大玩具 原厂双硬桥就位 坦克300虎克之路"), ("大众", "与众06和与众07激光雷达版"),
                 ("雷克萨斯", "LX/GX OVERTRAIL黑马藏金版")]:
        assert verify._name_rejected(_car(b, m)), m


def test_miit_multi_codes_not_rejected():
    assert not verify._name_rejected(_car("岚图", "EQ6501、EQ6522", miit={"batch": 411}))
