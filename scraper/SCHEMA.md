# data/cars.json Schema

版本：`schema_version: 3`

v2 → v3 变更：
- `params.energy_type` 由 `nev`（新能源）细分为**能源三分类** `bev`/`hybrid`/`ice`；
  旧数据里的 `nev` 按 `sub_type`/`energy_detail` 自动迁移（bev/phev/reev/fcev
  子类型 → bev 或 hybrid；推导不出则删除该字段，等价"待确认"）。
- `params` 新增可选 `official_url`（官网链接；目前抓不到官方网址，见 SOURCES.md）。
- `TimelineEvent` 新增 `event_kind`（发布会三类）与 `title`（新闻标题原文）。
- 阶段规则新增"月份已过"条款（date=null 的节点按 date_text 的年月判定是否已发生）。

```json
{
  "schema_version": 3,
  "generated_at": "2026-10-30T20:30:00+08:00",
  "sources": [SourceStatus],
  "cars": [Car]
}
```

## SourceStatus

每次抓取对每个来源记录一条状态：

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| id | string | 来源 id：`miit`、`autohome`、`autohome_upcoming`、`autohome_params`（App 均显示为对应中文名） |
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

## params（车辆基本参数）

每辆车可有的参数字段（**拿不到的整体省略，不编造**；App 端显示"—"）：

| 字段 | value 类型 | 说明 |
| --- | --- | --- |
| energy_type | string | **能源三分类**（v3）：`bev`（纯电；燃料电池归此，sub_type=fcev 注明）、`hybrid`（插混/增程，sub_type=`phev`/`erev` 注明）、`ice`（燃油；HEV 油电混合 sub_type=`hev`，轻混不写）；判断不了整字段省略（App 显示"待确认"）。纯电动 sub_type 不写 |
| energy_detail | string | 能源类型原文（如"纯电动""插电式混合动力""增程式""汽油""油电混合"） |
| official_url | string | （可选）官网链接，见下方"官网链接" |
| length_mm / width_mm / height_mm | int | 车身尺寸（长/宽/高，mm） |
| wheelbase_mm | int | 轴距（mm） |
| battery_kwh | number | 电池容量（kWh）；插混/增程/HEV 也有 |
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

- `source`：来源 id（`autohome_params` 或 `miit`）；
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
- **现状**：汽车之家车系页/品牌页/参数接口都不提供官方网址（调查见 SOURCES.md），
  目前所有车都省略该字段；将来来源提供后按上述格式补上即可。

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
