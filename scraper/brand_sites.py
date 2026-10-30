"""品牌官网补充（Wikidata P856 官方网站）。

汽车之家等来源都没有官方网址字段（调查见 SOURCES.md），已上市车的
params.official_url 一直为空。这里按品牌名到 Wikidata 查品牌实体
（P856 官方网站），匹配到的品牌给所有已上市车（listed/on_sale）补
params.official_url（kind="brand"）。

两个 Wikidata 端点（都是官方 API）：
1. 首选 SPARQL（query.wikidata.org）：品牌名与实体的 zh/en 标签或别名
   **完全相等**（大小写不敏感）才算匹配，一条查询覆盖全部品牌；
2. 兜底 wbgetentities（www.wikidata.org/w/api.php，zhwiki 词条名）：
   SPARQL 限流时用（实测 2026-10-31 WDQS 故障期间限流 429：1 次/分钟），
   先按品牌原名查，没查到的再按"品牌+汽车"变体查一次。

匹配规则（保守）：品牌名匹配到多个**不同实体**（品牌名有歧义）→ 不填；
同一实体的多个官网（区域/语言版本，如 丰田 global.toyota + toyota.jp）
都是真实官网 → _pick_url 挑一个（优先 .cn/.com.cn，否则第一个）；
词条不存在/歧义页（无 P856 声明）自然跳过。
结果缓存到 data/cache/brand_sites.json，每次只查询缓存里没有的品牌。
"""
import datetime
import json
import logging
import os
import time
import urllib.parse

import requests

from http_util import DEFAULT_UA

log = logging.getLogger("brand_sites")

SOURCE_ID = "wikidata"
SOURCE_NAME = "Wikidata 品牌官网"
SPARQL_URL = "https://query.wikidata.org/sparql"
WIKIDATA_API = "https://www.wikidata.org/w/api.php"
WIKI_URL = "https://www.wikidata.org/wiki/"
API_BATCH = 45  # wbgetentities 单次最多 50 个 titles


def _sparql_query(brands):
    """按品牌名（zh/en 标签或别名）查 P856，一条 SPARQL 查全部品牌。

    注意：rdfs:label 是带语言标签的字面量（"比亚迪"@zh），不能直接和
    VALUES 里的纯字符串比较，必须用 STR(?label) 去掉语言标签再比。
    """
    vals = " ".join('"%s"' % b.replace('"', "") for b in brands)
    return (
        "SELECT ?label ?url ?entity WHERE {"
        " VALUES ?name { " + vals + " }"
        " ?entity rdfs:label|skos:altLabel ?label ; wdt:P856 ?url ."
        ' FILTER(LANG(?label) IN ("zh", "en"))'
        " FILTER(STR(?label) = ?name) }"
    )


def _pick_url(urls):
    """从同一实体的多个 P856 里挑一个：优先 .cn/.com.cn 域名，否则取第一个。

    所有候选都是 Wikidata 里真实记录的该品牌官方网站，只是区域/语言版本
    不同（如 丰田 有 global.toyota/toyota.jp）；优先国内域名对 App 更有用。
    """
    for u in urls:
        if urllib.parse.urlparse(u).netloc.lower().endswith((".cn", ".com.cn")):
            return u
    return urls[0]


def map_brands(rows):
    """SPARQL 结果行 → {品牌小写: {value, source_url}}。

    行格式：{"label": str, "url": str, "entity": str}。
    规则：品牌名命中多个**不同实体**（品牌名本身有歧义）→ 不填；
    同一实体的多个官网（区域版本）→ _pick_url 挑一个（都是真实官网）。
    """
    hits = {}
    for row in rows:
        label = (row.get("label") or "").strip()
        url = (row.get("url") or "").strip()
        entity = (row.get("entity") or "").strip()
        if not label or not url:
            continue
        entry = hits.setdefault(label.lower(), [])
        if (url, entity) not in entry:
            entry.append((url, entity))
    out = {}
    for key, pairs in hits.items():
        entities = {e for _, e in pairs}
        if len(entities) > 1:  # 品牌名匹配到多个实体：歧义，不填
            continue
        url = _pick_url([u for u, _ in pairs])
        rec = {"value": url}
        entity = entities.pop()
        if entity:
            rec["source_url"] = WIKI_URL + entity.rsplit("/", 1)[-1]
        out[key] = rec
    return out


def apply_brand_urls(cars, brand_map, fallback_fetched_at):
    """给已上市车补 params.official_url，返回应用数量。

    已有 official_url（如车型页链接）的车不覆盖；fetched_at 用该品牌
    实际查到的时间（缓存条目自带），查不到用本次运行时间。
    """
    applied = 0
    for car in cars:
        if car.get("stage") not in ("listed", "on_sale"):
            continue
        rec = brand_map.get((car.get("brand") or "").lower())
        if not rec:
            continue
        params = car.setdefault("params", {})
        if params.get("official_url"):
            continue
        params["official_url"] = {
            "value": rec["value"], "kind": "brand", "source": SOURCE_ID,
            "fetched_at": rec.get("fetched_at") or fallback_fetched_at,
            "source_url": rec["source_url"],
        }
        applied += 1
    return applied


def _load_cache(cache_path):
    try:
        with open(cache_path, encoding="utf-8") as f:
            data = json.load(f)
        if isinstance(data, dict):
            return data
    except (OSError, ValueError):
        pass
    return {}


def _save_cache(cache_path, data):
    os.makedirs(os.path.dirname(cache_path), exist_ok=True)
    with open(cache_path, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=2)


def _query_wikidata(session, brands):
    """SPARQL 查询 brands 的品牌官网，返回 map_brands 结果；失败/限流返回 None。

    query.wikidata.org 对 UA 有要求；实测 WDQS 故障期间限流 429
    （1 次/分钟，重试无用）——此时直接返回 None，由 API 兜底查询接管。
    """
    if not brands:
        return {}
    url = SPARQL_URL + "?" + urllib.parse.urlencode(
        {"query": _sparql_query(brands), "format": "json"})
    headers = {"Accept": "application/sparql-results+json",
               "User-Agent": DEFAULT_UA}
    time.sleep(session.min_interval)  # 与来源抓取错开，礼貌间隔
    try:
        resp = requests.get(url, headers=headers, timeout=30)
    except requests.RequestException as exc:
        log.warning("Wikidata SPARQL 请求失败: %s", exc)
        return None
    if resp.status_code != 200:
        log.warning("Wikidata SPARQL HTTP %s，改用 API 兜底", resp.status_code)
        return None
    try:
        data = resp.json()
    except ValueError:
        return None
    rows = [{"label": b["label"]["value"], "url": b["url"]["value"],
             "entity": b["entity"]["value"]}
            for b in data["results"]["bindings"]]
    return map_brands(rows)


def _api_batch(session, titles):
    """wbgetentities 批量查 zhwiki 词条 → {词条名小写: {value, source_url}}。

    返回 None 表示网络/接口失败。实体 P856 不唯一（0 个或多个官网）
    不填。props 必须带 sitelinks（否则拿不到词条名，无法对应品牌）。
    """
    if not titles:
        return {}
    got = {}
    for i in range(0, len(titles), API_BATCH):
        chunk = titles[i:i + API_BATCH]
        url = WIKIDATA_API + "?" + urllib.parse.urlencode({
            "action": "wbgetentities", "sites": "zhwiki",
            "titles": "|".join(chunk),
            "props": "claims|sitelinks", "format": "json"})
        data = session.get_json(url)
        if data is None:
            return None
        for eid, ent in (data.get("entities") or {}).items():
            if eid.startswith("-"):  # 词条不存在
                continue
            urls = [c["mainsnak"]["datavalue"]["value"]
                    for c in ent.get("claims", {}).get("P856", [])
                    if c.get("mainsnak", {}).get("datavalue")
                    and c.get("rank") != "deprecated"]
            if not urls:  # 无官网声明（如歧义页实体）：不填
                continue
            title = ((ent.get("sitelinks") or {}).get("zhwiki") or {})
            title = title.get("title") or ""
            if not title:
                continue
            got[title.lower()] = {"value": _pick_url(urls),
                                  "source_url": WIKI_URL + eid}
    return got


def _query_api_fallback(session, brands):
    """API 兜底：先按品牌原名查 zhwiki 词条，没查到的按"品牌+汽车"再查。"""
    recs = _api_batch(session, brands)
    if recs is None:
        return None
    out, missing = {}, []
    for b in brands:
        if recs.get(b.lower()):
            out[b.lower()] = recs[b.lower()]
        else:
            missing.append(b)
    variants = {b: b + "汽车" for b in missing if not b.endswith("汽车")}
    if variants:
        recs2 = _api_batch(session, list(variants.values()))
        if recs2 is None:
            return None
        for b, t in variants.items():
            if recs2.get(t.lower()):
                out[b.lower()] = recs2[t.lower()]
    return out


def enrich(session, data_dir, cars):
    """给已上市车补品牌官网（缓存 + 只查缺失品牌）。返回 (status, brand_map)。"""
    now = datetime.datetime.now().astimezone().isoformat(timespec="seconds")
    status = {"id": SOURCE_ID, "name": SOURCE_NAME, "url": SPARQL_URL,
              "fetched_at": now, "ok": False, "count": 0, "error": None}
    listed = [c for c in cars if c.get("stage") in ("listed", "on_sale")]
    brands = sorted({c.get("brand") for c in listed if c.get("brand")})
    if not brands:
        status["ok"] = True
        return status, {}
    cache_path = os.path.join(data_dir, "cache", "brand_sites.json")
    cache = _load_cache(cache_path)
    missing = [b for b in brands if b.lower() not in cache]
    if missing:
        fresh = _query_wikidata(session, missing)
        if not fresh:
            log.info("SPARQL 不可用或无结果，改用 wbgetentities 兜底")
            fresh = _query_api_fallback(session, missing)
        if fresh is None:
            status["error"] = "Wikidata 查询失败（SPARQL 限流 + API 兜底失败），沿用缓存"
        else:
            for key, rec in fresh.items():
                cache[key] = dict(rec, fetched_at=now)
            _save_cache(cache_path, cache)
            log.info("Wikidata 品牌官网：新查到 %d 个品牌，缓存共 %d 个",
                     len(fresh), len(cache))
    applied = apply_brand_urls(listed, cache, now)
    status["count"] = applied
    status["ok"] = True
    return status, cache
