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
- 工信部：最新《道路机动车辆生产企业及产品》公告/申报公示的 .doc 附件（乘用车准入条目）
- 汽车之家：上市新车日历 `/newbrand/`（最近 4 个月）
- 汽车之家：同页的"即将上市"区块（未来几周的上市排期，App 首页日历用 next_event 展示）
- 汽车之家：车系基本参数（车身尺寸/轴距/能源类型/电池/电机/排量/功率/指导价/续航，
  明文 JSON 接口，见 SOURCES.md；带 7 天缓存，每次运行与上次的 params 按
  "空值不覆盖"合并，后查到的值自动补上）

输出 `data/cars.json`（字段说明见 `scraper/SCHEMA.md`，schema_version 2），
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
2. 打开 App（或手机浏览器），填 `http://<上面打印的IP>:8787/cars.json`；
3. 如果手机打不开：macOS 首次运行 python 服务时可能弹出防火墙询问，选"允许"；
   或在 系统设置 → 网络 → 防火墙 → 选项 里允许 Python 接受传入连接；
4. 抓取后无需重启服务，刷新即拿到新数据（服务加了 no-cache 头）。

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
flutter test                   # 跑测试（含截图测试，输出到 app/screenshots/）
flutter build apk --release                       # 通用 APK（约 55MB，各架构都含）
flutter build apk --release --split-per-abi       # 按架构拆分，推荐手机装 arm64 的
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
3. App 右上角设置 → 数据源地址，填上面打印的地址（默认值就是它），保存；
4. 回首页下拉刷新即拉到最新数据。拉不到远程时自动用上次缓存，再不行用内置快照。

### 数据与手动修改

- 首页下拉刷新拉取 `cars.json`；日历点日期看当天发布的车；卡片按"最近动态"排序，可用筛选（全部/即将发布/预售中/已上市/工信部）；
- 详情页有"编辑"：可改车名/品牌/图片URL/亮点/时间线节点，也可右上角"新增车辆"；
- 手动修改按字段级覆盖保存在手机本地，刷新抓取数据时不会被覆盖；手动新增的车始终保留；手动来源标注为"手动"。

