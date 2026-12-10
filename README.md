# 新车宣发追踪（car-launch-tracker）

追踪中国市场新车宣发全流程：工信部申报公示 → 官图 → 预热 → 发布会 → 预售 → 上市 → 开售。
抓取程序跑在这台 Mac 上，产出 `data/cars.json`，安卓 App 通过局域网 HTTP 拉取。

## 目录结构

```
app/        Flutter 安卓 App（后续任务）
scraper/    抓取程序（Python 3.9，venv 在 scraper/.venv）
data/       输出目录：cars.json、logs/、downloads/、cache/（参数页缓存）
run_scraper.sh  一键抓取
serve.sh        局域网数据服务
```

## 抓取

依赖：macOS 自带 Python 3.9（`/usr/bin/python3`）与 `textutil`（解析工信部 .doc 附件）。

```sh
./run_scraper.sh
```

脚本自动创建/复用 `scraper/.venv`、用清华镜像装依赖（requests、pytest），然后运行抓取：
- 工信部：最近 5 批《道路机动车辆生产企业及产品》公告的 .doc 附件
  （乘用车准入条目，单批超 40 款只取前 40 款）
- 汽车之家：上市新车日历 `/newbrand/`（最近 4 个月）
- 汽车之家：同页的"即将上市"区块（未来几周的上市排期，App 首页日历用 next_event 展示）
- 汽车之家：车系基本参数（车身尺寸/轴距/能源类型/电池/电机/排量/功率/指导价/续航，
  明文 JSON 接口，见 SOURCES.md；带 7 天缓存，每次运行与上次的 params 按
  "空值不覆盖"合并，后查到的值自动补上）

输出 `data/cars.json`（字段说明见 `scraper/SCHEMA.md`，schema_version 5，兼容 v4），
每次运行的日志在 `data/logs/scrape-YYYYMMDD-HHMMSS.log`，
参数覆盖率统计在 `data/logs/params_stats-YYYYMMDD-HHMMSS.json` 并打印到终端。
来源细节与取舍见 `scraper/SOURCES.md`。

单测（归一化/合并/标题/参数解析，无网络依赖，fixtures 在 scraper/tests/fixtures/）：

```sh
scraper/.venv/bin/python -m pytest scraper/tests
```

## 开服务（手机取数据）

```sh
./serve.sh
```

在 `data/` 目录启动 HTTP 服务（端口 8787，带 CORS 头，可用 `./serve.sh 9999` 换端口），
启动时打印本机局域网 IP 和手机应填的地址，例如：

```
局域网地址（手机填写这个）: http://192.168.29.119:8787/cars.json
```

## 手机怎么连

1. 手机与 Mac 连**同一个 Wi-Fi**；
2. App 设置里的“服务器”填 `http://<上面打印的IP>:8787`（根地址，不带 `/cars.json`）；
3. 如果手机打不开：macOS 首次运行 python 服务时可能弹出防火墙询问，选"允许"；
   或在 系统设置 → 网络 → 防火墙 → 选项 里允许 Python 接受传入连接；
4. App 按 `http://MacBook-Air-3.local:8787` → 上次成功地址 → 手填地址 → 默认 `http://192.168.29.119:8787` 依次尝试，每个地址超时 3 秒；成功地址会保存为 `last_good`。旧设置里的完整 `/cars.json` 地址会自动转换为服务器地址。
5. App 启动及回到前台（距上次成功拉取超过 5 分钟）会在 Wi-Fi 下自动拉取；无法判断网络类型时也会尝试。手动下拉刷新始终可用。拉取失败时使用本地缓存，再没有缓存才使用内置快照。
6. 抓取后无需重启服务，新数据会自动拉取；相对 `images/...` 图片由当前服务器提供并按 URL 缓存，工信部图片优先使用 APK 内置图片，缺少时请求服务器，失败显示占位。
7. 可选在 `data/status.json` 放置 `{"miit_pending":{"batch":412,"missing":12,"helper_path":"miit/helper.html"}}`。当 `missing` 大于 0 时首页显示该批缺照片/参数提示横幅，点击会在外部浏览器打开补充页；不存在或 `missing` 为 0 时不显示。

## 数据快照

`cars.json` 由最近一次抓取生成。建议在重要节点（新一批申报公示/新车上市前）重跑 `./run_scraper.sh`。

## App 打包

App 代码在 `app/`（Flutter，仅安卓平台），App 名"新车宣发"。

### 更新内置数据快照

App 首次启动且拉不到远程数据时，使用打包在 APK 里的快照 `app/assets/snapshot/cars.json`。
每次抓取数据更新后，先重跑：

```sh
app/tool/update_snapshot.sh    # 把 ../data/cars.json 复制进 assets/snapshot/
```

### 重新打包

```sh
cd app
flutter pub get                # 首次或依赖变化时
flutter test                   # 跑测试
flutter build apk --release                       # 通用 APK（约 55MB，各架构都含）
flutter build apk --release --split-per-abi       # 按架构拆分，推荐手机装 arm64 的
```

界面截图重新生成（输出到 `app/screenshots/`，改 UI 后手动跑一次）：

```sh
RUN_SCREENSHOTS=1 flutter test test/screenshot_test.dart
```

APK 输出在 `app/build/app/outputs/flutter-apk/`：

| 文件 | 说明 |
| --- | --- |
| `app-release.apk` | 通用包（体积大） |
| `app-arm64-v8a-release.apk` | **绝大多数近年手机装这个**（约 19MB） |
| `app-armeabi-v7a-release.apk` | 老旧 32 位手机 |
| `app-x86_64-release.apk` | 模拟器 |

签名用的是 debug 签名（模板默认），仅用于自用安装，不上应用商店。

### 装到手机

1. 把 APK 传到手机（微信/QQ 文件传输、数据线、网盘都行）；
2. 手机上点开 APK 安装；首次会提示"未知来源"，选择允许本次安装（设置 → 允许安装未知应用）；
3. 打开"新车宣发"。

### 设置数据地址

1. Mac 上运行 `./serve.sh`，终端会打印局域网地址，例如 `http://192.168.29.119:8787/cars.json`；
2. 手机与 Mac 连同一个 Wi-Fi；
3. App 右上角设置 → 服务器，填上面地址并去掉 `/cars.json`，默认地址是 `http://192.168.29.119:8787`；
4. App 启动和符合 Wi-Fi 条件的前台恢复会自动拉取；需要时也可下拉刷新。拉不到服务器时用上次缓存，再不行用内置快照。

### 界面与分类（任务3 第二段重做）

- **首页**：苹果日历卡片（月视图，今天=红圆底白字、有节点的日期带小圆点、点日期在卡片内
  列出当天车辆，默认选中今天）+ 三大分类入口（三张等高的一行卡片：图标 + 分类名 + 数量 +
  右侧 2–3 张重叠小圆角车图缩略图，工信部用占位缩略图）+ 下拉刷新（数据源地址逻辑不变，
  设置页可改）。**加载中数量显示"…"（不显示"0 辆"）**，加载失败自动回退缓存/内置快照。
- **分类定义**在 `app/lib/models/categories.dart`（配置驱动，改分类只改这里）：
  - 工信部 = stage `miit`，以及 stage 为 null 且只有工信部来源的条目（有 specs 即工信部条目）；
  - 待发布 = `official_images` / `teaser` / `launch_event` / `presale`；
    **stage 为 null 的非工信部车也归入"待发布"**（无任何节点信息，视为还没发布；
    隐藏会让人找不到车，故不隐藏）；
  - 已上市 = `listed` / `on_sale`；
  - 以车辆当前 stage 为准（App 端每次载入都按 SCHEMA 阶段规则用"今天"从时间线重算）。
- **分类列表页**：卡片完全展开（16:9 图 + 车名 + 能源徽标 + 阶段 + 下一个节点 + 基本参数精简行），
  带搜索框；排序：待发布按下一节点日期升序，已上市按上市日期降序，工信部按批次号降序。
  "下一个节点"按 AppClock.now()（真实 App 即今天）从时间线重算，已过去的日期不会显示。
- **详情页**："车辆基本参数"分组（尺寸、轴距；纯电显示电池/电机，燃油显示排量/功率，
  插混/增程/油电混合与能源未知时四项都显示；另有能源类型原文、指导价、续航；
  缺值显示"—"，点 ⓘ 或长按看来源/抓取时间/出处）；"宣发节奏"时间线保留；
  右上角半透明毛玻璃编辑按钮。能源徽标：新能源=绿色系、燃油=橙色系（可带 纯电/插混/增程/
  油电混合 细分小字），未知时不显示。
- **旧版数据兼容**：无 `params` 字段的旧版 cars.json 也能读（参数区全部显示"—"）。
- **视觉**：iOS 深色风格（系统级灰阶 #1C1C1E/#2C2C2E、Apple 红 #FF3B30、大圆角 22–28）。

### 界面与动画（任务4C/4D）

- **能源三分类**：纯电（绿）/ 混动（蓝）/ 燃油（灰）三色徽标（schema v5 的 `bev/hybrid/ice`，
  旧版 `nev` 按细分自动映射）；已上市详情页底部"查看官网"按钮（无链接置灰）。
- **工信部**：分类页先展示最近 5 批公告（大圆角行），点批次进入该批车辆列表
  （白底图位 + 名称 + 型号 + 企业 + 能源标识），详情页为"公告信息 + 查看公告原文"。
- **待发布**：卡片下方展示发布会三类事件（预售发布会/技术发布会/上市发布会，日期+新闻标题），
  详情页保留"宣发节奏"时间线；缺参数显示"参数待公布"。
- **车图统一 BoxFit.contain + 浅色底**，不裁切。
- **动画（200–350ms）**：点卡片进详情车图 Hero 共享元素过渡（tag `car-photo-<id>`）；
  统一 PressableScale 按压缩放（0.97，松手回弹）；分类页首屏卡片自下而上依次淡入
  （前 8 张，40ms 错开）；日历左右滑动/箭头切月横向滑动过渡、选中日期圆圈弹跳
  （1→1.15→1）；加载中显示灰色骨架卡片（日历/分类入口/列表，不显示 0/空白）；
  批次列表→车辆列表 CupertinoPageRoute 平滑过渡；下拉刷新改为
  CupertinoSliverRefreshControl（iOS 风格），完成时轻震动反馈。

### 数据与手动修改

- 首页下拉刷新拉取 `cars.json`；三分类入口 + 日历当天列表；详情页右上角毛玻璃按钮编辑，
  首页右上角"新增车辆"；
- 编辑页可改 车名/品牌/图片URL/**车辆基本参数**（数字输入、可清空；能源类型 未知/新能源/燃油
  三段选择 + 细分：纯电/插混/增程/燃料电池/油电混合）/时间线节点；
- 只保存改动过的参数字段，source 记为 `manual`；**手动值优先、刷新不被覆盖**；
  服务器给的新非空值只更新没有手动值的字段；服务器空值不覆盖已有值
  （数据文件层面的旧值保留由抓取端合并保证，见 scraper/SCHEMA.md）；
  手动新增的车始终保留；手动来源标注为"手动"。
- 抓取端抓不到的参数字段整个省略，App 显示"—"，绝不编造。


## 自动更新（家里 Wi-Fi，不上云）
- Mac 上两个用户级 LaunchAgent：`com.xinche.serve` 常驻数据服务；`com.xinche.update` 00:00 抓取并审核，07:30 及登录时检查当天是否需要补跑（`scripts/auto_update.sh`，日志在 `logs/`）。
- 手机 App 启动/回到前台时在 Wi-Fi 下自动拉新数据和图片，先试 `http://MacBook-Air-3.local:8787`，再试上次成功的 IP。不用重装。
- 工信部车的通用名称、整备质量、电池、排量来自公告附件 2/3（官方、无验证码）；长宽高、轴距、白底照片只有 EIDC 查询系统有，需要人自己过滑块。
- 补照片（可选）：Mac 通知或 App 横幅提示后，手机浏览器打开 `http://MacBook-Air-3.local:8787/miit/helper.html` 按步骤操作；电脑上可运行 `./miit_verify.sh`。
- 停用自动更新：`launchctl bootout gui/$(id -u)/com.xinche.update`。

新出行月度上市规划与汽车之家、工信部一起审核。没有找到目标月份的文章时会列为来源异常。手动强制更新用 `scripts/auto_update.sh --force`。更新先写候选文件，检查车型数和关键来源后才替换当前数据；失败等 30 秒再试一次，两次失败保留上一版并通知 Mac。运行结果、数据时间及已核实车辆增减见 `data/status.json` 的 `last_update`。
