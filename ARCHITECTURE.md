# 架构说明

当前是**本地优先架构**：车库、图片、骑行、保养、组件数据全部在手机本地；
只有「联网查车型参数」会在用户主动点击时，向用户自己配置的大模型服务发一次 HTTPS 请求。
没有自建后端、没有服务器、没有账号体系。`architecture.svg` 已按本文重画，两者一致。

```mermaid
flowchart TB
    subgraph App["Flutter App（进程内）"]
        UI["双 Tab UI\n首页 / 我的 / 详情 / 编辑 / 统计 / 设置"]
        Catalog["local_data.dart\n内置 9 款车型 + 模糊搜索"]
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
| UI | Flutter / Material 3 | `lib/main.dart`、`lib/screens/` | 双 Tab 导航、搜索、车库管理、编辑、统计、设置、深链路由 |
| 车型目录 | 纯 Dart 常量 | `lib/local_data.dart` | 内置车型 + 本地模糊匹配（品牌 / 型号 / 类别打分排序） |
| 联网查询 | `dart:io` HttpClient | `lib/bike_lookup.dart` | 调 OpenAI 兼容 `/chat/completions`；超时/HTTP/JSON 错误中文化；结果收敛到类别白名单 |
| 查询配置 | 本地 JSON 文件 | `lib/lookup_config.dart` | 服务地址、模型名、密钥只存手机私有目录，不进代码与 APK |
| 持久化 | JSON + 文件 | `lib/bike_store.dart` | 原子写、单条坏记录跳过、损坏备份、图片导入与孤儿清理 |
| 备份导出 / 导入 | zip + 系统分享 | `lib/backup.dart`、`lib/backup_io.dart` | 纯逻辑（打包/解包/合并计划）与 IO（读写/分享/选择器）分层；密钥白名单不进包；合并不覆盖；体积上限；真文件往返测试 |
| 骑行 / 保养 | 纯 Dart + JSON | `lib/ride_store.dart`、`lib/maintenance.dart`、`lib/ride_actions.dart` | 骑行日志、按里程保养规则、里程累加与组件刷新 |
| 组件桥 | `home_widget` 0.7.0+1 | `lib/widget_helper.dart` | 按真实宽高比离屏渲染车图、写 SharedPreferences、刷新两个 Provider |
| 进度语义 | 纯 Dart | `lib/odo_goal.dart` | 唯一的进度条目标公式，Dart → 原生单向传递 |
| 桌面组件 | Kotlin AppWidgetProvider + RemoteViews | `BikeWidgetReceiver.kt`、`res/layout/*.xml` | 读数据填控件、设置进度条、绑定点击深链 |
| 历史原型 | Python FastAPI | `archive/backend-fastapi/` | 早期联网搜图 Demo，**当前 App 不引用** |

## 关键数据流

**配置一辆车 → 上组件**

1. 用户编辑车辆 → `BikeStore.add()` 原子写 `my_bikes.json`，上传图片落到 `bike_images/`。
2. 点「设为桌面组件」→ `updateBikeWidget()` 先按图片真实宽高比离屏渲染成 PNG
   （冷启动画布未就绪时延迟重试），再把车型、类别、位置、里程、进度目标和渲染图路径
   写入 HomeWidget 的 SharedPreferences。
3. 对 `BikeWidgetReceiver` 和 `BikeWidgetReceiverSmall` **逐个**调用 `updateWidget`
   ——两个尺寸是独立 Provider，漏一个就会留旧数据。
4. 原生 `onUpdate` 读 SharedPreferences 填 RemoteViews；点击整卡通过
   `HomeWidgetLaunchIntent` 带 `bikeapp://detail/<id>` 拉起 App。
5. `main.dart` 监听冷启动与运行中两种深链事件，优先从车库取最新数据打开详情页。

**联网查车型参数（可选链路）**

1. 「我的 → 联网查询设置」把 base url / 模型名 / API Key 写进 `lookup_config.json`。
2. 添加页填品牌型号 → `BikeLookupService.fetch()` 用 `dart:io` POST 到 `${baseUrl}/chat/completions`，
   system prompt 强约束输出固定 JSON，禁止编造数值。
3. 解析时剥离 markdown 代码块、截取首尾花括号、字段逐个容错；类别必须收敛到表单下拉框白名单，
   否则 `DropdownButtonFormField` 会断言失败。
4. 结果先弹预览让用户确认，再填充表单；**不覆盖**图片、里程、常驻位置、停车位置。
5. 保存时写 `specSource: 'ai'`，详情/编辑页显示核对提示，用户可一键清除标记。

**记一次骑行 → 进度条动起来**

`logRide()` 弹窗收公里数 → `Bike.copyWith(odometerKm: old + n)` 写回车库 →
`RideStore.add()` 追加一条骑行日志 → 若该车正在组件上则 `updateBikeWidget()` 立即刷新。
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
- **公式单点化**：里程碑目标只在 `odo_goal.dart` 定义，避免 Dart 与 Kotlin 各写一份后行为漂移。
- **备份分层**：`backup.dart` 纯函数（可单测、无 IO）与 `backup_io.dart`（文件 / 插件）
  分离，不可逆的合并操作先算计划再落盘；密钥防御做在纯函数白名单，调用方误传也不泄漏。
- **双备份规则**：Android ≤11 用 `fullBackupContent`，≥12 用 `dataExtractionRules`；
  后者必须显式覆盖 `<device-transfer>`，否则换机直传会绕过旧规则带走密钥。
- **联网只留一个出口**：不自建后端、不内置任何第三方端点；密钥留在本机，AI 结果只做建议且需人工核对。
  自行车车型没有免费又覆盖国产型号的公开结构化 API，所以选了大模型而非网页抓取（手机端反爬与解析都不可靠）。
- **R8 已开启**：早期因 androidx.work 反射类被裁导致魅族 20 启动闪退而关闭；
  现在 `proguard-rules.pro` 显式保留 WorkManager / Room / home_widget / Flutter 相关类，
  并经模拟器冷启动回归验证后再开启。
- **正式包名与签名**：`applicationId = com.feige.bikegarage`，release 用独立 keystore；
  改包名会丢失旧包数据，桌面组件也需重新添加。
