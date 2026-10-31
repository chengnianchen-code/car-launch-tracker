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


def test_article_sections_keep_model_photos_and_specs_in_one_section():
    markup = '''<section class="content"><h3>—样例 X9</h3>
    <figure><img src="https://s3.xchuxing.com/xchuxing/article/car.jpg"></figure>
    <p>样例 X9 长宽高分别为5200/2000/1800mm，轴距3100mm，搭载 50.5kWh 电池组。</p>
    <h3>—另一车型 M7</h3><p>无关参数</p></section>'''
    sections = media_sources._article_sections(markup)
    assert [item[0] for item in sections] == ["样例 X9", "另一车型 M7"]
    _, section, body = sections[0]
    assert media_sources.parse_specs(section, ["样例X9"]) == {
        "length_mm": 5200, "width_mm": 2000, "height_mm": 1800,
        "wheelbase_mm": 3100, "battery_kwh": 50.5,
    }
    assert "car.jpg" in media_sources.parse_image_urls(section, "https://www.xchuxing.com/article/1")[0]
    assert "无关参数" not in body


def test_dimensions_accept_dot_separator_and_name_match_requires_brand():
    assert media_sources.parse_specs(
        "蔚来 ES9 长宽高分别为5365·2029·1870mm。", ["蔚来 ES9"]
    )["length_mm"] == 5365
    car = {"brand": "蔚来", "model": "ES9", "miit": {"brand": "蔚来", "model_code": "AB1234"}}
    assert media_sources._name_match(car, "蔚来 ES9", "")
    assert not media_sources._name_match(car, "理想 ES9", "AB1234")


def test_xchuxing_discovery_has_static_fallbacks_for_seed_batches():
    assert media_sources.XCHUXING_BATCH_SEEDS[403].endswith("/165110")
    assert media_sources.XCHUXING_BATCH_SEEDS[404].endswith("/166116")
    assert media_sources.XCHUXING_BATCH_SEEDS[405].endswith("/167115")
    assert media_sources.XCHUXING_BATCH_SEEDS[408].endswith("/171736")
    assert media_sources.XCHUXING_BATCH_SEEDS[411].endswith("/176368")
    assert media_sources.XCHUXING_CAR_SEEDS[406][0].endswith("/168467")
    assert media_sources.XCHUXING_CAR_SEEDS[407][0].endswith("/171987")
    assert media_sources.XCHUXING_CAR_SEEDS[410][0].endswith("/174491")
    assert media_sources.XCHUXING_SINGLE_IDENTITIES[
        "https://www.xchuxing.com/article/168467"
    ] == ("启境", "GT7")


def test_single_car_headline_identity_is_exact_and_rejects_roundups():
    assert media_sources._single_article_identity(
        "申报目录｜最长纯电续航 东风日产 NX7 登陆工信部", ["日产"]
    ) == ("日产", "NX7")
    assert media_sources._single_article_identity(
        "工信部新车申报汇总：A/B、C等多款车型", ["A", "B"]
    ) is None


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
