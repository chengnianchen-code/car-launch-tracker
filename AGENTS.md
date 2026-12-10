# AGENTS.md —— 新车宣发追踪（car-launch-tracker）

给 Codex 等编码代理看的项目说明。先读这份，再按需读 README.md 和 scraper/SCHEMA.md、scraper/SOURCES.md，不要每次通读整个仓库。

## 项目是什么
安卓 App「新车宣发」，追踪中国新车从工信部公示到上市的宣发过程。
- `scraper/`：Python 3.9 抓取程序（venv 在 scraper/.venv），产出 `data/cars.json`（schema_version 5，字段见 scraper/SCHEMA.md）。
- `app/`：Flutter 安卓 App（仅安卓）。通过局域网 HTTP（`./serve.sh`，端口 8787）拉 cars.json；拉不到时依次用本地缓存和内置快照 `app/assets/snapshot/cars.json`（更新：`app/tool/update_snapshot.sh`）。
- 服务器地址填写根地址（不带 `cars.json`）。连接依次尝试 `http://MacBook-Air-3.local:8787`、上次成功地址、手填地址、默认 `http://192.168.29.119:8787`；每个地址 3 秒超时，成功地址记为 `last_good`，旧的完整 `cars.json` URL 会兼容提取主机和端口。
- App 启动时以及回到前台且距上次成功拉取超过 5 分钟时自动刷新；仅 Wi-Fi 自动刷新，网络类型无法判断时仍尝试。下拉刷新不受网络类型限制。
- `images/...` 相对图片从当前服务器读取并按 URL 缓存在本地；工信部图片先查内置资源，再请求服务器，失败显示占位。
- 首页显示数据的 `generated_at` 手机本地时间及来源（Mac 实时/本地缓存/内置快照）。服务器根目录可选提供 `status.json`，其中 `miit_pending` 的 `batch`、`missing`、`helper_path` 用于提示该批缺照片/参数的数量并打开补充页面；无文件或数量为 0 时不显示，关闭状态按批次记住。
- 工具链都在 Mac 用户目录：Flutter `~/development/flutter`（国内镜像）、JDK 17、安卓 SDK `~/Library/Android/sdk`。命令请在 `zsh -l` 环境下跑。

## 当前设计（用户已确认，改动前先对照）
- 风格：简洁、苹果风格、深色主题、大圆角。整体交互要有**视觉中心**，页面之间像苹果官网那样**丝滑、无缝切换**（共享元素/Hero、连贯转场，避免生硬推入）。
- 首页顶部：更新新鲜度、未来 14 天排期在前，其后是苹果日历卡片样式的发布会日历；日历上的车辆图标统一尺寸、完整显示车身不裁切、**不要两侧白边**（深色底或抠图后贴深色底）。
- 三个分类：「工信部」「待发布」「已上市」（`app/lib/models/categories.dart`，保持可扩展）。
- 分类内卡片完全展开、不堆叠：车型照片、车名、能源标识。
- **能源标识颜色（2026-10-31）：燃油=红色，纯电=绿色，混动=蓝色**；判断不出显示「待确认」。数据里是 `energy_type`（bev/hybrid/ice）+ `sub_type`。混动细分 PHEV 插混 / EREV 增程用小字标出。
- 卡片显示基本参数而非亮点：车身尺寸、轴距；新能源加电池度数和电机功率；燃油车加发动机排量和功率。查不到的用「—」。
- 「工信部」：按公告批次分文件夹，只保留最近 5 批；卡片显示工信部白底车辆照片和公告产品信息。
  - **只展示民用家用乘用车**（轿车 / 多用途乘用车 / 运动型乘用车 / 越野乘用车）。公交车、客车、货车、仓栅/厢式货车、专用车等一律不展示。
  - 白底照片与尺寸参数优先从官方查询系统补：`https://service.miit-eidc.org.cn/miitxxgk/gonggao/xxgk/index?querylb=cp`（按车辆型号查询 → 参数页）。旧域名 `app.miit-eidc.org.cn` 不可用。参数页有前端滑块验证；列表查询接口 `doCpQueryByeOne` 可用。图片接口 `getPic?gid=&pc=&zpname=`。不要绕过登录或验证码的反爬限制；可用正常会话+前端验证流程。抓不到就占位，如实说明。
- 「待发布」：卡片下只显示预售/技术/上市发布会三类事件的新闻标题和时间。
  - **禁止模糊介绍**：不要把「XX/YY等近30款」「大盘点」「探馆汇总」「抢先看」这类合集/盘点稿当成一辆车；品牌+车型必须是单一明确车型。不合规的条目在抓取阶段过滤掉。
- 「已上市」：不显示宣发时间线，改为“查看官网”按钮（`official_url`）。
- 车图：日历与列表/详情统一处理——去掉两侧白边、尺寸统一、车身完整；可本地裁切白边或抠图后铺在深色卡片底上。不要 `contain` 浅底造成左右白条。
- 动画：Hero、按压缩放回弹、列表错峰淡入、日历切月、骨架屏、下拉刷新轻震；并加强页面间共享元素/无缝转场。
- 保留手动编辑（edit_screen）。

## 已知未完成（不要假装已完成）
- 工信部白底照片：参数页前有网易易盾滑块。**不要自己生成随机 NECaptchaValidate 冒充验证**（2026-10-31 起代码已去掉，`eidc.enrich` 没有真人 token 时直接跳过）。目前只有早先拿到的 25 款照片/尺寸，已打包进 App（app/assets/miit/，`app/tool/bundle_miit_images.sh`）。2026-10-31 该站对脚本请求返回 403，不要硬闯。
- 官网链接多到品牌层；部分国际站；部分品牌未匹配。
- 技术发布会事件可能为 0；部分事件标题是日历文字。
- 批次列表计数与批次内车辆数可能因去重不一致。

## 自动更新（2026-10-31，用户同意装 LaunchAgent）
- `~/Library/LaunchAgents/com.xinche.serve.plist`：常驻跑 `./serve.sh`（RunAtLoad + KeepAlive），日志 `logs/serve.log`。
- `~/Library/LaunchAgents/com.xinche.update.plist`：每天 0:00 更新，07:30 和登录时自检补跑，运行 `scripts/auto_update.sh`（抓取工信部最近 5 批 + 新出行月历 + 汽车之家 + 审核），日志 `logs/auto_update.log`。抓取失败或车数掉一半以上就恢复上一版 cars.json；cars.json 原子写入。
- 配置副本在 `scripts/launchd/`。停用：`launchctl bootout gui/$(id -u)/com.xinche.update`（serve 同理）。
- 抓完生成 `data/status.json`（App 横幅用）和 `data/miit/helper.html`（补图页）；最新一批有缺照片/尺寸的车且是新批次时，Mac 发系统通知。
- 工信部参数来源顺序：公告附件 1（准入表：品牌/型号/企业/能源）→ 附件 2《车船税节能新能源目录》、附件 3《购置税减免新能源目录》（`scraper/miit_catalog.py`：通用名称、整备质量、电池能量、纯电续航、排量；按同企业且完整型号以公告型号开头匹配）→ 用户自愿的 EIDC 补图（见下）。附件里没有长宽高、轴距、电机功率，这些只能从 EIDC 参数页来。
- EIDC 补图（可选）：手机或电脑打开 `http://MacBook-Air-3.local:8787/miit/helper.html`（或 `./miit_verify.sh`），自己在 EIDC 查询页拖滑块打开参数页，点书签「存到新车宣发」，浏览器把这页 HTML 和照片表单提交到 `/miit/capture`（`scraper/serve_data.py` → `scraper/miit_capture.py`），存 `data/miit_manual/`，只补空字段。程序本身不向 EIDC 发请求，不生成验证 token。
- 申报公示页（miit.gov.cn/datainfo/cpgg，含白底照片和全参数）有加速乐 JS 反爬，脚本拿不到，不要去破解。

## 审核机制
- 写入 `cars.json` 前逐车调用 `scraper/verify.py`：名称像新闻标题或合集的条目标为 `rejected`；来源按工信部、汽车之家日历、汽车之家车系库、新闻分级。只有汽车之家新闻且没有第二独立来源佐证的标为 `unverified`。
- 事件日期只接受 2020 年至今天后 400 天内；越界事件会丢弃并写明原因。待发布只看未来的明确日期事件（工信部图片、预热、发布会、预售、上市），无明确日期或日期已过的不进待发布。
- 预售/预热等日期均已过时，车系库确认在售（车系页 state=20 在售/30 停产在售；拿不到 state 时看在售价格）则转已上市；否则拒绝并说明原因。工信部车仍须有品牌和型号（工信部一条多个型号如「BH6500、BH6505」是官方写法，不按名称规则查）。
- 名称规则只拦新闻碎片：含 完成/交付/将于/推出/正式/电池/曝光/发布/实车/车展/代言/具体几月几日 等词，或一条写了两个车型（A/B、A和B）。版本名（HEV、PLUS、激光雷达版、限量版）是合法车型名。
- App 端：只显示 verification.status=verified 的车；待发布按手机当天日期实时判断（pending_date 或时间线里明确日期 > 今天），过了日期自动离开待发布。
- 图片优先从汽车之家车系页 `__NEXT_DATA__` 取透明 PNG，其次车系库图；日历 PNG 可沿用。新闻配图不用。车系页缓存 7 天，抓取遵守 1.5 秒间隔；`python scraper/verify.py --no-net` 可离线重审。

## 怎么验证
- 抓取单测：`scraper/.venv/bin/python -m pytest scraper/tests`
- App：`cd app && flutter analyze && flutter test`（只跑与改动相关的）
- 截图：`RUN_SCREENSHOTS=1` 或 `app/test/.run_screenshots` 后 `flutter test test/screenshot_test.dart`
- 打包：`cd app && flutter build apk --release --split-per-abi`，交付 `app-arm64-v8a-release.apk`（OPPO）。
- 省额度：每段任务开新会话，只给精简说明；只跑必要验证。

## 工信部批次内排序（2026-10-31）
- 代码：`app/lib/models/brand_rank.dart`；数据：`app/assets/rank/brand_rank.json`。
- 顺序：先新势力，固定顺序 蔚来（含乐道、萤火虫）→ 理想 → 小米 → 小鹏 → 鸿蒙智行（问界/AITO、智界、享界、尊界、尚界）；其余按品牌所属厂商在乘联分会月度排名里的名次；表里没有的品牌排最后；同名次按品牌名、车名、id。
- 排名来源：乘联分会 2026 年 9 月数据（2026-10-12 发布）。前 10 名按狭义乘用车国内零售量；第 11 名起乘联分会只公开了新能源零售超 2 万辆的厂商，按新能源零售量接上。文件里有来源链接。品牌名先去掉括号（如「大众汽车(VOLKSWAGEN)」）再按别名前缀匹配。
- 更新：每月乘联分会发布后改 JSON 里的 month/source/manufacturers，数字必须来自公开来源，不要估算。

## 动效规格
- 全局导航只用 `app/lib/ui/motion/container_route.dart` 的 `ContainerRoute` 和 `motion_spec.dart` 的 token。前进 520ms、返回 460ms，曲线 easeOutCubic（返回用其 flipped）；系统返回手势和返回键共用反向动画。
- 转场起点：整张卡片。`CarListCard`/`MiitCarCard` 用 `MotionOrigin(borderRadius: 24, color: AppTheme.surface)` 包住卡片 Material，`PressableScale` 按下时 `FocalRectTracker.recordFrom` 记录其全局 Rect、圆角、底色和卡片内容；没有 `MotionOrigin` 的卡片（如分类卡）用 PressableScale 包住的整块。日历日期格由 `calendar.dart` 的 `_dayOrigin` 传入 `FocalOrigin`（日期格快照）。
- 容器从整张卡片展开到全屏，圆角从 24 归零，容器底色 = 卡片底色。先出后进（fade-through）：t∈[0,.2] 卡片内容淡出，t∈[.2,.45] 目标页淡入，两者任何一帧都不同时可见（无重影）；返回反过来。背景页静止，不变暗、不移动。
- 返回：pop 时重新量一次起点位置，空间上镜像缩回原车图；时间曲线用 `containerCurve.flipped`，松手立刻开始收、最后轻落，不会先停顿再猛缩。
- 逐帧验收：`RUN_SCREENSHOTS=1 flutter test test/motion_frames_test.dart` 每 40ms 截一帧（打开 0–640ms，返回 40–560ms）到 `test/screenshots/v7_frames/<场景>/`（card_detail、calendar_3cars、calendar_4cars、miit_detail），并断言首帧容器 = 起点、展开单调变大、返回单调变小、终点回到原位、全程无 Hero、卡片内容与目标页不同时可见、日历缩略图回原位。
- 工信部能源分类：产品名称写「插电式」/「增程」的一律混动（增程优先，`miit.py` 与 `Car.energyType` 双重保证），公告 doc 抓到的燃料种类不得覆盖为纯电。
- 工信部申报照片（`images/miit/`）在卡片和详情头图一律 `BoxFit.cover`、`CarImage.miitAlignment`（略偏上）铺满，不留黑白边；无图用整块渐变占位。`CarRepository` 缓存已读的图片字节，详情头图同步出图，转场中不会先空一帧。
- 首页分类卡、工信部批次行、车辆卡、设置和编辑入口均使用统一容器路由。全 App 不使用 Hero，也不保留其他页面转场路由。
- 日历有事件日期可打开当天车辆列表；日期格及其中缩略图作为同一视觉整体转场，不让多车缩略图单独飞行。首页“当天节点”车辆行保留，点车进入详情仍走统一容器路由。
- `MediaQuery.disableAnimations` 开启时统一使用 150ms 淡入淡出，不执行容器裁剪变换。
- 大图和滚动列表内容用 `RepaintBoundary` 隔离绘制，避免转场逐帧重绘大列表。

## 规矩
- 中文说明和提交信息，说大白话。
- 改完本地 git commit；不要 git push、不要部署、不要全局安装、不要删项目外文件；需要时停下来说明。
- 定时任务：只有用户 2026-10-31 同意的两个用户级 LaunchAgent（com.xinche.serve / com.xinche.update，见「自动更新」）。不要再加别的定时任务或 crontab。
- 不读不打印 ~/.zshrc 密钥。
- 不编造数据：查不到就「—」或待确认。

自动更新先检查当天成功记录，可用 `scripts/auto_update.sh --force` 强制运行。候选文件校验失败重试一次，保留上一版，状态和异常来源写入 status.json 的 last_update；人工补图保留更新记录。
