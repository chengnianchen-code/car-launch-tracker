# 新车宣发追踪（car-launch-tracker）

追踪中国市场新车宣发全流程：工信部申报公示 → 官图 → 预热 → 发布会 → 预售 → 上市 → 开售。
抓取程序跑在这台 Mac 上，产出 `data/cars.json`，安卓 App 通过局域网 HTTP 拉取。

## 目录结构

```
app/        Flutter 安卓 App（后续任务）
scraper/    抓取程序（Python 3.9，venv 在 scraper/.venv）
data/       输出目录：cars.json、logs/、downloads/
run_scraper.sh  一键抓取
serve.sh        局域网数据服务
```

## 抓取

依赖：macOS 自带 Python 3.9（`/usr/bin/python3`）与 `textutil`（解析工信部 .doc 附件）。

```sh
./run_scraper.sh
```

脚本自动创建/复用 `scraper/.venv`、用清华镜像装依赖（仅 requests），然后运行抓取：
- 工信部：最新《道路机动车辆生产企业及产品》公告/申报公示的 .doc 附件（乘用车准入条目）
- 汽车之家：上市新车日历 `/newbrand/`（最近 4 个月）
- 汽车之家：同页的"即将上市"区块（未来几周的上市排期，App 首页日历用 next_event 展示）

输出 `data/cars.json`（字段说明见 `scraper/SCHEMA.md`），
每次运行的日志在 `data/logs/scrape-YYYYMMDD-HHMMSS.log`，
终端会打印每个来源抓到多少条。来源细节与取舍见 `scraper/SOURCES.md`。

单测（归一化/合并/标题解析，无网络依赖）：

```sh
scraper/.venv/bin/python -m unittest discover -s scraper/tests -v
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

（待后续任务补充）
