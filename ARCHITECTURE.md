# 架构说明

当前是**本地优先架构**：车库、图片、骑行、保养、组件数据全部在手机本地；
只有「联网查车型参数」会在用户主动点击时，向用户自己配置的大模型服务发一次 HTTPS 请求。
没有自建后端、没有服务器、没有账号体系。`architecture.svg` 已按本文重画，两者一致。

```mermaid
flowchart TB
    subgraph App["Flutter App（进程内）"]
        UI["双 Tab UI\n首页=我的车辆概览 / 我的车库=管理 / 详情 / 编辑 / 统计 / 设置"]
        Catalog["local_data.dart\n仅 demoBike（VOOK ONE）+ 模糊搜索"]
        Lookup["bike_lookup.dart\n车型查询 + 结构化解析容错"]
        Config["lookup_config.dart\n服务地址 / 密钥（本机文件）"]
        Store["bike_store.dart\nmy_bikes.json（原子写 / 容错）"]
        Ride["ride_store.dart / maintenance.dart\n骑行日志 / 保养记录"]
        Goal["odo_goal.dart\n进度条目标（纯函数，可单测）"]
        Helper["widget_helper.dart\n离屏渲染车图 + saveWidgetData"]
        Backup["backup.dart（纯逻辑）\nbackup_io.dart（文件 IO）\nzip 导出 / 导入，合并不覆盖"]
        UI --> Catalog
        UI --> Lookup
        Config --> Lookup
        UI --> Store
        UI --> Ride
        UI --> Helper
        UI --> Backup
        Goal --> Helper
        Store --> Helper
        Backup <--> Json
        Backup <--> Images
    end

    subgraph LLM["外部大模型 API（仅按需）"]
        Chat["OpenAI 兼容 /chat/completions\n端点 / 模型名 / 密钥均由用户填写"]
    end

    subgraph Files["手机私有目录（path_provider）"]
        Json["my_bikes.json / ride_log.json\nmaintenance.json / lookup_config.json"]
        Images["bike_images/ + 组件渲染 PNG"]
    end

    subgraph Native["Android 原生（系统桌面进程）"]
        Prefs["HomeWidget SharedPreferences\n文字数据 + 渲染图路径"]
        Large["BikeWidgetReceiver 4x2\nbike_widget.xml"]
        Small["BikeWidgetReceiverSmall 2x2\nbike_widget_small.xml"]
        Prefs --> Large
        Prefs --> Small
    end

    Lookup -->|"① 仅主动查询时 HTTPS"| Chat
    Chat -->|"② 返回结构化 JSON"| Lookup
    Store <--> Json
    Config --> Json
    Helper -->|"③ 离屏渲染落盘"| Images
    Helper -->|"④ 写数据 + 逐个发 APPWIDGET_UPDATE"| Prefs
    Images -->|"⑤ RemoteViews 按路径解码"| Large
    Images --> Small
    Large -->|"⑥ 点击：bikeapp://detail/&lt;id&gt;"| UI
    Small -->|"⑥ 点击：bikeapp://detail/&lt;id&gt;"| UI
    UI -->|"⑦ 深链优先查车库，再回退目录"| Store
```

## 各层职责

| 层 | 技术 | 关键文件 | 职责 |
|----|------|----------|------|
| UI | Flutter / Material 3 dark + 自持图标与入场动画 | `lib/main.dart`、`lib/screens/`、`lib/app_icons.dart`、`lib/entrance.dart` | 九号式深色视觉：近纯黑底 + 深灰卡片 + 大数字 hero + 圆形功能钮 + 扁平 Tab；双 Tab 导航、车库管理、编辑、统计、设置、深链路由；`theme.dart` 集中 token，页面零逐页硬编码 |
| 路由 | go_router 18 | `lib/main.dart` 的 `createAppRouter()` | 全量具名路由：`/` 首页、`/garage` 车库（StatefulShellRoute 双分支）、`/detail/:id`、`/add-bike`、`/bike/:id/edit`、`/stats`、`/settings`、`/settings/privacy`；深链只传 id；组件圆钮带 `?action=ride\|service` 白名单，详情页首帧触发对应交互 |
| 状态 | flutter_riverpod 3 | `lib/providers.dart` | 全量迁移：页面只读 provider（`bikes`/`rides`/`maintenance`/`maintenanceItems`/`widgetBikeId`/`lookupConfig`/`bikeById`），只写 `appActionsProvider`；两条版本号驱动自动刷新，无回调、无 ValueKey 重建 |
| 车型目录 | 纯 Dart 常量 | `lib/local_data.dart` | 仅保留 `demoBike`（VOOK ONE），本地模糊匹配用于添加页预填与详情页兜底；无匹配返回空，由 UI 引导联网查 / 手填，不在首页展示 |
| 联网查询 | `dart:io` HttpClient | `lib/bike_lookup.dart` | 调 OpenAI 兼容 `/chat/completions`；超时/HTTP/JSON 错误中文化；结果收敛到类别白名单；仅 HTTPS + 拒重定向防密钥外泄 |
| AI 骑行建议 | dart:io HttpClient | `lib/ai_advice.dart`、`lib/widgets/ride_advice_card.dart` | **默认不联网**：卡片先给 `localRideAdvice()` 本地规则结果，只有点「让 AI 分析」才发一次请求；复用同一份配置，仅 HTTPS、禁跟随重定向、输入只传聚合数字；失败静默保留本地建议。与车型查询共用 HttpClient 模式，不引入 dio 整条依赖链 |
| 查询配置 | 本地 JSON 文件 | `lib/lookup_config.dart` | 服务地址、模型名、密钥只存手机私有目录，不进代码与 APK |
| 持久化 | JSON + 文件 | `lib/bike_store.dart`、`lib/json_file_store.dart` | 原子写、单条坏记录跳过、损坏备份、图片导入与孤儿清理；五个 store 的「读原始串 / tmp+rename / Web 分支」统一由 `JsonFileStore` 提供，落盘策略只维护一处；`JsonFileStore` 带会话内 write-through 字符串缓存，写后同步、路径隔离，避免版本号 bump 后 8 个 provider 重读磁盘 |
| 备份导出 / 导入 | zip + 系统分享 | `lib/backup.dart`、`lib/backup_io.dart` | 纯逻辑与 IO 分层；密钥白名单不进包；合并不覆盖；体积上限；新增 `garage_report.csv` 人类可读明细与 `maintenance_items.json` 恢复；真文件往返测试 |
| 骑行 / 保养 | 纯 Dart + JSON | `lib/ride_store.dart`、`lib/maintenance.dart`、`lib/ride_actions.dart` | 骑行日志含花费；部件保养项各自持有已跑公里 + 里程阈值与上次保养时间 + 天数阈值；`maintenanceStatus(it, now)` 单点算双轴「谁先到算谁」，一次骑行里程只摊到该车所有项目，组件/首页/详情/通知共用同一判定 |
| 骑行文件导入 | 纯 Dart（`xml`）+ 系统文件选择器 | `lib/ride_import.dart`、`lib/ride_import_io.dart` | GPX 按轨迹点算球面距离、TCX 读 `DistanceMeters`、FIT 读二进制累计距离；文件内容指纹写进 `RideEntry.source` 去重，日期取文件里的开始时间；解析与 IO 分层，解析层可单测 |
| 骑行记录管理 | 纯 Dart 折算 + 列表页 | `lib/ride_edit.dart`、`lib/screens/rides_screen.dart` | 删 / 改一条骑行时，按 `applyRideChange` 把里程差额同步回退到车辆总里程与该车每个保养项的已跑公里（换车则原车减、新车加，下限 0）；列表按车辆 / 来源筛选 |
| 部件档案 | 纯 Dart + JSON | `lib/maintenance.dart`（`MaintenanceItem` / `MaintenanceItemStore`） | 每件记累计里程（跟件走、不随保养清零）、安装日期、购买价、退役状态；换新 = 退役旧件 + 新件一次落盘；跨车复用只改 `bikeId`，里程不重置；退役件不摊里程、不提醒 |
| 到期通知 | flutter_local_notifications + workmanager | `lib/notification_content.dart`、`lib/notification_service.dart` | 纯逻辑（聚合文案 / 稳定哈希 / 指纹去重）与 IO 分层；每日后台读本地 JSON 判定到期；**通知权限由用户主动开启**（车库页提示条 → 点才申请，启动不弹）；通知 payload 只带车 id，点击走 go_router 深链 |
| 车库读写编排 | 纯 Dart（不依赖 BuildContext） | `lib/garage_actions.dart` | 加入车库去重、删车时组件回退、保存后孤儿图清理与按条件刷组件、表单构车；从各 Screen 抽出，可单测 |
| 组件桥 | `home_widget` 0.9.2+1 + 自定义直刷通道 | `lib/widget_helper.dart`、`MainActivity.kt` | 按真实宽高比离屏渲染车图、写 SharedPreferences；刷新走 `com.feige.bikegarage/widget` 直调 `AppWidgetManager.updateAppWidget`（不依赖广播）；`buildWidgetData` 为纯函数，数据组装可单测；返回刷新实例数供界面提示 |
| 进度语义 | 纯 Dart | `lib/odo_goal.dart` | 唯一的进度语义来源：`odoProgress()` 一次给出目标 / 周期起点 / 比例 / 剩余。App hero 吃 `fraction`，原生组件吃 `percent`（经 `bike_odo_progress`），两端都不自己算百分比 |
| 异步渲染判据 | 纯 Dart | `lib/async_ui.dart` | `isFirstLoad` / `firstLoadPending`：页面整页门禁只看有没有值、有没有错，不看 `isLoading`，避免写操作引发的重算把整页刷成骨架 |
| 桌面组件 | Kotlin AppWidgetProvider + RemoteViews | `BikeWidgetReceiver.kt`、`res/layout/*.xml` | 浅蓝白玻璃卡：读数据填控件、亮蓝进度、车辆图、3 个圆钮各带 action 深链；内置白车离屏渲染时替换为带轮廓的浅底专用图 |
| 历史原型 | Python FastAPI | `archive/backend-fastapi/` | 早期联网搜图 Demo，**当前 App 不引用** |

## 关键数据流

**配置一辆车 → 上组件**

1. 用户编辑车辆 → `BikeStore.add()` 原子写 `my_bikes.json`，上传图片落到 `bike_images/`。
2. 点「设为桌面组件」→ `updateBikeWidget()` 先按图片真实宽高比离屏渲染成 PNG
   （冷启动画布未就绪时延迟重试），再把车型、类别、位置、里程、里程进度目标、
   下次保养名称/剩余/状态/刻度和渲染图路径写入 HomeWidget 的 SharedPreferences。
3. 对 `BikeWidgetReceiver` 和 `BikeWidgetReceiverSmall` **逐个**调用 `updateWidget`
   ——两个尺寸是独立 Provider，漏一个就会留旧数据。
4. 原生 `onUpdate` 读 SharedPreferences 填 RemoteViews；点击整卡通过
   `HomeWidgetLaunchIntent` 带 `bikeapp://detail/<id>` 拉起 App。
5. `main.dart` 监听冷启动与运行中两种深链事件，校验后 `go('/detail/<id>')`；详情页由 `bikeByIdProvider` 优先取车库版本、回退内置目录，深链与列表点击完全同构。

**联网查车型参数（可选链路）**

1. 「我的 → 联网查询设置」把 base url / 模型名 / API Key 写进 `lookup_config.json`。
2. 添加页填品牌型号 → `BikeLookupService.fetch()` 用 `dart:io` POST 到 `${baseUrl}/chat/completions`，
   system prompt 强约束输出固定 JSON，禁止编造数值。
3. 解析时剥离 markdown 代码块、截取首尾花括号、字段逐个容错；类别必须收敛到表单下拉框白名单，
   否则 `DropdownButtonFormField` 会断言失败。
4. 结果先弹预览让用户确认，再填充表单；**不覆盖**图片、里程、常驻位置、停车位置。
5. 保存时写 `specSource: 'ai'`，详情/编辑页显示核对提示，用户可一键清除标记。

**记一次骑行 → 进度条动起来**

`askRideKm()` 弹窗收公里数 → `AppActions.logRide()` 调纯编排 `recordRide()`：
`Bike.copyWith(odometerKm: old + n)` 写回车库 → `RideStore.add()` 追加日志 → 若该车正在组件上则 `updateBikeWidget()` 立即刷新 → 统一 bump 让各页面自动重取。
保养提醒由 `maintenance.dart` 按「严格下一个周期」推算，点「已保养」把当前里程记为新基线。

**导出 → 导入备份（换机不丢数据）**

1. 「我的 → 导出」：`backup_io.dart` 读私有目录的 `my_bikes.json` / `ride_log.json` /
   `maintenance.json` 与车辆实际引用的图片，`backup.dart` 打成 zip（附 `manifest.json`
   带 `schemaVersion`），交给系统分享。密钥 `lookup_config.json` 从不在读取列表里，
   且 `kBackupAllowedFiles` 白名单在纯函数层二次保证。
2. 「我的 → 导入」：文件选择器选 zip → 校验体积（≤50 MB，解压 ≤300 MB）与
   `schemaVersion` → `planRestore()` 纯函数算合并计划（本地优先、按 id / 三元组 / key 去重，
   图片相对路径还原）→ 只写实际新增的图片与记录 → store 层原子落盘并刷新组件。
3. 取舍：同一辆车跨设备互导时本机版本优先，备份里较新的里程会被丢弃；导入前弹窗明示。
4. 验证：`test/backup_test.dart`（纯逻辑 14 条）+ `test/backup_io_test.dart`
   （临时目录真文件往返 5 条）+ Pixel_10 模拟器真机 `pm clear` 后导入恢复。

**为什么组件不用远程图片**：RemoteViews 只能显示本地 Bitmap，且 Binder 有事务大小限制；
所以车图必须先离屏渲染落盘，再以文件路径交给原生解码。

## 设计取舍

- **RemoteViews 白名单**：布局里只能用 `ImageView` 等白名单控件，裸 `View` 会让组件加载失败；
  投影因此不能运行时绘制，改为烘焙进 PNG。
- **双 Provider 而非单 Provider 自适应**：两个尺寸各有独立布局与 receiver，逻辑共用一个基类，
  刷新时必须循环通知两次。
- **部件的两条里程轴**：`km` 是「自上次保养」，参与双阈值判定与提醒；
  `totalKm` 是「从安装起累计」，保养不清零、换车不清零，用于判断这件到底用了多久。
  分开之后才能同时回答「该不该保养」和「这件值不值」。退役（`retiredAt > 0`）表示不在车上：
  不摊里程、不提醒、不计入待保养数，但档案留着可恢复。
  换新用 `replaceWith` 一次落盘，避免「旧的退役了、新的没进来」；跨车复用只改 `bikeId`。
  旧数据没有 `totalKm` 时按 `km` 兜底，不凭空丢历史。
- **删改骑行必须回退里程**：`applyRideChange` 是唯一收口——一条记录对「车辆总里程」和
  「该车每个保养项」各贡献 `km`，删除就减回去、改里程补差额、换车两边各移一次，
  下限 0（用户可能手改过总里程，不能减成负数）。不这么做就会出现「日志改了、总里程没改」，
  用户会直接不信这个 App 的数字。编辑日期用文本 `YYYY-MM-DD` 而不是 `showDatePicker`：
  后者要拉 `flutter_localizations`，为修一个日期引入本地化依赖不划算。
- **导入只读字节、不碰权限**：GPX / TCX / FIT 的解析全在纯 Dart 层（`ride_import.dart`），
  XML 按 local name 找节点（兼容带命名空间前缀的导出文件），FIT 只实现到「记录 / 会话消息里的
  距离与开始时间」这一段够用的规范；格式判定先看扩展名、再按内容嗅探，改名的文件也能导入。
  去重不额外建索引文件：文件内容指纹直接写进 `RideEntry.source`，导入备份时自然一起带走。
- **组件刷新不靠广播**：`home_widget.updateWidget` 在原生侧只是给接收器
  `sendBroadcast`，接收器是 `exported="false"`，在 MagicOS / EMUI 上这种自我广播会被吞
  （症状：首次添加组件正常，之后主动刷新全无反应且无报错）。现在 Dart 写完数据后走
  `com.feige.bikegarage/widget` 通道，MainActivity 直接
  `AppWidgetManager.updateAppWidget` 推送；渲染逻辑抽成 `buildWidgetViews`，
  系统 `onUpdate` 与直刷共用同一份。插件广播仅在通道不可用时兜底。
  同步结果（刷新实例数 / 错误）回传给界面，不再一律「已更新」。
- **详情页用 SingleChildScrollView 而不是 ListView**：组件「保养」圆钮与首页「保养」
  圆钮都是 `/detail/:id?action=service`，要滚到部件保养卡。惰性列表里视口外的卡片
  根本不会 build，`Scrollable.ensureVisible` 拿不到 context。详情内容固定且不长，
  eager build 的代价可以接受，换来一个可靠的锚点。
- **公式单点化**：里程碑目标只在 `odo_goal.dart` 定义，避免 Dart 与 Kotlin 各写一份后行为漂移。
  进度**百分比**同样单点：`odoProgress()` 的 `fraction` 给 App hero，`percent` 推给原生 ProgressBar。
  语义定为「本周期完成度」（上一个整千 → 下一个整千，跨整千重置）——早期 Kotlin 用
  `odometerKm / goal`，比例永远在 83%~100% 之间，「快到整千」和「刚过整千」看起来一样；
  统一后两端同源，`bike_odo_progress` 缺失时按旧口径回退，兼容升级前的数据。
- **整页门禁只看 hasValue**：写操作 bump 版本号会让所有 provider 重算，重算期间
  `isLoading` 变回 true 而旧值仍保留。页面若用 `isLoading` 做整页骨架，每次记骑行 /
  标记保养都会整页闪一下并丢滚动位置，因此统一用 `async_ui.dart` 的
  `isFirstLoad` / `firstLoadPending`；这条前提（重算保留旧值）由
  `test/async_ui_test.dart` 钉住，升级 Riverpod 后若行为变化会立刻报错。
- **绑定版本号独立于车库版本号**：`widgetBindingRevisionProvider` 只服务
  「设为桌面组件」这一个动作。绑定只改原生 SharedPreferences，不属于车库数据，
  混用 `garageRevision` 会让车库 / 骑行 / 保养全部无谓重算。
- **备份分层**：`backup.dart` 纯函数（可单测、无 IO）与 `backup_io.dart`（文件 / 插件）
  分离，不可逆的合并操作先算计划再落盘；密钥防御做在纯函数白名单，调用方误传也不泄漏。
- **编排与 UI 分离**：加入/删除车库、保存后收尾（孤儿图清理、按条件刷组件）等规则收进
  `garage_actions.dart`，不依赖 BuildContext，UI 只管输入、反馈与导航——同一套逻辑不再
  散落在多个 Screen。组件数据组装（`buildWidgetData`）与深链解析（`parseWidgetDeepLinkId`）
  同样提取为纯函数，使跨端链路中可确定的部分无需平台通道即可单测。
- **双备份规则**：Android ≤11 用 `fullBackupContent`，≥12 用 `dataExtractionRules`；
  后者必须显式覆盖 `<device-transfer>`，否则换机直传会绕过旧规则带走密钥。
- **联网只留两个出口，且都要用户点**：不自建后端、不内置任何第三方端点；密钥留在本机，
  AI 结果只做建议且需人工核对。两个出口是「联网查参数」与统计页「让 AI 分析」。
  早期 AI 骑行建议在卡片 `initState` 里自动请求，等于一进统计页就上传里程数据并计费，
  与隐私页「不点就不联网」的说法冲突，因此改成显式按钮触发；本地规则建议始终可用。
  自行车车型没有免费又覆盖国产型号的公开结构化 API，所以选了大模型而非网页抓取（手机端反爬与解析都不可靠）。
- **R8 已开启**：早期因 androidx.work 反射类被裁导致魅族 20 启动闪退而关闭；
  现在 `proguard-rules.pro` 显式保留 WorkManager / Room / home_widget / Flutter 相关类，
  并经模拟器冷启动回归验证后再开启。
- **轻量化的取舍（2026-12-05）**：见文末「轻量化重构决策记录」。原则是只砍**没被真正用到**的能力，
  不换架构、不重写已验证的链路；四个低频依赖（dio / flutter_animate / lucide / fl_chart）
  各只用了 1~2 处，替换为项目自持实现后运行时依赖 20 → 16，功能与视觉不变。
- **启动副作用只在 main 注册**：通知回调必须早于首帧（否则冷启动点通知丢事件），
  但 WorkManager 注册 / 前台保检查 / 组件刷新都与首屏无关，统一挂到 `main()` 的
  postFrame。放在 `main` 而非页面 `initState`，是因为深链会让页面反复挂载，
  一次性初始化不该跟着重复；同时测试直接 pump 页面不走 `main`，天然隔离插件副作用。
- **缓存放在字符串层、按路径隔离**：`JsonFileStore` 缓存原始 JSON 串而非对象，
  各 store 的容错解析逻辑（坏记录跳过、整体损坏隔离）完全不动。缓存写入后同步更新；
  文件不存在 / 读失败不缓存，避免外部随后写入被永久遮蔽。
  路由测试用固定相对沙盒路径，缓存会跨用例共享，因此详情页测试显式 override
  `serviceLogProvider` / `serviceLogForBikeProvider`，与 `bikesProvider` 的既有做法一致。
- **Built-in Kotlin 已启用**：`gradle.properties` 设 `android.builtInKotlin=true`，由 AGP 9+
  内置 Kotlin 编译 Kotlin 源码，插件不再以 legacy 方式 apply KGP。`home_widget` 锁 0.9.2+1
  （AGP 9.x + built-in Kotlin 兼容）。注意 Flutter 3.47.7 的 KGP 检测是文本正则扫描插件
  build.gradle，而插件的 `apply plugin: 'kotlin-android'` 位于 `if (!useBuiltInKotlin)` 内
  （运行时不执行），故构建仍有一条警告，属检测器误报，不影响真实编译；彻底消除需等插件
  或检测器更新。
- **状态层全量迁移、底层 store 不动**：`providers.dart` provider 包装静态 store 的读，
  `appActionsProvider` 收口所有写并统一 bump；页面里不再出现 `BikeStore.load/add`、
  `onBikesChanged` 回调或 `ValueKey(_bikeVersion)`。两条版本号（车库 / 配置）分开，
  改密钥不会让车库页无谓重算。Riverpod 3.x 里 Notifier 内 `invalidate` 依赖它的
  provider 会触发 `CircularDependencyError`，所以只改 state、靠 `ref.watch` 自动重算。
- **导航全量收编到 go_router**：所有页面跳转是具名路径，`StatefulShellRoute` 管双 Tab，
  详情页按 `:id` 自己取数据，不再传 Bike 对象；对话框仍用 `Navigator.pop`，那是局部弹层不是页面导航。
  `createAppRouter()` 作为工厂供测试复用，避免测试另写一份路由造成漂移。
- **跨页一致性靠版本号而非回调**：保存/删除/导入/记账/保养都经 AppActions bump，
  首页、车库、统计、详情、建议卡同时刷新，不再需要父页面转发 `onChanged`。
- **AI 建议双轨且安全不倒退**：两个出口（车型查询、骑行建议）统一用 dart:io HttpClient，
  同一套已验证的 HTTPS + 拒重定向防御；都不写死不可改的端点、都不存密钥、都禁跟随重定向。
  车型查询有 4 个可编辑的服务预设（DeepSeek / 腾讯混元 / 通义千问 / OpenAI）+ Tavily 检索端点，
  用户可在设置里改；`lookup_config.json` 只存用户填的密钥且被备份规则排除。
  AI 不可用时回落到 `localRideAdvice()` 纯规则，入口永远有内容、不弹错。
- **正式包名与签名**：`applicationId = com.feige.bikegarage`，release 用独立 keystore
  （alias `bike-release-2026`，2026-12-06 轮转，证书 SHA-256 `66:0B:21:C3:...:A8:77:CA:21:BC`；
  旧证书 `59:D3:57:DA:...` 作废，旧版用户需卸载重装）。
  改包名会丢失旧包数据，桌面组件也需重新添加。
- **Web 测试模式是降级运行，不是第二套产品**：条件导入的 `web_storage.dart` 只在浏览器
  读写 localStorage，原生端链接空实现；`kIsWeb` 分支跳过通知 / WorkManager / HomeWidget /
  原生图片 IO，UI 与业务规则仍是同一套代码。目的是在浏览器里快速点 UI，不承诺组件、
  系统通知、备份文件与联网查车型在 Web 可用。

## 轻量化重构决策记录（2026-12-05）

| # | 原方案 | 采用方案 | 理由与验证依据 |
|---|--------|----------|----------------|
| L1 | `lucide_icons_flutter` 包提供 6 个图标 | 自持 `lib/app_icons.dart` + 一份 `assets/fonts/lucide.ttf` | APK 实测：包声明的 6 个可变权重字体共 3.15 MB 全部被打进包，但代码里所有 `IconData` 都指向无权重的 `Lucide` 家族，权重字体一个都没用。删包后码点与字形完全一致，Flutter tree-shake-icons 只保留实际用的 6 个码点（原 APK 里 `lucide.ttf` 实测仅 2.8 KB） |
| L2 | `dio` 发一次 AI 建议请求 | 复用 `bike_lookup.dart` 同款 `dart:io HttpClient` | dio 的拦截器 / FormData / 进度能力这里全用不上，却带来 dio_web_adapter 等传递依赖；两条联网出口统一后安全审计只需看一处。非 https、3xx 重定向、401/403/429/5xx 的错误文案保持原有语义，`ai_advice_test.dart` 全绿 |
| L3 | `flutter_animate` 做首页 2 处入场动画 | `lib/entrance.dart` 自持 `FadeTransition + SlideTransition` | 原 `.animate().fadeIn().slideY()` 每帧重建被包装 widget；自持版只操作渲染层 opacity / transform，运行时开销更低，视觉与时长（token 不动）一致 |
| L4 | `fl_chart` 画统计页柱状图 | `lib/widgets/simple_bar_chart.dart`（约 150 行） | 只有一个固定柱状图：等距柱、末月高亮、点击 tooltip、月份标签。fl_chart 的通用坐标轴 / 触摸引擎 / 传递依赖是纯开销。重写后行为一一对应（顶部 15% 余量、动画时长取 `AppTheme.motionSlow`） |
| L5 | `main()` 首帧前串行 await 4 次插件初始化 | 只保留通知回调注册；调度/检查/组件刷新挂到首帧后 | 只有通知点击回调必须早于首帧（否则冷启动点通知丢事件）；WorkManager 注册、前台保检查、组件刷新都不参与首屏渲染。放在 `main` 而非页面 `initState`：页面会因深链反复挂载，一次性初始化不该重复 |
| L6 | 冷启动组件刷新固定 `Future.delayed(3s)` | 立即试一次，失败才退避重试 | 内置车用静态透明图，根本不需要等离屏画布就绪；固定等待让所有用户白等 3 秒。改为「先试后等」后快路径零延迟、慢路径仍可成功 |
| L7 | 版本号 bump 后 8 个 provider 各读一遍磁盘 | `JsonFileStore` 会话内 write-through 字符串缓存 | 缓存原始串而非对象，store 的坏记录隔离 / 损坏备份语义完全不动。写入成功即同步缓存；路径作为 key，测试换临时目录自然隔离；文件不存在或读失败不缓存，避免遮蔽外部写入。测试补 `store_cache_test.dart` 5 条 |

**边界**：不换技术栈（Flutter 引擎每 ABI 约 11 MB 是框架税，换原生等于重写全项目）、不动 Riverpod / go_router / JSON store 分层。ABI 体积通过构建参数（`--split-per-abi` / `--target-platform`）解决，不属于代码重构范围。
