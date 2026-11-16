# 自行车车库 · 桌面组件 App

一个**本地优先**的 Flutter 应用：管理自己的自行车（车型、图片、位置、里程、配置参数），
把其中一辆放到 Android 桌面小组件上随时查看，点击组件直接跳回详情页。

> 项目早期是「Flutter + FastAPI 后端 + 联网搜图」的 Demo，后来全面改为本地架构。
> 现在**只有「联网查车型参数」这一个功能会发 HTTPS 请求**，且服务端地址与密钥完全由用户自己配置；
> 其余功能（车型目录、图片、车库、骑行、保养、组件）全部离线可用。
> 早期 FastAPI 原型已归档到 `archive/backend-fastapi/`，当前 App 不依赖它；`architecture.svg` 已按现状重画。

---

## 一、功能

| 位置 | 能力 |
|---|---|
| 首页 | 按品牌 / 型号 / 类别模糊搜索内置 9 款车型；一键加入车库；查看全部车型 |
| 添加 / 编辑 | 相册上传图片；本地车型库预填；**联网查参数自动填充**；品牌、型号、类别、年份、价格、主色、描述、常驻位置、已行驶里程；配置参数动态增删键值对 |
| 我的 | 车库列表、编辑、删除、设为桌面组件、**记里程快捷录入**、联网查询设置入口、**一键导出 / 导入备份** |
| 车辆详情 | **记一次骑行（+N km）**、**按里程保养提醒**、**停车位置记录**、AI 参数核对提示、设为组件、加入/移除车库 |
| 车库统计 | 车辆总数 / 总价值 / 均价；**累计骑行 / 本月骑行 / 次数**；**最近骑行记录**；类别分布动画条形图；价格 TOP3 |
| 桌面组件 | 4×2 详细版与 2×2 精简版两个独立尺寸，点击组件深链跳回详情页 |
| 数据 | `my_bikes.json` 原子写入、坏记录隔离、损坏文件自动备份；骑行日志、保养记录、查询配置各自独立文件；上传图片统一管理并在删除时清理；**导出/导入 zip 备份（车辆/骑行/保养/图片，密钥不进包，导入按合并不覆盖）** |

### 隐私说明

- **无账号、无云同步**：不注册、不登录，所有数据只存在你手机的 App 私有目录里。
- **默认完全离线**：车型目录、图片、车库、骑行、保养、桌面组件全部本地运行，不联网。
- **唯一联网点**：只有你主动点「联网查参数」时，才向你自己在设置里填的服务端发一次 HTTPS 请求；
  API Key 明文存于应用私有目录（`lookup_config.json`），**不进代码、不进 APK、不进备份包、不参与系统备份**。
- **备份包可控**：导出的 zip 由你自行选择保存位置（网盘 / 发给自己 / 本地文件），App 不上传任何数据。
- **系统备份与换机迁移**：联网密钥 `lookup_config.json` 在 Android 11 及以下由
  `backup_rules.xml`（`fullBackupContent`）排除；Android 12+ 由 `data_extraction_rules.xml`
  排除，且同时覆盖**云备份**与**设备间直传（D2D）**——旧的 `fullBackupContent` 规则
  在 Android 12+ 不影响 D2D 换机直传，必须靠新规则。车库数据本身允许系统备份与迁移。
- **申请的权限**：`INTERNET`（仅主动查询时用）；`WAKE_LOCK` / `ACCESS_NETWORK_STATE` /
  `RECEIVE_BOOT_COMPLETED` / `FOREGROUND_SERVICE`（桌面组件依赖的 `home_widget` /
  WorkManager 合并进来，用于按系统调度刷新组件）。不申请定位、通讯录、短信、相机权限。
  应用内「我的 → 云设置 → 隐私与权限说明」可直接查看同一份说明。

### 联网查车型参数（可选功能）

在添加/编辑页填好品牌与型号，点「联网查参数并填充」即可让大模型返回规格并填入表单。

1. 「我的」右上角云形图标 → **联网查询设置**。
2. 选服务预设（DeepSeek / 腾讯混元 / 通义千问 / OpenAI / 自定义），或自己填 **base url**、**模型名**、**API Key**，三个字段都可编辑。
3. 点「测试连接」确认能通，再「保存」。
4. 回到添加页点查询 → 弹出结果预览 → 确认「采用并填充」。

设计约束：

- 只走 **OpenAI 兼容的 `/chat/completions`**，用 `dart:io` 直连，没有新增依赖、没有自建后端。
- 密钥只写进手机应用私有目录的 `lookup_config.json`，**不进代码、不进 APK、不进版本库**。
- 结果带 `specSource: 'ai'` 标记，编辑页与详情页显示「请与实车核对」提示，可一键清除标记。
- 查询**不会覆盖**用户已上传的图片、已行驶里程、常驻位置、停车位置；同名参数覆盖、新参数追加。
- 服务端端点与模型名会随厂商调整，报「模型不存在」时按控制台填写即可。
- 调用会产生你所在服务商的费用；不点查询就完全不联网。

### 导出 / 导入备份（换机不丢数据）

「我的」右上角**备份图标**导出：生成 zip 交给系统分享（存网盘 / 发给自己 / 存文件均可）；
**还原图标**导入：从系统文件选择器挑这个 zip 恢复。

- 包内：车辆、骑行、保养 JSON + 用户上传的图片；附 `manifest.json` 标注 `schemaVersion` 与导出时间。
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

### 真机截图

`docs/screenshots/` 下的 5 张图均为 Pixel_10 模拟器实跑截取（2026-11-16）：
首页搜索、车库空态与车辆卡、记骑行弹窗、导入恢复结果、桌面组件外观。

### 桌面组件展示内容

| | 4×2 详细版 | 2×2 精简版 |
|---|---|---|
| 品牌型号 | 是，左上角 | 是，顶部 |
| 已行驶里程 | 是，大号数字 + km | 是，数字 + km |
| 里程进度条 | 是，距下一个整千公里 | 否 |
| 类别标签 | 是，左下角胶囊 | 否 |
| 常驻位置 | 是，右上角 | 否 |
| 车辆图 | 是，透明底抠图 + 落地投影 | 是，放大占满下半部 |
| 价格 / 更新时间 | 否，已移除 | 否，已移除 |

进度条目标由 `lib/odo_goal.dart` **单点计算**（严格大于当前里程的下一个整千公里：
4236→5000、4000→5000），Dart 算好后通过 `bike_odo_goal` 推给原生，Kotlin 只负责绘制。

两个尺寸都配了 `previewImage`（见 `res/drawable/widget_preview*.png`），Android 12+ 组件选择器里
直接显示真实外观而非空白图标；预览图由 `tools/gen_widget_preview.py` 按布局与配色生成，
布局改了重跑脚本即可，脚本用 xim-img conda 环境的 Pillow 执行。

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
│   │   ├── models.dart         # Bike 模型 + JSON + copyWith（含 AI 来源、停车位置）
│   │   ├── local_data.dart     # 内置 9 款车型目录 + 本地模糊搜索
│   │   ├── bike_store.dart     # 车库持久化（原子写 / 容错 / 图片管理）
│   │   ├── bike_lookup.dart    # 车型联网查询：OpenAI 兼容调用 + 结构化解析
│   │   ├── lookup_config.dart  # 服务配置与密钥（本机文件持久化）
│   │   ├── odo_goal.dart       # 里程进度条目标（纯 Dart，可单测）
│   │   ├── ride_store.dart     # 骑行日志与统计（纯函数可单测）
│   │   ├── maintenance.dart    # 自行车按里程保养规则（纯函数可单测）
│   │   ├── ride_actions.dart   # 「记一次骑行」共用交互 + 组件刷新
│   │   ├── backup.dart         # 备份纯逻辑：打包/解包/版本校验/合并计划（可单测）
│   │   ├── backup_io.dart      # 备份 IO：读写 zip、系统分享、文件选择器、导入落盘
│   │   ├── widget_helper.dart  # 离屏渲染车图 + 推送数据到两个 Provider
│   │   ├── bike_placeholder.dart
│   │   └── screens/            # home / profile / detail / add_bike / stats / lookup_settings / privacy
│   ├── test/
│   │   ├── core_test.dart      # 模型、搜索、里程碑、解析容错、保养、骑行统计
│   │   ├── backup_test.dart    # 备份纯逻辑 14 条
│   │   ├── backup_io_test.dart # 备份 IO 往返 5 条（临时目录真文件读写）
│   │   └── ui_test.dart        # 6 个页面渲染冒烟 8 条
│   ├── tools/
│   │   ├── gen_widget_preview.py  # 组件预览图（按真实布局绘制）
│   │   └── gen_launcher_icons.py  # 启动图标（自适应 + 各密度）
│   ├── assets/bikes/           # 车图（仅 vook_one_widget.png 打进 APK，其余为设计素材）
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
| applicationId / namespace | `com.feige.bikegarage` |
| release 签名 | 独立 keystore（`android/keystore/bike-release.jks`），口令在 `android/key.properties` |
| R8 | 已开启 `isMinifyEnabled` + `isShrinkResources`；`proguard-rules.pro` 保留 WorkManager / Room / home_widget / Flutter 反射类 |
| 启动图标 | 自适应图标（`mipmap-anydpi-v26` + foreground/background）+ 各密度方形/圆形图标；启动页品牌主色 + 自行车（脚本 `tools/gen_launcher_icons.py`） |
| 系统备份 | `fullBackupContent`（Android ≤11）+ `dataExtractionRules`（Android ≥12，云备份与 D2D 均排除密钥） |
| 权限 | INTERNET（主动查询）+ home_widget 带入的 WorkManager 4 项；无定位 / 通讯录 / 短信 / 相机 |
| 交付形态 | release APK（universal）、AAB、分 ABI APK；LICENSE（MIT）与 CI 工作流 |

> ⚠️ **私钥与口令绝不入库**（顶层 `.gitignore` 与 `flutter_app/.gitignore` 已拦截 `*.jks`、`key.properties`）。
> `key.properties` 缺失时构建自动回退 debug 签名，保证 clone 后仍能跑 `flutter run --release`。
> **请另行备份 `bike-release.jks` 和口令**：丢失后将无法再发布同一包名的更新。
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
- 状态管理仍是回调 + `ValueKey` 重建，车少够用，暂未引入 Riverpod 等框架。
- `home_widget` 插件使用旧版 KGP，构建有兼容性警告；未来 Flutter 版本升级时需关注。

---

## 五、后续值得做的方向（按优先级）

1. **车架号防盗登记**：存车架号 + 购买凭证照片，丢车报案时直接调出。
2. **本地里程提醒**：每月一次本地通知「记一下这个月骑了多少」，App 唯一能主动被想起的通道。
3. **配件 / 改装清单与本地成就**：都无需服务端，适合作为纯本地增强。
4. **骑行轨迹记录**：需要定位权限与前台服务，建议单独评估后再做。
5. **iOS WidgetKit**：复用 `HomeWidget.saveWidgetData` 的同一份数据。
