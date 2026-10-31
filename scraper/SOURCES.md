# 数据来源说明

## 审核机制

- 每次写 `data/cars.json` 前，`verify.py` 会审核车型名、来源、事件日期和图片。名称像新闻标题碎片（过长、含新闻动作/时间词或合集词）会拒绝；工信部条目标为官方来源，汽车之家新车日历与车系库分别单独标级，只有新闻稿的车标为未核实，App 不应展示。
- 事件日期须在 2020 年到今天后 400 天内，越界事件会移除并记原因。只有明确的未来预售/预热/发布会/上市等日期才设置 `pending=true` 和 `pending_date`；最早未来事件写入 `next_event`。
- 预售、预热等阶段若日期已过，车系库有在售价格或在售状态就改成已上市，否则拒绝。工信部条目还要求品牌和型号不为空。
- 车图优先取汽车之家车系页 `__NEXT_DATA__` 的透明 PNG，其次取车系库图；日历 PNG 保留，新闻配图不采用。车系 JSON 缓存 7 天，按 `PoliteSession` 限速；验证可用 `python scraper/verify.py --no-net` 完全离线运行。

## 1. 工信部（source id: `miit`）— 申报公示/公告

**用的什么**
- 栏目列表接口：`https://www.miit.gov.cn/api-gateway/jpaas-publish-server/front/page/build/unit`
  （`parseType=buildstatic&pageType=column`，装备工业一司"文件发布"栏目
  `https://www.miit.gov.cn/jgsj/zbys/wjfb/index.html`）。
- **翻页（任务4B 新发现）**：单页只显示最近约 20 条（第 402 批公告在第二页）；
  翻页协议是页面 page.js 的 `paramJson={"pageNo":N,"pageSize":24}`
  （栏目总条数 502，页码控件 attrs 里可见），直接传 pageNo/page/p 等参数无效。
  抓前 3 页按批次号去重后取最近 **10** 批（当前 402–411）。
- 文章正文接口：同一 endpoint（`parseType=build&pageType=article&tagId=文章正文2`）。
- 数据本体：文章附件的 Word 文档《道路机动车辆生产企业及产品》（第 N 批）.doc，
  下载后用 macOS 自带 `textutil` 转文本，解析"第一部分 产品准入 → 一、汽车生产企业"表格
  （单元格以 `\x07` 分隔：企业名称/目录序号/商标/产品名称/产品型号）。
- **单批 40 款上限（任务4B）**：乘用车超过 40 款的批次只保留 doc 准入表最前面的
  40 款（批次信息里记 `truncated: true`）。公告 doc 是本地解析（不产生额外网络
  请求），上限是为控制数据体量、避免个别大批次刷屏；若将来接入按型号逐个请求
  参数的来源（如申报公示详情），该上限同时控制请求量。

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

**基本参数（params，实测 2026-10-31 第411批公告 doc）**

**免验证码目录附件补充（2026-10-31）**

- 公告文章正文除附件1外还可能提供附件2《享受车船税减免优惠的节约能源 使用新能源汽车车型目录》和附件3《减免车辆购置税的新能源汽车车型目录》。`miit.py` 取文章正文附件链接，`miit_catalog.py` 按批次下载缓存至 `data/downloads/miit_catalog/<批次>/`，以 `textutil` 转文本，只解析插混/纯电乘用车及节能乘用车表；公交、客货车和专用车表不纳入。
- 表格解析会沿用 Word 合并单元格续行的企业名称和商标；空值仍按原列处理。附件有商标列时，去掉商标末尾“牌”后须与公告品牌一致；企业必须一致。附件型号须以公告型号开头，且型号前缀后的字符不能是数字，避免短型号误命中更长型号。多条匹配只有在规范化后得到唯一通用名称时才写入名称和参数；多名称结果不确定时全部跳过。数值对唯一名称的匹配记录按升序合并（单个值仍为数字）。通用名称保存在 `miit.common_name`，公告原始型号/产品名称不覆盖；参数 source 为 `miit_catalog`，`source_url` 指向工信部公告文章页。
- `main.py` 将每次运行的逐批覆盖数写入 `data/logs/coverage.json`，并在日志末尾打印。该统计分别记录乘用车总数、有通用名称、整备质量、电池能量、排量、媒体照片的数量及字段来源。
- 媒体申报图只在普通搜索结果找到汽车之家/懂车帝/太平洋汽车文章，且文章正文出现公告型号后才采用；图片须从该文章的 `og:image` 正常获取，下载到 `data/images/miit_news/`，并标注“申报图（媒体转载）”。媒体照片尝试上限为 60 个普通请求、相邻请求至少 1.5 秒；访问失败/反爬响应不重试、不绕过，照片保持空值。每次运行实得请求/核验文章/图片数记在工信部来源状态 `miit_news`。
- 新逻辑用合成 `\x07` 表格样例单测；附件下载和文本缓存不会写入 git。
- 本次缓存附件离线重应用（2026-10-31，最近 10 批 402–411，共 533 条当前输出乘用车记录）覆盖如下。列为：乘用车数 / 有通用名称 / 有整备质量 / 有电池能量 / 有排量 / 有照片。照片数包含已有工信部图片；本轮媒体申报图新增为 0。严格匹配和歧义跳过使目录字段覆盖数低于旧版；覆盖数据来自 `data/logs/coverage.json`。

  | 批次 | 乘用车 | 通用名称 | 整备质量 | 电池 | 排量 | 照片 |
  | --- | ---: | ---: | ---: | ---: | ---: | ---: |
  | 411 | 32 | 20 | 23 | 19 | 18 | 25 |
  | 410 | 51 | 18 | 18 | 17 | 15 | 0 |
  | 409 | 54 | 10 | 10 | 10 | 9 | 0 |
  | 408 | 77 | 10 | 10 | 5 | 7 | 0 |
  | 407 | 65 | 4 | 4 | 1 | 4 | 0 |
  | 406 | 52 | 3 | 3 | 2 | 1 | 0 |
  | 405 | 37 | 5 | 5 | 2 | 4 | 0 |
  | 404 | 44 | 11 | 11 | 9 | 5 | 0 |
  | 403 | 39 | 4 | 4 | 3 | 1 | 0 |
  | 402 | 82 | 16 | 16 | 2 | 9 | 0 |
  | **合计** | **533** | **101** | **104** | **70** | **73** | **25** |

  媒体图片检索发出 20 次普通请求，核验文章 0 篇、下载照片 0 张、失败请求 0 次。402批附件3和403批附件2下载成功但 `textutil` 未生成文本（报告文档格式不兼容），这两附件未贡献参数；其余成功解析的附件覆盖见上表。参数未命中时保持缺失，不作推算。

**官方车辆查询系统（2026-10-31 任务5A）**

- 新入口：`https://service.miit-eidc.org.cn/miitxxgk/gonggao/xxgk/index?querylb=cp`。
  型号列表 POST `doCpQueryByeOne`，表单 `querylb=cp&querydata=<型号>&pageSize=10&pageNum=1`，
  带浏览器 UA、Origin、Referer，可返回 JSON `cpList`。实测查询 `LXA6512` 返回 HTTP 200、
  两条理想车型（gid/pc/dataTag/clxh 均可用）。
- 参数页 `queryCpData?dataTag=Z&gid=ABE75236&pc=406` 的普通 GET 实测 HTTP 200，
  但正文是标题“访问行为验证”的滑块验证 HTML（6971 字节），不是参数数据。未提交或伪造
  `NECaptchaValidate`；不绕过验证码/WAF。未能取得参数 HTML，因此本次未写入官方参数。
- 未对 `getPic` 发起批量下载：参数页未通过正常前端验证，无有效前端会话/token；照片结果
  不能确认。本次工信部图仍留空。后续可在正常浏览器完成滑块后，同会话按少量车型获取参数，
  再用 `getPic` 验证照片；列表接口已确认可作型号定位入口。
- 请求量：2 次验证请求（一次列表 POST、一次参数页 GET）；没有扩大到最近批次全量。

**参数补充更新（2026-10-31 任务5A3）**

- 请求按正常浏览器会话执行：先 GET `INDEX_URL` 接收 Cookie，再 POST `doCpQueryByeOne`；
  使用 Chrome UA、Origin、Referer 和 `X-Requested-With`。不伪造 `NECaptchaValidate`，
  参数页若要求滑块验证，必须由正常前端流程完成后再取数据。
- 参数解析增加真实页面分开的 `外形尺寸长/宽/高`、`轴距`、`整备质量`、`排量`、
  `发动机功率`、`燃料种类`字段；单字段尺寸会分别进入 `length_mm/width_mm/height_mm`。
  示例车型 LXA6512REEVX12 的已知实测值为 5135×2000×1800 mm、轴距 3045 mm。
- `MAX_LOOKUPS` 上限提高到 30，`PoliteSession` 请求间隔为 1.5 秒；已有非空值不覆盖。
- 解析单测覆盖分字段 HTML 和旧式整格尺寸 HTML。当前网络无法取得真实详情响应：本机
  先 GET 入口返回 nginx 403（548 字节），随后列表 POST 也返回 nginx 403（548 字节）；
  入口 403 1 次、列表 403 1 次、成功 0 次。因此没有真实参数 HTML fixture，也没有本次
  新写入的 EIDC 参数；`data/cars.json` 不因失败请求而改写。测试 fixture 是离线结构样例，
  不能冒称真实响应。待官方入口在正常会话可用时，再保存脱敏详情 HTML 并重跑最多 30 款。
- `getPic` 本次未请求（列表入口失败），照片成功/失败均未测；后续详情参数可取时，
  仅在响应内容确为图片时记录照片地址。

- **实测：公告 doc（《道路机动车辆生产企业及产品》（第411批））没有**
  外形尺寸/轴距/燃料种类/排量/功率/电池等字段——全文检索"外形尺寸/轴距/燃料种类/
  排量/电动机/储能装置/峰值功率"均为 0 次命中；正文只有产品准入表
  （企业名称/目录序号/商标/产品名称/产品型号）与变更扩展清单。
  因此工信部条目目前能解析的 params 只有：
  - `energy_type`/`energy_detail`：由**产品名称**推断能源三分类
    （"纯电动/燃料电池"→bev、"插电式/增程"→hybrid、"混合动力"→ice+hev）；
    产品名称不含能源类型词（如普通"多用途乘用车"）时公告 doc 没有燃料种类信息，
    `energy_type` 留空（不编造）。
  - 其余参数字段一律省略（App 显示"—"）。
- 申报公示 doc（《…拟发布内容的公示》）版式里才有 外形尺寸/轴距/燃料种类/发动机排量功率/
  电动机峰值功率/储能装置 等明细。解析器 `miit.extract_doc_params` 已按该版式编写
  （用合成样例做单测），但目前线上抓不到申报公示（见下方调查记录），
  一旦公示 doc 出现在可访问的列表里会自动解析。

**申报公示的调查记录（2026-10-30）**

用户最关心的"申报公示"（关于《道路机动车辆生产企业及产品公告》（第N批）拟发布内容的公示，
一般一批几百款新车）目前线上抓不到，查过以下位置：

- 文件发布栏目（wjfb，当前解析来源）：2026 年列表仅见公告（403–411 批），无申报公示；
- 文件公示栏目（/zwgk/wjgs/）：仅 2 条其他行业公示，无汽车申报；
- 汽车工业栏目（qcgy）：申报公示历史上发布在这里（站内搜索命中 2021 年第 342 批，
  URL 为 /jgsj/zbys/qcgy/art/...），其栏目列表 API 当时翻页参数不明
  （p/page/pageIndex/pg/pageNo/pn 均返回第一页）；任务4B 发现正确协议
  `paramJson={"pageNo":N}` 后翻到第 2 页复查，2026-04 起仍无申报公示；
- 站内搜索 API：搜"拟发布内容的公示"仅 1 条 2021 年旧文；搜"第412批" 0 条——
  搜索索引不收录 2026 年新文章。

`miit.py` 已同时匹配"公告"与"申报公示"两种标题模式，一旦申报公示出现在 wjfb
列表（或可访问的任何栏目列表）就会自动解析（note 中标明"申报公示"）。
后续可尝试的方向：qcgy 栏目翻页参数、装备工业一司页面其他 widget、或改用
媒体转载的申报信息（未做）。

**任务4B 白底图/尺寸参数来源探查（2026-10-31，共 13 次请求，每个候选 ≤3 次）**

目标：找到能按批次给出乘用车型号 + 白底照片 + 外形尺寸/轴距/整备质量/燃料种类
的来源。结论：**都没找到**，以下全部记录在案：

- **工信部公告查询平台 app.miit-eidc.org.cn**（官方车辆公告查询，按批次列车型、
  有白底照片和参数）：✗ 无法使用。HTTPS 证书校验失败（exit 60），加 `-k` 后
  返回 **502 Bad Gateway**（源站故障/关停）。未绕过、未硬试。
- **357 汽车网 cn357.com**（公告数据库镜像，按批次列车型/照片/参数）：✗
  http/https 均连接被服务器关闭（empty reply，exit 52），疑似封禁或停运。
- **中国汽车网 chinacar.com.cn**：✗ 首页返回"网站整改中，暂时无法访问"页面
  （http 200 但内容是整改公告）。
- **汽车公告网 qichegonggao.com**：✗ 域名不可达（TLS/连接失败）。
- **申报公示 doc（含白底照片与全部参数，本可一并解决）**：✗ 2026 年不在任何
  可访问栏目里（wjfb 第 1–2 页、qcgy 第 1–2 页均无；4A 已查站内搜索不收录）。
- **公告 doc 附件本身**：✗ 只有准入表，无照片无参数（4A 已实测第 411 批全文
  检索 0 命中；本批抽检确认文章正文除 doc 外无任何链接/图片）。

因此按任务约定走降级方案：工信部条目保留 批次/型号/产品名称/商标/企业，
白底图与尺寸参数一律 null/省略（App 用占位图），如实说明。申报公示解析器
`extract_doc_params` 与单测保留，公示 doc 一旦可访问即自动生效。

## 2. 汽车之家（source id: `autohome`）— 上市新车日历

**用的什么**
- `https://www.autohome.com.cn/newbrand/`（gb2312 编码的单页年度上市日历，约 820KB）。
  按 `<dl class="all-list">` 分月（2026-01 至今），每月内 `<dd class="carinfo">` 一条：
  文章链接、图片（`data-src`）、标题（`span.title`）、车系页链接。
- 标题本身携带全部关键信息，例如：
  `魏牌高山8 HEV将于10月26日上市 预售27.58万起 2.0T+双电机混动`
  从中解析：品牌+车型名、上市/预售日期、价格、续航等亮点、原文链接。
- 时间线节点带 `event_kind`（发布会三类：预售/技术/上市，映射见 SCHEMA.md）
  与 `title`（新闻标题原文）；`source_url` 用文章链接（日历页自带，
  无需逐篇抓文章页）。
- 图片使用 `*.autoimg.cn` 原始 URL。**已实测无 Referer 防盗链**（curl 不带 Referer
  直接 200），手机 App 可直接加载，无需下载到 data/images/。
  `data-src` 里的 200x0 缩略图会替换为 640x0 大图。
- 只保留最近 4 个月的条目（页面含整年；参数 `RECENT_MONTHS` 可调）。

**拿不到的字段**
- 已上市但标题未标日期的条目：`date=null`、`confirmed=false`，
  月份来自日历分组（"2026年10月"），备注里说明。
- 品牌词典未覆盖的品牌：`brand=null`，车型名从标题尽力提取。
- 参数（尺寸/功率等）不在日历页上，需要时可另抓车系页（暂未做）。

## 3. 汽车之家（source id: `autohome_upcoming`）— 即将上市日历

**用的什么**
- 与来源 2 同一个页面 `https://www.autohome.com.cn/newbrand/`：页面底部
  `<div class="coming">` 区块列出未来日期的上市排期（日期 + 车名 + 文章链接 + 图片），
  实测 10 条、覆盖到 11 月底（如"2026年11月3日 银河星耀6"）。
- 条目生成 `listed` 未来节点（date=页面日期、confirmed=true），
  stage 由统一规则算出（teaser 预热中），App 首页日历按 next_event 展示。
- 与来源 2 按"品牌+车型"合并（如 smart精灵#2：10月12日首发 + 11月5日上市合并为一条）。
- 月末（28 日及以后）的日期可能为"月内上市"占位，note 中说明。

**拿不到的字段**
- 日历区块只有车名和日期，无价格/亮点；无品牌的车型名（如"亚洲龙"）brand=null。
- 页面只排到未来一个月左右；更远的排期尚未发布（/newbrand/202612/ 目前 404）。

## 4. 汽车之家（source id: `autohome_params`）— 车系基本参数

**用的什么**
- 公开 JSON 接口 `https://www.autohome.com.cn/web-main/car/param/getParamConf?mode=1&site=1&seriesid=<车系id>`
  （实测 2026-10：普通 UA 即可，无需登录/签名）。车系 id 从已有 series_url
  （`/config/series/<id>.html`）提取。
- 接口一次返回车系的 年款筛选、参数行定义（titlelist）与全部款型
  （datalist，含 `paramconflist`），**值为明文 JSON**，无字体反爬。

**为什么不用参数配置页 HTML**
- 桌面旧版 `car.autohome.com.cn/config/series/{id}.html` 与新版
  `www.autohome.com.cn/config/series/{id}.html`（Next.js SPA）都有字体反爬：
  参数值用私有字体渲染（HTML 里是空 `<span class='hs_kw…'>`），直接解析是乱码/空值。
- `m.autohome.com.cn` / `car.m.autohome.com.cn` 的参数页 301/307 回桌面版。
- SPA 取数接口在 `car-web-api.autohome.com.cn`，其响应与前端 JS 混淆且带签名逻辑，
  但同一数据经由 `www.autohome.com.cn/web-main/` 反代的同名接口**明文返回**。
  从 SPA 前端 JS chunk（`carparams-*.js`）定位到 `/car/param/getParamConf`，
  `mode=1&site=1`（site：车系页=1，款型页=2），实测明文可用。

**取款型规则**
- 取 datalist 中**第一个 `specstatus==20` 的款型**（在售/即将销售；API 默认按
  年款新→旧、款型低→高排序）；没有 20 取第一个 30；再没有取第一条。
  车系各款型尺寸/电池容量可能不同，取的是排序第一的款型（通常为最新年款入门版）。
- 字段按"组名+条目名"匹配（如 [发动机] 排量(L)），不硬编码 titleid——
  titleid 随车系动力类型变化（燃油车系没有 [电动机] 组）。

**字段与换算**
- `energy_type` 由"能源类型"原文推导**能源三分类**（schema v3）：
  纯电动/换电→bev（sub_type 不写）、燃料电池→bev/fcev、
  插电式混合动力→hybrid/phev、增程式→hybrid/erev、
  油电混合→ice/hev、汽油/柴油（含轻混）→ice；原文记入 `energy_detail`。
  旧数据里的 `nev` 每次运行时按 sub_type/energy_detail 自动迁移（见 SCHEMA.md）。

**官网链接（official_url）调查记录（2026-10-31）**

- 计划为每辆车补 `params.official_url`（车型页优先、退品牌官网），但实测
  汽车之家当前可访问的数据里**没有官方网址字段**：
  - 参数接口 getParamConf 的返回（titlelist/datalist/bread）只有 autohome
    内部的 baikeurl 等链接，无官网字段；
  - 车系 SPA 页（www.autohome.com.cn/config/series/{id}.html）与经典参数页
    （car.autohome.com.cn/config/series/{id}.html）HTML 中无任何外部官网链接
    （唯一"官网"字样是 autohome 自己的 meta description）；
  - 品牌页 car.autohome.com.cn/brand/{id}/、www.autohome.com.cn/brand/{id}/
    均 404；品牌主页 www.autohome.com.cn/{id}/ 也无官网链接。
- 因此按 schema 约定"都没有就省略"：`official_url` 的 kind="model" 全部省略；
  kind="brand"（品牌官网）由 Wikidata 补充，见第 6 节。
- 尺寸：优先 [车身] 长度/宽度/高度/轴距(mm)，缺省回退"长*宽*高(mm)"拆分；
  排量 [发动机] 排量(L)、发动机功率 [发动机] 最大功率(kW)、电机 [电动机] 电动机总功率(kW)、
  电池 [电池/充电] 电池能量(kWh)、续航 CLTC纯电续航里程(km)、价格 厂商指导价(元)原文。
- 插混/增程/HEV 同时有发动机+电机+电池，全部记录；值为 "-"/"暂无" 的字段整体省略。

**拿不到的字段**
- 无 `series_url` 的条目（"即将上市"日历里 9 辆 + 工信部条目）没有车系 id 可抓，
  参数暂缺。试过车系搜索接口 `/web-main/car/search/searchcar`（从 SPA chunk 定位），
  但实测它忽略 keyword 参数（总是返回热门车系列表），无法按名找车系，未采用。
- 缓存：参数页响应缓存到 `data/cache/autohome_params_<id>.json`（.gitignore 已排除），
  7 天内不重复抓；超期自动刷新。全量抓取时间预算 12 分钟，超时跳过低优先级车系
  （无未来事件且近 90 天无节点），日志打印统计。

## 5. 懂车帝（未采用）

- `https://www.dongchedi.com/newcar` 返回 0 字节；参数页
  `/auto/params-carIds-x-<id>` 与车系页 `/auto/series/<id>` 都 302 到
  login-required（需登录）；搜索接口 `motor/searchapi/search_content`
  返回的是内容流（文章/视频卡片），不是结构化数据；
  `motor/pc/car/rank_data` 是关注度排行榜（能拿到 series_id，但无参数）。
  参数接口候选路径（params/params_v2/car_params/config_data/series_config/
  spec_config/series_info）实测 404 或 0 字节。
- 未找到免登录的懂车帝参数接口，本期不抓懂车帝。汽车之家接口已覆盖
  全部带车系链接的条目，其余条目参数按"查不到"处理（App 显示"—"）。

## 6. Wikidata 品牌官网（source id: `wikidata`）— 已上市车 official_url

**用的什么**
- 首选 SPARQL（query.wikidata.org）：一条查询对全部品牌名做 `rdfs:label|skos:altLabel`
  精确匹配（zh/en，大小写不敏感），取实体 P856 官方网站。
- 兜底 wbgetentities（www.wikidata.org/w/api.php，官方 API）：SPARQL 限流时
  按 zhwiki 词条名查（品牌原名，查不到的再试"品牌+汽车"），`props=claims|sitelinks`
  （不带 sitelinks 就拿不到词条名，无法对应品牌——实测）。
- 结果缓存 `data/cache/brand_sites.json`（.gitignore 排除），每次运行只查缓存里
  没有的品牌；`params.official_url` 只给已上市车（listed/on_sale）补 kind="brand"。

**为什么 / 匹配规则**
- 汽车之家所有页面与接口都没有官方网址字段（4A 调查），品牌官网是唯一有出处的
  官方链接来源；只做**品牌级**补充（车型官网页仍无来源）。
- 保守匹配：品牌名与标签/别名完全相等才算（SPARQL 里必须用 `STR(?label)`
  去掉语言标签再比——直接比纯字符串匹配不到任何行，实测教训）；
  **品牌名命中多个不同实体（品牌名有歧义）→ 不填**；
  同一实体的多个官网（区域/语言版本，如丰田 global.toyota + toyota.jp）
  都是真实官网 → 优先 .cn/.com.cn 域名，否则取第一个；
  词条不存在/歧义页（无 P856 声明）自然跳过。绝不拼猜域名。
- 每个品牌官网抽查可用性（curl 状态码），结果见 data/logs/brand_sites_check-*.json。

**已知限制（实测 2026-10-31）**
- query.wikidata.org 在 WDQS 故障期间表现不稳（先 429 限流 1 次/分钟，
  后恢复 200 但结果时好时坏/超时），自动走 wbgetentities 兜底路径；
- wbgetentities 按 zhwiki 词条名解析：原名是重定向/歧义页的品牌查不到
  （如"丰田"是消歧义页），"品牌+汽车"变体只能救回一部分
  （丰田汽车/大众汽车/蔚来汽车/理想汽车/小米汽车等可救回）；
  宝马（词条名 BMW）/奔驰/特斯拉（实体无 P856）/日产/现代等查不到——如实不填；
- api.php 连续快速请求会 429，抓取程序保持 ≥1.5 秒间隔、每次运行只查
  缓存里没有的品牌（首次约 2–4 次请求，之后 0 次）。

## 媒体补全（source id: `media_sources`）

- 新出行：<https://www.xchuxing.com/>。按批次检索公开申报文章；已有官方准入行按公告型号或目录通用名称核对后补字段。官方公告附件尚未列出该批时，只有标题/正文明确写明批次和单一车型的文章可建立 `media_report` 补充记录。
- 腾讯新闻批次汇总示例：<https://news.qq.com/rain/a/20261017A0DM1Y00>（第 412 批）；易车批次盘点示例：<https://www.bitauto.com/article/1003113992888/>。型号与参数在正文同现时才采纳。
- 第 412 批已接入的新出行单车型文章：<https://www.xchuxing.com/article/178530>（奕境 X9）、<https://www.xchuxing.com/article/178532>（赛豆 AIVA ME7）、<https://www.xchuxing.com/article/178533>（领克 900L）、<https://www.xchuxing.com/article/178535>（尚界 Z9）、<https://www.xchuxing.com/article/178537>（问界 M7）、<https://www.xchuxing.com/article/178539>（比亚迪汉）、<https://www.xchuxing.com/article/178540>（比亚迪秦 PLUS EV）。
- 照片优先级：①新出行样张/文章图；②汽车之家、懂车帝、易车（同级）；③杰兰路、CNMO 等带水印网图最后补漏。默认跳过水印图；如启用，来源追溯必须记 `watermark=true`。懂车帝遇验证码、登录墙或挑战页即跳过，绝不尝试绕过。
- 图片存到 `data/images/miit/`，`miit.photo_url` 指向本地文件。文章正文必须明确对应单一车型；媒体转载图明确标为媒体来源，不标成工信部官方图。
- 第 412 批若工信部附件尚未发布，当前按新出行明确写明“第412批”的单车型文章建立带 `miit.source_type=media_report` 的补充记录；公告产品型号留空、`verification.tier=news`，不会冒充官方附件准入行。官方附件到达后仍以公告型号为准。
- 搜索结果与文章结构可能变化；没有明确批次和单一车型锚点的参数不采纳。不会登录、解验证码或生成验证 token。EIDC 与工信部反爬限制仍按第 1 节执行。

## 请求礼仪

- 所有请求统一 UA（桌面 Chrome），间隔 ≥1.5 秒，超时 20 秒，失败重试 2 次（退避 2/4 秒）。
- 参数接口约 200 个车系请求（首跑，后续命中缓存），响应已缓存到 data/cache/，
  加上工信部 4–6 个 + 汽车之家 1 个，单次全量抓取对目标站点压力可控。
