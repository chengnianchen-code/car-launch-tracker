# data/cars.json Schema

版本：`schema_version: 1`

```json
{
  "schema_version": 1,
  "generated_at": "2026-10-30T20:30:00+08:00",
  "sources": [SourceStatus],
  "cars": [Car]
}
```

## SourceStatus

每次抓取对每个来源记录一条状态：

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| id | string | 来源 id，如 `miit`、`autohome` |
| name | string | 中文显示名，如"工信部申报/公告" |
| url | string | 抓取的网址 |
| fetched_at | string | 本次抓取时间（ISO8601） |
| ok | bool | 本次是否成功 |
| count | int | 本次提取的条目数（合并前） |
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
| stage | string | 当前阶段，见下方枚举 |
| highlights | Highlight[] | 亮点（官方卖点/价格/续航等，来自标题或正文） |
| specs | object\|null | 参数（可选）。工信部来源含 `vehicle_type`/`company`/`catalog_no` |
| timeline | TimelineEvent[] | 宣发时间线，按日期升序 |
| field_sources | object | 字段来源追溯：`{字段名: {source, fetched_at}}`，source 为来源 id |
| series_url | string | （可选）汽车之家车系页链接 |

### stage / timeline.type 枚举（宣发流程顺序）

`miit`（工信部申报/公告）→ `official_images`（官图/亮相/首发）→ `teaser`（预热）→
`launch_event`（发布会）→ `presale`（预售/预订）→ `listed`（上市）→ `on_sale`（开售/交付）

### TimelineEvent

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| type | string | 同上枚举 |
| date | string\|null | `YYYY-MM-DD`。只有"本月/Q4"等模糊说法或日期未标注时为 null |
| date_text | string | 原文（如"2026年10月 · 将于10月26日上市"） |
| confirmed | bool | 日期为原文明确给出为 true；推测/未确认为 false |
| source | string | 来源 id |
| source_url | string | 出处链接（文章/公告页） |
| fetched_at | string | 抓取时间（ISO8601） |
| note | string | 备注（批次号、公告/申报公示、日期缺失说明等） |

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
