# 自行车车库 · 桌面组件 App

一个**本地优先**的 Flutter 应用：管理自己的自行车（车型、图片、位置、里程、配置参数），
把其中一辆放到 Android 桌面小组件上随时查看，点击组件直接跳回详情页。

> 项目早期是「Flutter + FastAPI 后端 + 联网搜图」的 Demo，后来全面改为本地架构。
> 现在**只有两处会发 HTTPS 请求，且都必须你主动点**：「联网查车型参数」与统计页的
> 「让 AI 分析」（骑行建议）；服务端地址与密钥完全由用户自己配置，AI 建议默认走本地规则。
> 其余功能（车型目录、图片、车库、骑行、保养、组件）全部离线可用。
> 早期 FastAPI 原型已归档到 `archive/backend-fastapi/`，当前 App 不依赖它；`architecture.svg` 已按现状重画。

### 快速上手

```bash
git clone https://github.com/NF000/bike-garage.git bicycle && cd bicycle
cd flutter_app
flutter pub get
flutter test && flutter analyze   # 220+ 项测试 + 静态分析
flutter run                       # 真机 / 模拟器；无签名文件也能跑
```

不需要后端、账号或 API Key——默认完全离线，联网功能由用户自己配置。
贡献代码前请看 [`CONTRIBUTING.md`](CONTRIBUTING.md)；完整构建与发布说明在 [第四节](#四构建与运行)，
版本要求见 [`ENVIRONMENT.md`](ENVIRONMENT.md)。项目采用 MIT 协议（[`LICENSE`](LICENSE)）。

---

## 一、功能

| 位置 | 能力 |
|---|---|
| 首页 | 车库总里程 / 待保养数 / 本月花费三数概览；展示用户自己的车辆；空态引导添加 |
| 添加 / 编辑 | 相册上传图片；本地车型库（仅 VOOK ONE）预填；**联网查参数自动填充**；品牌、型号、类别、年份、价格、主色、描述、常驻位置、已行驶里程；配置参数动态增删键值对 |
| 我的 | 车库列表、编辑、删除、设为桌面组件、**记骑行（里程 + 花费）**、**导入骑行记录（GPX / TCX / FIT，可多选）**、**骑行记录管理（列表 / 筛选 / 改 / 删）**、联网查询设置入口、**一键导出 / 导入备份** |
| 车辆详情 | **记一次骑行（+N km / 花费）**、**部件档案（里程 + 天数双阈值；累计里程 / 安装日期 / 购买价 / 退役；换新、跨车复用）**、**保养/换件历史时间线（日期、里程快照、花费、备注）**、**每公里成本（含配件投入）**、**到期日期预测（近 3 个月真实月均外推）**、停车位置记录、AI 核对提示、设为组件 |
| 车库统计 | 车辆总数 / 总价值 / 均价；累计骑行 / 本月骑行 / 次数；**逐车每公里成本（含保养花费）**；最近骑行记录；自持轻量柱状图里程趋势（点击看 tooltip）；类别分布；价格 TOP3 |
| 桌面组件 | 4×2 详细版与 2×2 精简版两个独立尺寸；浅蓝卡 + 大里程 + 一道亮蓝进度 + 银灰白车黑轮（透明底，与 App 同款）+ **快捷圆钮直达记账/保养**；点击组件深链跳回详情页 |
| 数据 | `my_bikes.json` 原子写入、坏记录隔离、损坏文件自动备份；骑行日志、`maintenance_items.json`（双阈值保养项）、`service_log.json`（**只增不改的保养历史**）、查询配置各自独立文件；上传图片统一管理并在删除时清理；**zip 备份覆盖以上全部数据 + `garage_report.csv`（四类明细），密钥不进包，导入按合并不覆盖** |

### 隐私说明

- **无账号、无云同步**：不注册、不登录，所有数据只存在你手机的 App 私有目录里。
- **默认完全离线**：车型目录、图片、车库、骑行、保养、到期通知、桌面组件全部本地运行，不联网。
- **码表文件本地解析**：导入 GPX / TCX / FIT 只读你选中的文件字节，解析完即丢弃，不上传、不申请定位权限。
- **联网两处，都必须你主动点**：（1）添加 / 编辑页的「联网查参数」；（2）车库统计页
  「骑行建议」卡片上的「让 AI 分析」——不点按钮时该卡片只用本地规则，完全不联网。
  API Key 明文存于应用私有目录（`lookup_config.json`），**不进代码、不进 APK、不进备份包、不参与系统备份**。
- **备份包可控**：导出的 zip 由你自行选择保存位置（网盘 / 发给自己 / 本地文件），App 不上传任何数据。
- **系统备份与换机迁移**：联网密钥 `lookup_config.json` 在 Android 11 及以下由
  `backup_rules.xml`（`fullBackupContent`）排除；Android 12+ 由 `data_extraction_rules.xml`
  排除，且同时覆盖**云备份**与**设备间直传（D2D）**——旧的 `fullBackupContent` 规则
  在 Android 12+ 不影响 D2D 换机直传，必须靠新规则。车库数据本身允许系统备份与迁移。
- **申请的权限**：`INTERNET`（仅主动查询时用）；`WAKE_LOCK` / `ACCESS_NETWORK_STATE` /
  `RECEIVE_BOOT_COMPLETED` / `FOREGROUND_SERVICE`（桌面组件依赖的 `home_widget` /
  WorkManager 合并进来，用于按系统调度刷新组件）。**通知权限不随启动申请**：
  Android 13+ 需要授权时，只在「我的车库」页顶部显示一条可点的提示，
  用户点了才弹系统框，拒了也能去系统设置里补开。不申请定位、通讯录、短信、相机权限。
  应用内「我的车库 → 隐私与权限说明」可直接查看同一份说明。

### 联网查车型参数（可选功能）

在添加/编辑页填好品牌与型号，点「联网查参数并填充」即可自动填入规格。
查询走**检索增强（RAG）**：先用 Tavily 搜公开网页，再让大模型**只依据资料**提取参数，
每条参数带来源编号与可信度。

1. 「我的」右上角云形图标 → **联网查询设置**。
2. 选服务预设（DeepSeek / 腾讯混元 / 通义千问 / OpenAI / 自定义），填 **base url**、**模型名**、**API Key**。
3. 填 **Tavily 搜索密钥**（`tvly-` 开头，免费 1000 次/月）。点「测试搜索」确认能返回资料。
4. 「测试连接」确认大模型能通，再「保存」。
5. 回到添加页点查询 → 弹出结果预览（可看每条参数的来源链接与可信度）→ 确认「采用」。

设计约束：

- 大模型走 **OpenAI 兼容的 `/chat/completions`**，检索走 **Tavily `/search`**，两者都是 `dart:io` 直连，没有新增依赖、没有自建后端。
- 检索失败时**降级**为模型凭记忆回答，结果会明确标注「未联网检索」，不会静默假装准确。
- 密钥只写进手机应用私有目录的 `lookup_config.json`，**不进代码、不进 APK、不进版本库**。
- `specs` 每项可为字符串（旧格式）或 `{value, source, confidence}`（新格式），解析层兼容两者。
- **低可信参数不自动填入**——预览页标黄展示，用户对照实车手动录入，避免误采纳。
- 结果带 `specSource: 'ai'` 标记，编辑页与详情页显示「请与实车核对」提示，可一键清除标记。
- 查询**不会覆盖**用户已上传的图片、已行驶里程、常驻位置、停车位置；同名参数覆盖、新参数追加。
- 服务端端点与模型名会随厂商调整，报「模型不存在」时按控制台填写即可。
- 不点查询就完全不联网；不填搜索密钥也能用，但准确率明显下降。

### 导出 / 导入备份（换机不丢数据）

「我的」右上角**备份图标**导出：生成 zip 交给系统分享（存网盘 / 发给自己 / 存文件均可）；
**还原图标**导入：从系统文件选择器挑这个 zip 恢复。

- 包内：车辆、骑行、保养项、**保养历史** JSON + 用户上传的图片；附 `manifest.json` 标注 `schemaVersion` 与导出时间。
- **不含 `lookup_config.json`**：联网查询的 API Key 只在手机本机，绝不进分享包；导入端也只读白名单文件，被篡改塞进包的密钥不会被读取。
- 车辆图片以 `bike_images/xxx` 相对路径记录，导入时还原为本机路径，换机可用。
- **导入是「合并不覆盖」**：只补进本机没有的车辆 / 骑行 / 保养，已有的里程与位置一律保留，绝不回退。
  取舍：同一辆车在两台设备上都有更新时，本机版本优先，**备份里较新的那条里程会被丢弃**——
  导入前弹窗明确告知这一条，不隐瞒。
- 版本校验：包版本高于当前支持时拒绝导入；单条坏记录跳过；超过 50 MB（解压后 300 MB）的包拒绝，防坏包 / zip bomb。
- 导出端只打包车辆实际引用的图片（剔除孤儿图）、文件名精确到秒、防连点、私有目录最多留 3 份 zip。

完整闭环（**已做真机验证**：Pixel_10 模拟器导出 → `pm clear` 模拟重装 → 从 Downloads 选包导入 →
车库 / 里程原样恢复，见 `docs/screenshots/import_restored.png`）：
导出 → 卸载 / 换机 → 重装 → 导入 → 车库、里程、保养、图片全部回来。

### 导入骑行记录（GPX / TCX / FIT）

「我的车库 → 导入骑行记录」：从码表 / 行者 / Strava / 顽鹿 导出骑行文件，本地解析成一条骑行记录。

- **不申请定位权限、不联网**：只读你选中的那个文件，解析完即丢弃，不上传、不留副本。
- 支持三种格式：**GPX**（按轨迹点算球面距离）、**TCX**（读 `DistanceMeters`）、
  **FIT**（读二进制记录里的累计距离）。扩展名不改也能按内容嗅探，改名的 TCX 照样识别。
- 弹窗先给你看「解析到多少公里 / 哪一天 / 什么类型」，再选记到哪辆车（默认桌面组件那辆）。
- 里程按 App 的整数公里口径取整（23.4 → 23 km），**日期用文件里的开始时间**；
  里程同时摊到这辆车的全部保养项，组件在绑定时会自动刷新。
- **同一文件只导一次**：按文件内容指纹去重，重复点「导入」不会把里程翻倍；
  统计页「最近骑行」里会标出来源（如「GPX 导入」）。
- 距离超过 1000 km 或算出 0 km 的文件会被拒绝（基本可判定解析错了 / 不是骑行文件）。
- **支持一次多选多个文件**：逐个解析，坏文件只跳过它自己，好的照常导入；
  弹窗里显示文件数 / 合计里程，一次确认记到同一辆车。

### 骑行记录管理（列表 / 修改 / 删除）

「我的车库 → 骑行记录」（统计页「最近骑行 → 查看全部」也进同一个页面）：

- 全部记录按时间倒序，顶部可按**车辆**与**来源**（手动 / 导入）筛选，显示当前条数与合计里程。
- 点任意一条可改：车辆、里程、日期、花费、备注；改完**车辆总里程与这辆车每个保养项的
  「已跑公里」会按差额同步调整**（换车就原车减、新车加），不会出现「日志改了、总里程没改」。
- 右侧垃圾桶删除：删除前弹窗明确写出「会回退 N km」，删除后同样回退车辆与保养项。
- 所有回退下限为 0——手动改过总里程的用户不会被减成负数。
- 日志上限 5000 条（约够 10 年每天一条），批量导入不会再把旧记录顶掉。

### 部件档案（换装 / 退役 / 跨车复用）

详情页的「部件档案」不再只是几个保养提醒，而是一份能长期用的零件台账：

- 每个部件记：名称、里程阈值、天数阈值、**累计里程**、**安装日期**、**购买价**、备注。
- **累计里程跟件走**：保养清零的是「自上次保养」，累计里程从安装起一直涨；
  骑行只摊到**在用**部件，退役件不再摊。
- **换新**：填好新件信息后一次落盘——旧件退役（档案与累计里程保留），新件从 0 开始、
  时间轴从今天重计。中途失败不会留下「旧的退了、新的没进来」。
- **移到其他车**（轮组、码表这类）：累计里程与自上次保养都**不重置**，东西还是那件东西。
- **退役 / 恢复**：退役后不再提醒、不计入待保养数，随时可恢复；默认收起，点
  「显示已退役 N 件」展开。
- 记了购买价的部件会算进「配件投入」，并计入每公里成本（持有成本口径）。

### 真机截图

`docs/screenshots/` 下的 5 张图均为 Pixel_10 模拟器实跑截取（2026-11-16）：
首页车库列表与空态、车库空态与车辆卡、记骑行弹窗、导入恢复结果、桌面组件外观。

### 桌面组件展示内容

| | 4×2 详细版 | 2×2 精简版 |
|---|---|---|
| 品牌型号 | 是，左列顶部 | 是，顶部 |
| 已行驶里程 | 是，40sp 大号数字 + km（唯一视觉重心） | 是，30sp 数字 + km |
| 里程进度条 | 是，亮蓝，本周期（上一整千 → 下一整千）完成度，与 App 首页同一函数 | 否（2x2 紧凑省略） |
| 下次保养 | 是，状态条一行 + 剩余 km/天 | 否 |
| 常驻位置 | 是，状态条一行（优先显示**停车位置**，显示为「车在 XX」；没有再回退常驻位置） | 否（2x2 紧凑省略） |
| 车辆图 | 是，银灰车架 + 黑轮胎透明车身横跨卡片右侧（与 App 里同一辆） | 是，放大占下半 |
| 快捷圆钮 | 3 个：记骑行 / 保养 / 详情 | 1 个：记骑行 |
| 类别标签 / 价格 / 更新时间 | 否，已移除 | 否 |

**配色：浅蓝卡 + 银灰白车黑轮 + 单一亮蓝强调**（对齐九号出行组件的干净感，不做满屏渐变的 AI 味）。
卡片底 `#E9F1FB` + 0.5dp 描边 `#CEDDF0` 模拟玻璃；文字收敛到三档
`#1C2024`（里程）/ `#5B6269`（车名）/ `#8A9198`（单位、位置）。
亮蓝 `#2F7FE0` **只出现在进度条和保养提醒两处**，标题蓝点与按钮蓝描边已删。
里程数字固定深墨黑；九号参考图里的绿色里程是电动车充电态提示，自行车没有充电概念，不做状态色。
从组件深链进详情后按 HOME、再点 App 图标会回首页/我的，不会卡在详情页。
组件车身必须是 App 里那辆白车黑轮，否则用户一眼就觉得「不是我选的那辆」。
曾用亮度反相做成石墨剪影，结果白车变黑车被吐槽；现在改为**保留原配色 +
亮部压到冷银灰 `#D6DBE0` + 黑轮胎不动 + alpha 外扩 2px 石墨描边**：
浅底上轮廓清楚，仍是同一辆车。成品 `drawable-nodpi/widget_bike_light.png`
由 `tools/prepare_bike_art.py light` 生成。
**白底问题从源头解决**：内置车走静态透明图，不再经 Flutter 离屏渲染；
用户上传图仍走渲染并自适应提亮。Kotlin 通过 `widget_bike_builtin` 标记读静态图，
Dart 侧同步清空旧 `bike_image`，避免离屏产物白底贴片。

三个圆钮各自带深链 action：`bikeapp://detail/<id>?action=ride|service`，
Flutter 路由 redirect 白名单校验后交给详情页首帧触发（记账弹窗 / 保养定位）。

里程进度条的目标与百分比都由 `lib/odo_goal.dart` 的 `odoProgress()` 单点计算
（口径统一为**本周期完成度**：上一个整千 → 下一个整千，跨整千重置），
首页 hero 与 Kotlin 组件吃同一份结果，Kotlin 只负责绘制。

**刷新为什么不用 home_widget 的 `updateWidget`**：它在原生侧只是给组件接收器
`sendBroadcast`，而接收器是 `exported="false"`；在 MagicOS / EMUI 这类 ROM 上
「App 发给自己组件」的广播会被吞，表现为**第一次添加组件正常（系统自己调 onUpdate）、
之后点「更新 / 设为桌面组件」永远没反应且不报错**。现在 Flutter 写完全部数据后，
通过 `com.feige.bikegarage/widget` 通道由主进程直接调
`AppWidgetManager.updateAppWidget()` 推送 RemoteViews；返回刷新的实例数，
界面据此提示「已更新 N 个 / 桌面还没添加组件 / 失败原因」。插件广播只作兜底。

两个尺寸都配了 `previewImage`（见 `res/drawable/widget_preview*.png`），Android 12+ 组件选择器里
直接显示真实外观而非空白图标；车身图与预览图都由 `tools/prepare_bike_art.py light` 生成，
布局或配色改了重跑即可（用 `app-bicycle` conda 环境的 Pillow 执行）。

---

## 二、参考九号出行 App 的取舍（自行车 ≠ 电动车）

九号的核心是「车机联网」；自行车没有电池、没有控制器、没有车载通信，照抄会做出一堆假功能。
按「这件事在自行车上是否真实成立」逐条筛过：

| 九号能力 | 依赖 | 自行车上是否成立 | 处理 |
|---|---|---|---|
| 剩余电量 / 预估续航 / 低电量提醒 | 电池 BMS | 不成立，车没有电池 | 剔除 |
| OTA 固件升级 / 在线故障诊断 / 黑匣子 | 车机、CAN 数据 | 不成立 | 剔除 |
| 远程开关机 / 蓝牙感应解锁 / Siri 控车 | 车载通信模块 | 不成立 | 剔除 |
| 三重定位 / 异动报警 / 电子围栏 / 丢失模式 | 车载 GPS + 常在线网络 | 不成立 | 剔除 |
| 在线保养预约 / 门店 / 车友社区 / 商城 / 家庭账号 | 账号体系 + 服务端 | 纯本地单机 App 没有服务端 | 剔除 |
| 胎压胎温实时报警 | 传感器 | 不成立；但「定期检查胎压」成立 | 转成按里程保养项 |
| 车辆绑定 / 车库档案 | 无 | 成立 | 已有 |
| 骑行数据统计 / 年度报告 | 里程数据 | 成立 | 已有统计页，本轮补骑行日志 |
| 里程录入（九号由车机自动上报） | 无传感器，只能人工记 | 成立 | **本轮实现：记一次骑行 +N km** |
| 保养提醒 | 里程数据 | 成立，链条/外胎/来令片/线管都按里程保养 | **本轮实现：5 条规则 + 标记已保养** |
| 车辆位置查看 | 九号靠车载 GPS | 自行车只能人工打点 | **本轮实现：停车位置记录** |
| 小组件 / Apple Watch | 手机系统 | 成立 | Android 双尺寸组件已有 |
| 骑行轨迹记录与分享 | 手机 GPS + 后台定位权限 | 成立但代价大（权限、耗电、地图） | 建议，未实现 |
| 车架号防盗登记 | 无 | 成立，丢车报案要用 | 建议，未实现 |
| 配件 / 改装清单 | 无 | 成立，自行车改装件多 | 建议，未实现 |
| 骑行里程碑成就 / 勋章 | 本地里程即可 | 成立，无需社区 | 建议，未实现 |

本轮落地的前三项把原先「静态」的里程进度条变成了会随骑行增长的真实数据，且不引入定位权限与后台服务。

---

## 三、目录结构

```
bicycle/
├── flutter_app/                # 主工程（Flutter + Android 原生组件）
│   ├── lib/
│   │   ├── main.dart           # 双 Tab 框架、主题、组件深链监听
│   │   ├── providers.dart      # Riverpod provider 与 AppActions（写后 bump garageRevision）
│   │   ├── models.dart         # Bike 模型 + JSON + copyWith（含 AI 来源、停车位置）
│   │   ├── json_file_store.dart # 五个 store 共用的 JSON 落盘（tmp + rename / Web 分支 + write-through 缓存）
│   │   ├── json_value.dart     # JSON 数值容错（int / double / 字符串统一取整）
│   │   ├── local_data.dart     # 仅内置 demoBike（VOOK ONE）：组件默认车 / 详情页兜底 / 添加页预填
│   │   ├── theme.dart          # 设计令牌（配色 / 间距 / 动效时长）
│   │   ├── fmt.dart            # 里程 / 金额格式化（¥ + 千分位）
│   │   ├── app_icons.dart      # 自持 Lucide 图标码点（替代 lucide_icons_flutter）
│   │   ├── entrance.dart       # 零依赖入场动画（Fade + Slide，替代 flutter_animate）
│   │   ├── bike_store.dart     # 车库持久化（原子写 / 容错 / 图片管理）
│   │   ├── bike_lookup.dart    # 车型联网查询：OpenAI 兼容调用 + 结构化解析
│   │   ├── lookup_config.dart  # 服务配置与密钥（本机文件持久化）
│   │   ├── ai_advice.dart      # 骑行建议：大模型调用 + 本地规则兜底
│   │   ├── web_search.dart / web_search_io.dart / web_search_web.dart  # Tavily 检索（条件导入）
│   │   ├── web_storage.dart / web_storage_io.dart / web_storage_web.dart # 浏览器 localStorage（条件导入）
│   │   ├── odo_goal.dart       # 里程进度语义（目标 + 本周期百分比，纯 Dart，可单测）
│   │   ├── async_ui.dart       # 页面整页门禁判据（首屏才骨架，重算不闪，纯 Dart）
│   │   ├── ride_store.dart     # 骑行日志（含花费）与统计（纯函数可单测）
│   │   ├── ride_actions.dart   # 「记一次骑行」共用交互 + 组件刷新
│   │   ├── ride_import.dart / ride_import_io.dart  # GPX / TCX / FIT 解析 + 文件指纹 / 导入 IO
│   │   ├── ride_edit.dart      # 删/改一条骑行时对里程与保养项的折算（纯函数，可单测）
│   │   ├── garage_actions.dart # 车辆保存表单 → Bike 对象（保全未覆盖字段）
│   │   ├── maintenance.dart    # 部件保养项模型 + 里程/天数双周期判定 + 摊分 + 持久化（纯函数可单测）
│   │   ├── service_log.dart    # 保养/换件历史（只增不改，含里程快照与花费）
│   │   ├── service_actions.dart# 保养登记交互 + 先写历史后清零的编排
│   │   ├── cost.dart           # 每公里成本 + 到期日期预测（纯函数可单测）
│   │   ├── image_lift.dart     # 用户上传图的自适应提亮（gamma LUT）
│   │   ├── backup.dart / backup_io.dart  # 备份纯逻辑（打包/解包/版本校验/合并）与 IO（zip/分享/选择器）
│   │   ├── bike_placeholder.dart
│   │   ├── widget_helper.dart  # 离屏渲染车图 + 推送数据到两个 Provider + 原生组件直刷
│   │   ├── notification_service.dart / notification_content.dart  # 每日到期检查与通知（IO + 纯逻辑分层）
│   │   ├── widgets/            # spec_row / component_dialogs / confirm_dialog / import_ride_dialog / ride_advice_card / simple_bar_chart
│   │   └── screens/            # home / profile / detail / add_bike / stats / rides / lookup_settings / privacy
│   ├── test/                   # 26 个测试文件、220 项用例（核心逻辑 / 备份 / 组件 / 路由 / UI 冒烟等）
│   │   ├── core_test.dart      # 模型、搜索、进度语义、解析容错、保养、骑行统计
│   │   ├── backup_test.dart / backup_io_test.dart  # 备份纯逻辑 + zip 往返
│   │   ├── bike_lookup_test.dart / ai_advice_test.dart  # 联网查询与 AI 建议
│   │   ├── maintenance_store_test.dart / service_log_test.dart  # 保养项隔离与历史
│   │   ├── ride_import_test.dart / ride_import_flow_test.dart / ride_edit_test.dart  # 骑行导入与折算
│   │   ├── store_cache_test.dart / providers_test.dart / async_ui_test.dart  # 缓存 / provider / 门禁
│   │   ├── routing_test.dart / ui_test.dart  # 路由与页面渲染冒烟
│   │   └── widget_chain_test.dart / widget_update_test.dart / notification_content_test.dart  # 组件链 / 刷新 / 通知
│   ├── tools/
│   │   ├── prepare_bike_art.py    # 抠图后处理：finish/matting/light 三种模式（含组件预览图）
│   │   ├── gen_launcher_icons.py  # 启动图标（自适应 + 各密度）
│   │   ├── gen_widget_icons.py    # 桌面组件图标资源
│   │   ├── gen_widget_preview.py  # Android 12+ 组件选择器预览图
│   │   └── serve_web.py           # Web 模式本地静态服务（支持深层路由刷新）
│   ├── assets/
│   │   ├── bikes/              # vook_one_cutout.png（透明车身）+ vook_one_widget.png（实际打包）
│   │   └── fonts/lucide.ttf    # 自持字体，构建期裁到实际码点
│   └── android/
│       ├── app/src/main/
│       │   ├── kotlin/com/feige/bikegarage/  # MainActivity + 两个组件 Receiver
│       │   ├── res/layout/     # bike_widget.xml / bike_widget_small.xml
│       │   ├── res/xml/        # 两个 appwidget-provider 配置
│       │   ├── AndroidManifest.xml
│       │   └── proguard-rules.pro            # R8 keep 规则
│       ├── key.properties      # 【不入库】release 签名口令
│       └── keystore/           # 【不入库】release 私钥
├── archive/backend-fastapi/    # 【历史原型】FastAPI + 模拟数据，当前 App 不使用
├── docs/screenshots/           # 真机截图（交付证据）
├── .github/workflows/ci.yml    # CI：analyze + test + build
├── architecture.svg            # 当前架构图（已重画）
├── ARCHITECTURE.md             # 架构与数据流
├── CHANGELOG.md                # 版本变更日志
├── LICENSE                     # MIT
└── ENVIRONMENT.md              # 本机工具链版本与踩坑记录
```

---

## 四、构建与运行

```bash
cd flutter_app
flutter pub get
flutter run                       # 真机 / 模拟器
flutter build apk --release       # 产物 build/app/outputs/flutter-apk/app-release.apk
flutter build appbundle --release # Google Play 交付格式
flutter build apk --release --split-per-abi  # 分 ABI，单包更小
flutter analyze
flutter test
```

### 浏览器测试模式（不用手机模拟器）

同一套 UI 可以编译成 Web，在电脑浏览器里直接点，不需要 Android 模拟器：

```bash
cd flutter_app
flutter build web --release
python tools/serve_web.py        # 支持 /garage 等深层路由刷新，默认 8765 端口
# 浏览器打开 http://127.0.0.1:8765/
```

Web 模式会自动跳过通知 / WorkManager / 桌面组件 / 原生图片文件 IO；车库、骑行、保养、统计、
设置照常可用，数据存在浏览器 `localStorage`，刷新页面不会丢。  
浏览器里仍不可测的部分：桌面组件、系统通知、备份文件导入导出、`dart:io HttpClient` 的联网查车型，
以及相册图片的持久化。这些以真机 APK 为准。

> **本机测试注意**：WorkBuddy 会话会注入 `HTTP_PROXY` 等本地代理变量，
> `flutter test` 的 flutter_tester WebSocket 会被代理拦截，报
> `Invalid WebSocket upgrade request`。绕过方式：
> ```bash
> env -u HTTP_PROXY -u HTTPS_PROXY -u http_proxy -u https_proxy \
>   NO_PROXY=localhost,127.0.0.1 flutter test
> ```

### 发布态

| 项 | 当前值 |
|---|---|
| 当前版本 | `0.9.0+11`（versionName 0.9.0 / versionCode 11，定义在 `flutter_app/pubspec.yaml`） |
| applicationId / namespace | `com.feige.bikegarage` |
| release 签名 | 独立 keystore（`android/keystore/bike-release.jks`，alias `bike-release-2026`，RSA 2048 / 10950 天），口令在 `android/key.properties`；证书 SHA-256 `66:0B:21:C3:...:A8:77:CA:21:BC`，2026-12-06 轮转，旧证书已作废 |
| R8 | 已开启 `isMinifyEnabled` + `isShrinkResources`；`proguard-rules.pro` 保留 WorkManager / Room / home_widget / Flutter 反射类 |
| 启动图标 | 自适应图标（`mipmap-anydpi-v26` + foreground/background）+ 各密度方形/圆形图标；启动页品牌主色 + 自行车（脚本 `tools/gen_launcher_icons.py`） |
| 系统备份 | `fullBackupContent`（Android ≤11）+ `dataExtractionRules`（Android ≥12，云备份与 D2D 均排除密钥） |
| 权限 | INTERNET（主动查询）+ home_widget 带入的 WorkManager 4 项；无定位 / 通讯录 / 短信 / 相机 |
| 交付形态 | release APK（universal）、AAB、分 ABI APK；LICENSE（MIT）与 CI 工作流 |

最新安装包见 [GitHub Releases](https://github.com/NF000/bike-garage/releases)：当前提供 arm64 单包（21.9 MB），模拟器与 32 位老机按上文命令自构建。

> ⚠️ **私钥与口令绝不入库**（顶层 `.gitignore` 与 `flutter_app/.gitignore` 已拦截 `*.jks`、`key.properties`）。
> `key.properties` 缺失时构建自动回退 debug 签名，保证 clone 后仍能跑 `flutter run --release`。
> **请另行备份 `bike-release.jks` 和口令**：丢失后将无法再发布同一包名的更新。
>
> **签名轮转（2026-12-06）**：已换成新证书（alias `bike-release-2026`，SHA-256 `66:0B:21:C3:...:A8:77:CA:21:BC`），
> v0.9.0 及更早的旧签名包不再延续升级链，已安装旧版的用户需**卸载重装**。
> 新旧签名材料均已备份到项目外的 `D:\backup\bike-garage-signing\`（`v0.9.0\` 旧 / `new-2026-12-06\` 新）。
>
> 包名已由 `com.example.bike_showcase` 改为 `com.feige.bikegarage`，属于新 App：
> 手机上的旧包需卸载，车库数据与桌面组件都要重新添加（改包名无法迁移数据）。

### 使用桌面组件
1. App 内把车加入车库 → 「我的」→「设为桌面组件」（或详情页直接设）。
2. 回到桌面长按空白处 → 小组件 → 选择「自行车 · 详细（4×2）」或「自行车 · 精简（2×2）」。
3. 点击组件 → 直接打开该车详情页（冷启动 / 热启动均可）。

### 仍存的限制
- 只实现了 Android 组件；iOS 的 WidgetKit 尚未实现。
- 联网查参数依赖用户自备大模型 Key，且 AI 结果需人工核对；没有接入可信的结构化车型库。
- 状态管理已全量迁到 Riverpod + go_router：页面只读 provider、写操作统一收口，本地数据仍存 JSON 文件、无后端。
- 保养采用里程 + 天数双周期（谁先到算谁），WorkManager 每天本地检查一次推通知；同日同状态只提醒一次，通知点击直达对应车辆详情。
- `home_widget` 插件使用旧版 KGP，构建有兼容性警告；未来 Flutter 版本升级时需关注。

---

## 五、后续值得做的方向（按优先级）

1. **车架号防盗登记**：存车架号 + 购买凭证照片，丢车报案时直接调出。
2. **配件 / 改装清单**：把改装件与费用记进成本账，纯本地增强。
3. **部件级档案**：每个零件独立寿命、换装/退役时间线、跨车复用（见 CHANGELOG 0.6.0 的竞品分析结论）。
4. **胎压计算器**：按骑手重 + 车重 + 胎宽给建议区间，零权限纯本地。
5. **本地成就 / 里程碑**：本地里程即可做，成本不高但价值有限。
6. **骑行轨迹记录**：需要定位权限与前台服务，建议单独评估后再做。
7. **iOS WidgetKit**：复用 `HomeWidget.saveWidgetData` 的同一份数据。

> 2026-11-28 已落地：保养/换件历史、每公里成本、到期日期预测（0.5.0）；
> 导入骑行记录 GPX / TCX / FIT（0.6.0）；骑行记录管理（列表 / 改 / 删，0.7.0）；
> 部件档案（累计里程 / 换新 / 退役 / 跨车复用，0.8.0）。
> 下一步按竞品分析：**无账号的准自动采集**（授权一个目录，开 App 自动扫描新导出的文件）。

## 六、轻量化重构记录（2026-12-05）

在不改变架构、不削减功能、不牺牲性能的前提下完成三块代码级瘦身，220 项测试全绿：

| 块 | 做了什么 | 收益 |
|---|---|---|
| 依赖收敛 | 移除 `dio` / `flutter_animate` / `lucide_icons_flutter` / `fl_chart`，换成项目自持实现（HttpClient / Entrance / 自持图标字体 / SimpleBarChart） | 运行时依赖 20 → 16，连带移除 3 个传递依赖；APK 少打包 3.15 MB 从未被引用的 Lucide 权重字体 |
| 启动路径 | 首帧前只保留通知回调注册；WorkManager / 前台保检查 / 组件刷新挂到 main 的 postFrame；组件刷新从固定等 3 秒改为「先试后失败重试」 | 首帧前平台通道从 6 次降到 1 次，快启动路径不再白等 3 秒 |
| 数据层 | `JsonFileStore` 加 write-through 字符串缓存，写后立即同步；路径隔离 + 外部写入可感知 | 版本号 bump 后 8 个 provider 重算不再重读磁盘，只走内存 |

新增文件：`lib/app_icons.dart`、`lib/entrance.dart`、`lib/widgets/simple_bar_chart.dart`、`test/store_cache_test.dart`。

决策明细与「为什么这么做 / 不做什么」见 `ARCHITECTURE.md` 末尾的「轻量化重构决策记录」。
ABI 体积属于构建层（`flutter build apk --split-per-abi` 或 `--target-platform`），不在本次代码重构范围。
