# AGENTS.md —— 新车宣发追踪（car-launch-tracker）

给 Codex 等编码代理看的项目说明。先读这份，再按需读 README.md 和 scraper/SCHEMA.md、scraper/SOURCES.md，不要每次通读整个仓库。

## 项目是什么
安卓 App「新车宣发」，追踪中国新车从工信部公示到上市的宣发过程。
- `scraper/`：Python 3.9 抓取程序（venv 在 scraper/.venv），产出 `data/cars.json`（schema_version 4，字段见 scraper/SCHEMA.md）。
- `app/`：Flutter 安卓 App（仅安卓）。通过局域网 HTTP（`./serve.sh`，端口 8787）拉 cars.json；拉不到时用内置快照 `app/assets/snapshot/cars.json`（更新：`app/tool/update_snapshot.sh`）。
- 工具链都在 Mac 用户目录：Flutter `~/development/flutter`（国内镜像）、JDK 17、安卓 SDK `~/Library/Android/sdk`。命令请在 `zsh -l` 环境下跑。

## 当前设计（用户已确认，改动前先对照）
- 风格：简洁、苹果风格、深色主题、大圆角。16:9 无关，这是手机竖屏 App。
- 首页顶部：苹果日历卡片样式的发布会日历；日历上的车辆图标统一尺寸、完整显示车身不裁切。
- 三个分类：「工信部」「待发布」「已上市」（分类定义在 app/lib/models/categories.dart，要保持可扩展，用户以后可能调整）。
- 分类内卡片完全展开、不堆叠：车型照片（统一尺寸、contain 不裁切、浅底）、车名、能源标识。
- 能源标识三种：燃油、混动（细分 PHEV 插混 / EREV 增程，用小字标出）、纯电；判断不出显示「待确认」。数据里是 `energy_type`（bev/hybrid/ice）+ `sub_type`。
- 卡片显示基本参数而非亮点：车身尺寸、轴距；新能源加电池度数和电机功率；燃油车加发动机排量和功率。查不到的用「—」占位，后续查到自动补上（抓取按“空值不覆盖”合并）。
- 「工信部」：按公告批次分文件夹（如第 4xx 期），只保留当天往前最近 10 批；卡片显示工信部白底车辆照片和公告产品信息。
- 「待发布」：卡片下只显示预售发布会、技术发布会、上市发布会三类事件的新闻标题和时间（`event_kind`: presale_event / tech_event / launch_event_conf）。
- 「已上市」：不显示宣发时间线，改为“查看官网”按钮直达车型官网（`official_url`，带 kind=model/brand）。
- 动画已做：Hero 照片过渡、按压缩放 0.97 回弹、列表错峰淡入、日历切月滑动与选中日弹跳、骨架屏、批次页过渡、iOS 风格下拉刷新 + 轻震。
- 保留手动编辑功能（edit_screen）。

## 已知未完成（不要假装已完成）
- 工信部白底照片和尺寸参数：目前抓不到（miit.gov.cn 附件无图，其他来源 502/空页/整改/需登录或验证码），App 用占位图。不要绕过登录、验证码或反爬限制。
- 官网链接只到品牌官网层，190 辆已上市车里 90 辆有链接；宝马、奔驰、特斯拉、日产、现代等未匹配；部分是国际站。
- 技术发布会事件为 0；部分事件“标题”其实是日历文字（如“即将上市 · 11月3日”）。
- 工信部批次列表计数与批次内车辆数可能不一致（同一车型只保留在最新一批）。

## 怎么验证
- 抓取单测：`scraper/.venv/bin/python -m pytest scraper/tests`
- App：`cd app && flutter analyze && flutter test`
- 截图（golden test）：设 `RUN_SCREENSHOTS=1` 或建 `app/test/.run_screenshots` 后跑 `flutter test test/screenshot_test.dart`。
- 打包：`cd app && flutter build apk --release --split-per-abi`，用户手机是 OPPO（arm64），交付 `app-arm64-v8a-release.apk`。
- 只跑和本次改动相关的必要验证，省额度。

## 规矩
- 用中文写说明和提交信息，说大白话。
- 每段任务改完就本地 git commit，提交信息写清做了什么。
- 不要 git push、不要部署上线、不要全局安装、不要建 launchd/crontab 定时任务、不要删除项目文件或改项目目录以外的东西；需要时停下来说明。
- 不要读取或打印 ~/.zshrc 里的密钥等凭证。
- 不编造数据：查不到就留「—」或标明待确认。
