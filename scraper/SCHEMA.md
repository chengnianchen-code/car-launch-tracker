# data/cars.json Schema

版本：`schema_version: 5`

v4 → v5 变更：新增 `verification`、`pending`、`pending_date`、`image_source`；所有 HEV/轻混归入 `hybrid`。

v3 → v4 变更：
- 顶层 `miit_batches` 补入文档（v3 已存在但未写入 schema），
  批次条目新增可选 `truncated`（该批乘用车超过 40 款、只保留前 40 款时为 true）；
- 工信部来源改为最近 **10** 批公告（v3 为 9 批：栏目列表新增翻页 paramJson 协议）；
- `Car.miit` 补入文档（v3 已有该字段但未写入 schema）；
- `params.official_url` 的 `kind="brand"` 开始落地：品牌官网来自 Wikidata
  （P856 官方网站，source=`wikidata`）；`sources` 新增 `wikidata` 条目。

v2 → v3 变更：
- `params.energy_type` 由 `nev`（新能源）细分为**能源三分类** `bev`/`hybrid`/`ice`；
  旧数据里的 `nev` 按 `sub_type`/`energy_detail` 自动迁移（bev/phev/reev/fcev
  子类型 → bev 或 hybrid；推导不出则删除该字段，等价"待确认"）。
- `params` 新增可选 `official_url`（官网链接；当时抓不到官方网址，见 SOURCES.md）。
- `TimelineEvent` 新增 `event_kind`（发布会三类）与 `title`（新闻标题原文）。
- 阶段规则新增"月份已过"条款（date=null 的节点按 date_text 的年月判定是否已发生）。

```json
{
  "schema_version": 5,
  "generated_at": "2026-10-30T20:30:00+08:00",
  "sources": [SourceStatus],
  "cars": [Car],
  "miit_batches": [MiitBatch]
}
```

## miit_batches（顶层，可选）

工信部最近 5 批《道路机动车辆生产企业及产品》公告的批次信息，按批次号降序：

```json
{"batch": 411,
 "title": "《道路机动车辆生产企业及产品》（第411批）、……",
 "published_at": "2026-10-16",
 "source_url": "https://www.miit.gov.cn/jgsj/zbys/wjfb/art/2026/art_…html",
 "fetched_at": "2026-10-31T12:00:00+08:00",
 "count": 32,
 "with_photo": 0,
 "truncated": false}
```

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| batch | int | 批次号（如 411） |
| title | string | 公告文章标题原文 |
| published_at | string\|null | 公告发布日期；媒体补充批次暂未知时为 null |
| source_url | string | 工信部公告页或媒体补充页 URL |
| fetched_at | string | 抓取时间（ISO8601） |
| count | int | 本批保留的乘用车条目数（含截断） |
| with_photo | int | 本批有照片的条目数；官方 doc 记录与媒体补充记录分开标注来源 |
| truncated | bool | （可选，v4）本批乘用车超过 40 款、只保留 doc 前 40 款时为 true |
| source_type | string | （可选）`media_report` 表示来源为媒体申报报道合集，不是工信部附件准入行 |

## SourceStatus

每次抓取对每个来源记录一条状态：

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| id | string | 来源 id：`miit`、`autohome`、`autohome_upcoming`、`autohome_params`、`media_sources`、`xchuxing`、`wikidata`（App 均显示为对应中文名） |
| name | string | 中文显示名，如"工信部申报/公告" |
| url | string | 抓取的网址 |
| fetched_at | string | 本次抓取时间（ISO8601） |
| ok | bool | 本次是否成功 |
| count | int | 本次提取的条目数（合并前；`autohome_params` 为成功抓取的车系数） |
| error | string\|null | 失败原因（成功为 null） |

## Car

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| id | string | 稳定 id，由归一化后的 品牌+车型 生成（如 `xiaopeng-monal05`），跨次抓取不变 |
| brand | string\|null | 品牌，如 `小鹏`；识别不出为 null |
| model | string | 车型名（不带年款修饰），如 `MONA L05`。工信部来源为产品型号（如 `LXA6530`） |
| name | string | 展示名 = 品牌 + 车型 |
| image_url | string\|null | 主图原始 URL（无防盗链时直接可用） |
| images | string[] | 图片 URL 列表（备用，与 image_url 可重复） |
| stage | string | 当前阶段，计算规则见下方"阶段规则" |
| next_event | object\|null | 最近的未来节点 `{"type","date","confirmed"}`，App 首页日历用；没有未来节点为 null |
| highlights | Highlight[] | 亮点（官方卖点/价格/续航等，来自标题或正文；App 不再展示，保留兼容） |
| specs | object\|null | 工信部条目的附加信息（可选），含 `vehicle_type`/`company`/`catalog_no` |
| **params** | object\|null | **车辆基本参数**（v2 新增，v3 起 energy_type 为三分类、可含 official_url），结构见下方"params"；查不到时该字段整体省略或为 null |
| timeline | TimelineEvent[] | 宣发时间线，按日期升序 |
| field_sources | object | 字段来源追溯：`{字段名: {source, fetched_at}}`，source 为来源 id |
| series_url | string | （可选）汽车之家车系页/参数配置页链接（如 `https://www.autohome.com.cn/config/series/7231.html`） |
| **miit** | object\|null | （v4 补文档）工信部条目的申报信息，见下方"miit（工信部条目）" |
| verification | object | 审核结果：`status` 为 `verified`/`unverified`/`rejected`，`tier` 为来源等级，`reasons` 为中文原因数组，`checked_at` 为 ISO8601 |
| pending | bool | 是否存在明确且晚于今天的待发布节点 |
| pending_date | string\|null | 最早符合条件的待发布日期（YYYY-MM-DD），否则为 null |
| image_source | object | 图片来源，含 `kind`、来源页 `url`、`fetched_at`；类型可含 `miit_media_article`，媒体图片另带 `watermark` 布尔值 |

## miit（工信部条目，v4 补文档）

来自工信部《道路机动车辆生产企业及产品》公告 doc 的准入条目：

```json
"miit": {"batch": 411,
         "model_code": "CA6500",      // 产品型号（工信部型号，非市场名）
         "product_name": "插电式混合动力多用途乘用车",
         "brand": "长安",              // 商标
         "company": "重庆长安汽车股份有限公司",
         "photo_url": null,
         "common_name": "理想i6"}
```

- `common_name` 可由附件2/3目录补充，保留 `model_code` 等公告原文；目录数值参数记入
  `params`，来源为 `miit_catalog`，带 `source_url` 与 `fetched_at`；
- 显示名优先用“品牌 + 通用名称”，`model` 仍保留公告型号。
- 文章正文核对公告型号后采用的图片记 `photo_url`（相对 `data/` 的本地路径）、
  `photo_label="申报图（媒体转载）"` 和 `image_source`；图片来源链接为文章页。
- 目录匹配须同企业或同商标，且目录完整型号以公告型号开头；多条数值按升序数组
  表示范围/多个值；不能跨企业匹配；
- 公告 doc 本身没有白底图、尺寸、轴距、燃料种类、发动机/电机功率（见 SOURCES.md）；
- `miit.source_type="media_report"` 为媒体文章明确报道的申报车型补充记录；`model_code` 可为空，来源审核等级为 `news`，不得当作官方附件记录；
- 同一型号跨批次重复申报时按批次号更大（更新）的一条保留；
- 尺寸/轴距/功率等参数若将来从申报公示 doc 解析到，进 `params`
  （如 `length_mm`/`wheelbase_mm`/`engine_kw`/`motor_kw`）。

## params（车辆基本参数）

每辆车可有的参数字段（**拿不到的整体省略，不编造**；App 端显示"—"）：

| 字段 | value 类型 | 说明 |
| --- | --- | --- |
| energy_type | string | 能源三分类：`bev`（纯电；燃料电池归此，sub_type=fcev 注明）、`hybrid`（HEV/轻混/插混/增程，sub_type=`hev`/`mhev`/`phev`/`erev` 注明）、`ice`（纯汽油/柴油）；判断不了整字段省略。纯电动 sub_type 不写 |
| energy_detail | string | 能源类型原文（如"纯电动""插电式混合动力""增程式""汽油""油电混合"） |
| official_url | string | （可选）官网链接，见下方"官网链接" |
| length_mm / width_mm / height_mm | int | 车身尺寸（长/宽/高，mm） |
| wheelbase_mm | int | 轴距（mm） |
| battery_kwh | number | 电池容量（kWh）；插混/增程/HEV 也有 |
| curb_weight_kg | number\|number[] | 整车整备质量（目录多型号/配置匹配时为升序值数组） |
| ev_range_km | number\|number[] | 目录纯电动续驶里程（km） |
| motor_kw | number | 电机总功率（kW） |
| displacement_l | number | 发动机排量（L） |
| engine_kw | number | 发动机最大功率（kW） |
| price_text | string | 官方指导价/预售价原文（如"22.98万"） |
| range_km | int | 纯电续航 CLTC（km） |

每个参数一条记录，格式：

```json
"params": {
  "energy_type": {"value": "bev",
                  "source": "autohome_params",
                  "fetched_at": "2026-10-31T10:00:00+08:00",
                  "source_url": "https://www.autohome.com.cn/config/series/7231.html"},
  "length_mm": {"value": 4780, "source": "autohome_params", "fetched_at": "...", "source_url": "..."},
  "energy_detail": {"value": "纯电动", "source": "autohome_params", "fetched_at": "...", "source_url": "..."}
}
```

- `source`：来源 id（`autohome_params`、`miit`、`miit_catalog`、`xchuxing` 或 `wikidata`）；
- `fetched_at`：该值抓取时间（ISO8601）；
- `source_url`：出处链接（车系参数页或工信部文章页）。
- **约定：查不到的字段整个省略**（params 里没有该 key），不用 `value=null`。
  例外：合并时新值本身为 null/"-"/"暂无" 同样视为空，不覆盖已有值。

### params 合并规则

- 多来源 / 多次抓取合并：**空值永不覆盖已有值**；新抓到的非空值补上去。
- 新值非空且与已有值不同 → 覆盖并更新 `fetched_at`；完全相同 → 保持原 `fetched_at` 不变。
- 每次运行 main.py 先读取上一次 `data/cars.json` 的 params 做垫底，再合并本次新抓的值，
  因此"以后查到就更新上去"自动生效；手动编辑在 App 端（字段级覆盖），与这里无关。

### 官网链接 official_url（可选）

```json
"official_url": {"value": "https://www.bmw.com.cn/5series/",
                 "kind": "model",            // "model"=车型官网页 | "brand"=品牌官网
                 "source": "autohome_params",
                 "fetched_at": "2026-10-31T10:00:00+08:00",
                 "source_url": "https://www.autohome.com.cn/config/series/7231.html"}
```

- **只记录真实抓到的网址**（来源数据里的官网字段/链接），绝不拼猜域名；
  优先车型官网页（kind=model），拿不到退品牌官网（kind=brand），
  都没有则整个字段省略。
- **kind="brand" 来源（v4 起落地）**：Wikidata 品牌实体的 P856 官方网站
  （`source="wikidata"`，`source_url` 为该品牌的 Wikidata 实体页），
  只给已上市车（listed/on_sale）按品牌补；品牌名匹配到多个不同实体
  （有歧义）不填；同一实体的多个官网（区域版本）优先 .cn/.com.cn
  域名、否则取第一个（都是真实官网）。SPARQL（标签/别名精确匹配）优先，
  失败/无结果时用 zhwiki 词条名兜底（wbgetentities，含"品牌+汽车"变体），
  结果缓存 data/cache/brand_sites.json。
- 车型官网页：汽车之家车系页/品牌页/参数接口都不提供官方网址
  （调查见 SOURCES.md），目前 kind="model" 仍全部省略。

### stage / timeline.type 枚举（宣发流程顺序）

`miit`（工信部申报/公告）→ `official_images`（官图/曝光/谍照）→ `teaser`（预热）→
`launch_event`（发布/发布会/首发/亮相）→ `presale`（预售/预订/盲订）→ `listed`（上市）→ `on_sale`（开售/交付）

标题语义 → 节点类型的映射（汽车之家来源）：
- 含"官图/曝光/谍照" → `official_images`
- 含"预热" → `teaser`
- 含"发布/发布会/首发/亮相" → `launch_event`
- 含"预售/开启预订/开启预定/盲订" → `presale`（"预售价"是价格说法，不算事件）
- 含"上市" → `listed`
- 含"开售/交付" → `on_sale`

一个标题可产生多个节点，如"已开启预订…将于9月23日上市" →
`presale`（date=null, confirmed=false）+ `listed`（9月23日, confirmed=true）。

### 阶段规则（stage 计算，App 端按同一规则）

1. **已发生节点** = `date <= 今天`，或 `date=null` 且 `date_text` 不含"将于"
   （如"X上市"是完成态；"将于11月上市"这类未来意图的 date_text 含"将于"）。
   存在已发生节点时，`stage` = 其中流程最靠后（枚举序最大）的类型。
1b. **月份已过修正**（v3）：`date=null` 但 `date_text` 能解析出"年月"且该月
   已完全过去（**月末 < 今天**）→ 视为已发生，`stage` 相应前进。
   例：吉利银河TT"2026年9月 · 将于9月上市"到了 10 月 31 日 → 已上市（listed）；
   "将于11月上市"在 10 月 → 11 月未到，仍是未来节点（预热中）。
   年缺失时按今天所在年推断；"明年/去年"、以及完成态且月份比今天晚
   （如今天 1 月、文本"12月上市"→ 去年 12 月）按语义补正。
2. **全部节点未发生**时，取日期最早的未来节点（date=null 的未来节点排最后）的类型 T，
   `stage` = T 的前一合理状态（PRE_STAGE）：
   - 未来 `on_sale` → `listed`（开售前已上市）
   - 未来 `listed` → `teaser`（"将于X日上市"= 预热中）
   - 未来 `presale` → `launch_event`
   - 未来 `launch_event` → `teaser`
   - 未来 `teaser` → `official_images`
   - 未来 `official_images` → `miit`
3. 无节点 → `stage = null`。

### next_event

`{"type", "date", "confirmed"}`：日期最近的未来节点；date 可能为 null
（如"将于11月上市"只知道月份）。App 首页日历按它标"发布会/预售/上市"提醒。

### TimelineEvent

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| type | string | 同上枚举 |
| date | string\|null | `YYYY-MM-DD`。只有"本月/Q4"等模糊说法或日期未标注时为 null |
| date_text | string | 原文（如"2026年10月 · 将于10月26日上市"） |
| confirmed | bool | 日期为原文明确给出为 true；推测/未确认为 false |
| source | string | 来源 id |
| source_url | string | 出处链接（文章/公告页；拿不到文章链接时用日历页并在 note 注明） |
| fetched_at | string | 抓取时间（ISO8601） |
| note | string | 备注（批次号、公告/申报公示、日期缺失说明等） |
| **event_kind** | string\|null | **发布会三类**（v3，可选）：`presale_event`（预售/预售发布会）、`tech_event`（技术发布会/技术日/科技日/技术品鉴会）、`launch_event_conf`（上市/上市发布会）；不属于三类为 null |
| **title** | string | （v3，可选）新闻标题原文（如"魏牌高山8 HEV将于10月26日上市 预售27.58万起"） |

### event_kind 映射（汽车之家标题）

- `presale` 节点（预售/预订/盲订/预售发布会）→ `presale_event`
- `listed` 节点（上市）→ `launch_event_conf`
- `launch_event` 节点：标题含"技术发布会/技术日/科技日/技术品鉴" → `tech_event`；
  含"上市发布会" → `launch_event_conf`；含"预售发布会" → `presale_event`；
  其余（纯"发布/亮相/首发"）→ null
- `miit`/`official_images`/`teaser`/`on_sale` 节点 → null（不属于三类）

### Highlight

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| title | string | 标题（如"价格"、"续航"，或原文片段） |
| detail | string\|null | 详情（如"预售27.58万起"、"1310km"） |
| source | string | 来源 id |
| fetched_at | string | 抓取时间 |

## 约定

- **不编造**：拿不到的字段留空（null / []）；日期模糊时 `date=null` 且 `confirmed=false`。
- **图片**：直接使用原始 URL（已实测 *.autoimg.cn 无 Referer 防盗链）。如未来某来源有防盗链，
  可下载到 `data/images/` 并在条目里加 `local_image` 字段（相对 data/ 的路径，如 `images/xxx.jpg`）。
- **合并**：不同来源的同款车按"归一化 品牌+车型"合并（去空格/大小写/全半角/年款修饰/品牌前缀重复）。

新出行小节配图的 `image_source.kind` 为 `xchuxing_article`，url 指向文章。明确到日的同类跨来源节点可带 `also_reported` 数组，保留其他来源的 source、source_url 和 fetched_at。

## status.json
顶层 generated_at 是状态文件生成时间。miit_pending 保留最新批次、缺项和补图入口。可选 last_update 内的 started_at / finished_at 表示本次尝试的起止时间，data_generated_at 取自实际提供给手机的 cars.json。trigger 为 scheduled / catchup / manual。status 为 ok / partial / failed / rolled_back。total_cars、prev_total_cars、delta_cars 统计全部记录，added_count、removed_count 为已核实 ID 的增减数；added_ids 和 added_names 同序，最多 20 项。sources_ok、sources_total、failed_sources 是本次尝试的来源统计。error 记录失败原因，backup_path 指向上一版备份。

公网模式（XINCHE_PUBLIC_MODE=1）下，miit_pending.helper_path 为 null，顶层 checked_at 记录本次巡检完成时间。业务内容不变时只发布 status.json，last_update.data_generated_at 仍对应线上保留的 cars.json，App 取 checked_at 和车辆生成时间中较新者判断新鲜度。
