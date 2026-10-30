# 数据来源说明

## 1. 工信部（source id: `miit`）— 申报公示/公告

**用的什么**
- 栏目列表接口：`https://www.miit.gov.cn/api-gateway/jpaas-publish-server/front/page/build/unit`
  （`parseType=buildstatic&pageType=column`，装备工业一司"文件发布"栏目
  `https://www.miit.gov.cn/jgsj/zbys/wjfb/index.html`）。
- 文章正文接口：同一 endpoint（`parseType=build&pageType=article&tagId=文章正文2`）。
- 数据本体：文章附件的 Word 文档《道路机动车辆生产企业及产品》（第 N 批）.doc，
  下载后用 macOS 自带 `textutil` 转文本，解析"第一部分 产品准入 → 一、汽车生产企业"表格
  （单元格以 `\x07` 分隔：企业名称/目录序号/商标/产品名称/产品型号）。

**为什么**
- miit.gov.cn 首页有加速乐（jsl）反爬脚本，直接抓 HTML 不稳定；
  但上述两个 JSON 接口带普通 UA + Referer + `X-Requested-With: XMLHttpRequest`
  即可稳定访问（实测 2026-10 多次成功）。
- 列表里同时识别两类文章：**公告**（《道路机动车辆生产企业及产品》（第411批））
  与 **申报公示**（关于《道路机动车辆生产企业及产品公告》（第N批）……拟发布内容的公示），
  各取最新一篇解析。

**拿不到的字段**
- `.doc` 内只有 企业/商标/产品名称/产品型号，**没有外观图、没有尺寸/续航等参数**；
  车型名是产品型号（如 `LXA6530`）而非市场名（如"理想M9"），两者无法自动对应，
  因此工信部条目与媒体条目按"品牌+车型"归一化后通常不会合并（如实分开展示）。
- 图片需要的话由媒体来源补充（见下）。

## 2. 汽车之家（source id: `autohome`）— 上市新车日历

**用的什么**
- `https://www.autohome.com.cn/newbrand/`（gb2312 编码的单页年度上市日历，约 820KB）。
  按 `<dl class="all-list">` 分月（2026-01 至今），每月内 `<dd class="carinfo">` 一条：
  文章链接、图片（`data-src`）、标题（`span.title`）、车系页链接。
- 标题本身携带全部关键信息，例如：
  `魏牌高山8 HEV将于10月26日上市 预售27.58万起 2.0T+双电机混动`
  从中解析：品牌+车型名、上市/预售日期、价格、续航等亮点、原文链接。
- 图片使用 `*.autoimg.cn` 原始 URL。**已实测无 Referer 防盗链**（curl 不带 Referer
  直接 200），手机 App 可直接加载，无需下载到 data/images/。
  `data-src` 里的 200x0 缩略图会替换为 640x0 大图。
- 只保留最近 4 个月的条目（页面含整年；参数 `RECENT_MONTHS` 可调）。

**拿不到的字段**
- 已上市但标题未标日期的条目：`date=null`、`confirmed=false`，
  月份来自日历分组（"2026年10月"），备注里说明。
- 品牌词典未覆盖的品牌：`brand=null`，车型名从标题尽力提取。
- 参数（尺寸/功率等）不在日历页上，需要时可另抓车系页（暂未做）。

## 3. 懂车帝（未采用）

- `https://www.dongchedi.com/newcar` 返回 0 字节；搜索接口
  `motor/searchapi/search_content` 返回的是内容流（文章/视频卡片），不是结构化日历；
  `motor/pc/car/rank_data` 是关注度排行榜，无上市日期。
- 未找到公开可用的新车上市日历接口，因此本期不抓懂车帝，仅用汽车之家一家媒体来源。

## 请求礼仪

- 所有请求统一 UA（桌面 Chrome），间隔 ≥1.5 秒，超时 20 秒，失败重试 2 次（退避 2/4 秒）。
- 每次抓取约 6–10 个请求（工信部 4–6 个 + 汽车之家 1 个），对目标站点压力很小。
