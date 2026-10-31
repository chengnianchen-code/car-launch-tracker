import media_sources
import datetime
import verify


def test_parse_specs_requires_matching_model_and_extracts_fields():
    article = "<p>申报型号 AB1234，长宽高分别为4920/1910/1680mm，轴距为2920mm，电机总功率 250kW。</p>"
    assert media_sources.parse_specs(article, ["AB1234"]) == {
        "length_mm": 4920, "width_mm": 1910, "height_mm": 1680,
        "wheelbase_mm": 2920, "motor_kw": 250,
    }
    assert media_sources.parse_specs(article, ["ZZ9999"]) == {}


def test_photo_urls_are_resolved_and_deduplicated():
    urls = media_sources.parse_image_urls(
        '<img src="/car.jpg"><img data-src="/car.jpg"><img src="/avatar.png">',
        "https://www.xchuxing.com/post/1")
    assert urls == ["https://www.xchuxing.com/car.jpg"]


def test_only_miit_passenger_records_are_enriched():
    assert media_sources._valid_passenger({"miit": {"product_name": "多用途乘用车"}})
    assert not media_sources._valid_passenger({"miit": {"product_name": "厢式运输车"}})


def test_media_batch_supplement_is_not_tiered_as_official():
    car = {
        "id": "sample", "brand": "样例", "model": "X9", "name": "样例 X9",
        "stage": "miit", "miit": {"batch": 412, "model_code": None,
                 "product_name": "多用途乘用车", "source_type": "media_report"},
        "timeline": [{"type": "miit", "source": "media_sources",
                      "source_url": "https://www.xchuxing.com/article/example"}],
        "params": {},
    }
    verify.verify_all([car], datetime.date(2026, 10, 31), no_net=True,
                      data_dir="/tmp")
    assert car["verification"]["status"] == "verified"
    assert car["verification"]["tier"] == "news"
