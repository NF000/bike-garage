# 更新日志

本项目版本语义：`主版本.次版本.修订+构建号`。
次版本 = 功能性更新；修订 = 修复；构建号单调递增，每次出包 +1。

## 未发布维护（2026-12-06）

不改变功能与界面，处理开源审计与发布态遗留：

- **签名轮转**：release keystore 换成新证书（alias `bike-release-2026`，RSA 2048 / 10950 天，
  SHA-256 `66:0B:21:C3:...:A8:77:CA:21:BC`）；旧证书 `59:D3:57:DA:...` 作废。
  新旧签名材料分别备份在项目外 `D:\backup\bike-garage-signing\v0.9.0\` 与 `new-2026-12-06\`。
  旧版（v0.9.0 及更早）升级链中断，已安装用户需卸载重装。
- **依赖升级**：`archive` 3.6.1→4.7.1、`go_router` 18.1.4→18.1.5。
  archive 4.x 收紧了 `ArchiveFile` 的 size 校验，修正了 manifest 声明 size=0 的旧写法（`lib/backup.dart`、`test/backup_test.dart`），
  220 项备份与全量测试回归通过。
  `home_widget` 试升 0.10.0 失败（该版 Kotlin 源码引用不存在的类，`:home_widget:compileReleaseKotlin` 编译报错，属上游缺陷），已回滚到 0.9.2+1。
  `xml` 保持 7.1.0（7.2.0 要求 Dart ^3.14，本项目为 3.13.5，需连带升 Flutter，暂不动）。
- **文档对齐**：README 目录结构补全实际源码 / 测试 / 工具清单；修正 README、
  ARCHITECTURE、ENVIRONMENT、AndroidManifest 中「仅一处 HTTPS」的过时描述为两处；
  ENVIRONMENT 更新当前 home_widget 版本与 xml 版本红线；补充签名轮转说明。

## 0.9.0（2026-11-28）

一次纯内部的性能与结构整理，**功能与界面行为不变**，目的是把前几轮快速迭代攒下的
重复与写放大收干净。

### 性能
- **批量导入合并落盘**：原来对每个文件调一次 `recordRide`，N 个文件就是 N 次
  「整份骑行日志读 + 整份重写」+ N 次「整份保养项重写」。现在先在内存里筛去重 / 无效项，
  再一次写入。`RideStore` / `MaintenanceItemStore` 加了 `debugWriteCount`（`@visibleForTesting`），
  测试断言 50 个文件只落盘 1 次。
- **到期预测不再逐项重算月均里程**：新增 `predictDueDateWithRate(item, now, monthlyKm)`，
  详情页每次 build 只算一次月度里程再传给每个部件（原来每项都 O(月数 × 骑行数)）。
- **通知聚合只算一次状态**：`buildMaintenanceNotices` 原来对一个 item 调 4~6 次
  `maintenanceStatus`，改为先建 id→状态表再复用。

### 结构
- 新增 `lib/json_file_store.dart`（`JsonFileStore`）：车库外的五个 store
  （骑行 / 保养项 / 旧保养 / 保养历史 / 联网配置）统一「读原始串 / tmp+rename /
  Web 分支」，删掉各自重复的 `_file` / `_readRaw` / `_save`。
- 新增 `lib/json_value.dart`（`asInt` / `asDouble`）：替掉三份 `_asInt` 拷贝。
- `fmt.dart` 增 `parseDay()`：替掉两处各自的 `YYYY-MM-DD` 解析。
- 新增 `lib/widgets/confirm_dialog.dart`：5 处「取消 / 危险色确认」弹窗收口。
- `detail_screen.dart` 从 **1168 行降到 881 行**：部件表单与停车位置弹窗移到
  `lib/widgets/component_dialogs.dart`（270 行）。

### 清理
- 删 `RideStore.hasImportedSource`（批量导入重写后已无调用）。
- 删 `timezone` 直接依赖（代码零引用，`flutter_local_notifications` 自带传递依赖）。
- 删 `lib/showcase.dart`（648 行视觉样板，从不进 App 包，git 历史可查）。
- 删三个只用一次的 theme token（`primaryOnDark` / `spaceTitleBefore` / `spaceTitleGap`）。
- `recordRide` 去掉批量导入专用的 `at` / `source` / `note` 参数（导入已改走批量路径）。

### 测试
- `flutter test` **215 项全过**，`flutter analyze` 干净；
- 新增：批量导入写盘次数断言、`predictDueDateWithRate` 与内部计算等价。

## 0.8.0（2026-11-28）

把「保养提醒」升级成「部件台账」：每件部件有自己的累计里程、安装日期、购买价与退役状态，
支持换新与跨车复用。这是竞品分析里 ProBikeGarage / WatchMy.bike 收费的核心能力。

### 部件档案（换新 / 退役 / 跨车复用）
- `MaintenanceItem` 扩展为部件档案：新增 `totalKm`（从安装起累计，不随保养清零）、
  `installedAt`、`price`、`retiredAt`、`note`；JSON 向后兼容，旧数据没有 `totalKm`
  时按 `km` 兜底。
- 两条里程轴分开：`km` 参与双阈值判定与提醒，`totalKm` 回答「这件用了多久」，
  详情页同时显示「自上次 X/Y km」与「累计 Z km」。
- **换新**：`MaintenanceItemStore.replaceWith` 一次落盘里退役旧件 + 写入新件，
  旧件档案（累计里程 / 价格）保留，新件从 0 开始、时间轴从今天重计；
  中途失败不会留下「旧的退了、新的没进来」。
- **跨车复用**：`moveToBike` 只改 `bikeId`，累计里程与自上次保养都不重置
  （轮组、码表这类换车继续用）。
- **退役 / 恢复**：退役后不摊里程、不提醒、不计入待保养数，档案保留；
  产品里默认收起，可展开查看。`addRideKmToItems` / `nextMaintenanceDue` /
  `pendingMaintenanceCount` 都跳过退役件。
- 详情页「部件保养」改为「部件档案」：每件一个菜单（标记已保养 / 换新 / 移到其他车 /
  编辑 / 退役 / 删除），顶部显示「在用 N 件 · 已退役 M 件 · 配件投入 ¥X」。
- 部件表单新增购买价、安装日期、备注；日期用 `YYYY-MM-DD` 并做回环校验。

### 成本
- `costBreakdown` 新增 `partsYuan`：记了价格的部件计入持有成本，每公里成本随之更新；
  详情页与统计页都会显示「配件 ¥X」。

### 测试
- 新增 `test/component_archive_test.dart` 8 条（字段往返、旧数据兜底、退役件不摊里程 /
  不提醒、换新一次落盘、换车不重置、配件计入成本）；
- `flutter test` **211 项全过**，`flutter analyze` 干净。

## 0.7.0（2026-11-28）

补上「骑行记录只能增、不能改也不能删」这个洞：导入功能上线后，导错车 / 导错文件
只能忍着，而且日志改了车辆总里程不跟着变。这一版把它做成可管理、可回退。

### 骑行记录管理（列表 / 筛选 / 修改 / 删除）
- 新增 `lib/screens/rides_screen.dart`（路由 `/rides`，从「我的车库」与统计页
  「最近骑行 → 查看全部」进入）：全部记录按时间倒序，顶部按**车辆**与**来源**
  （手动 / 导入）筛选，显示条数与合计里程。
- 每条可改：车辆、里程、日期、花费、备注；可删除（删除前明确提示会回退多少公里）。
- **数据一致性**：新增 `lib/ride_edit.dart` 的 `applyRideChange` 作为唯一收口——
  删一条就把它对车辆总里程与「该车每个保养项已跑公里」的贡献减回去，改里程补差额，
  换车就原车减 / 新车加，全部下限 0。`RideStore` 补 `update` / `remove`。
- `RideEntry` 新增稳定 `id`（旧记录按 `r-<millis>-<bikeId>` 派生，每次一致）与 `note` 字段，
  JSON 向后兼容；`RideEntry.fromJson` 的数值字段改用容错解析。
- 编辑日期用 `YYYY-MM-DD` 文本框并做日期回环校验（2026-02-31 会被拒绝），
  保留原记录的时分秒；不引入 `flutter_localizations`。

### 批量导入与容量
- 导入支持**一次多选多个文件**：逐个解析，坏文件只跳过自己；弹窗汇总文件数与合计里程，
  一次确认记到同一辆车。
- 批量导入逐条去重、最后只刷一次组件（逐条渲染组件图太慢）。
- 骑行日志上限 500 条 → **5000 条**：一次性导入几年码表记录不会再顶掉旧数据。

### 测试
- 新增 `test/ride_edit_test.dart` 7 条（删除回退、下限 0、改大/改小、换车、
  只改日期、车辆已删）+ `ride_import_flow_test.dart` 增 4 条（删除 / 改里程 / 换车 /
  批量去重）+ `ui_test.dart` 增 2 条（列表与筛选）；
- `flutter test` **203 项全过**，`flutter analyze` 干净。

## 0.6.0（2026-11-28）

补上竞品分析里最大的结构性缺口：**里程不再只能手输**。码表 / 骑行 App 导出的
文件可以在本地导入成骑行记录，保养里程因此能跟上真实骑行量。

### 导入骑行记录（GPX / TCX / FIT）
- 新增 `lib/ride_import.dart`（纯解析）+ `lib/ride_import_io.dart`（选文件、读字节），
  与 `backup.dart` / `backup_io.dart` 同一套「纯逻辑 / IO」分层。
- 三种格式：
  - **GPX** 按 `trkpt` 逐点累加球面距离（同一 `trkseg` 内才连线，跨段不连，
    否则两段相隔很远会凭空多出几千公里）；
  - **TCX** 读 `Lap/DistanceMeters` 求和，`Activity/Id` 作为开始时间；
  - **FIT** 自写二进制解析：文件头校验 `.FIT` 标记、定义消息 / 数据消息、
    记录消息的距离字段与会话消息的累计距离，按 FIT 纪元换算时间。
- 格式判定先看扩展名、再按内容嗅探，改名的 TCX 也能导入；坏文件、空文件、
  算不出距离、单次 > 1000 km 都给出明确中文提示。
- 里程按 App 的整数公里口径取整；**日期用文件里的开始时间**（不是「现在」）；
  里程同时摊到该车全部保养项，绑定组件时自动刷新。
- **同一文件只导一次**：文件内容指纹（FNV-1a 双 32 位）写进新增的
  `RideEntry.source`，重复导入直接跳过并提示，不会把里程翻倍。
- 导入入口在「我的车库」头部列表；确认弹窗显示解析结果（文件 / 格式 / 日期 /
  距离 / 类型）并可选归属车辆（默认桌面组件那辆车）；统计页「最近骑行」
  会标出来源（如「GPX 导入」）。
- 隐私：全本地解析，只读用户选中的文件字节，不申请定位权限、不上传、不留副本；
  隐私页与 README 同步说明。

### 其它
- 依赖新增 `xml`（GPX / TCX 解析；此前只是传递依赖）。
- `RideEntry` 新增 `source` 字段（旧记录缺省为空 = 手动录入），备份 JSON 自动带上。
- 测试：新增 `ride_import_test.dart` 12 条（三格式正例 / 反例、跨段不连线、
  改名嗅探、指纹稳定）、`ride_import_flow_test.dart` 4 条（加里程 / 摊保养 /
  去重 / 来源往返）；`flutter test` 190 项全过，`flutter analyze` 干净。

## 0.5.2（2026-11-28）

真机反馈的关键修复：**填了位置、桌面组件却再也不更新**，点「更新桌面组件」
「设为桌面组件」也没反应，且没有任何报错。

### 组件刷新改成直刷，不再依赖广播
- 根因：`home_widget.updateWidget()` 在原生侧只是给组件接收器 `sendBroadcast`，
  而两个接收器是 `android:exported="false"`。首次添加组件时画面正常，是因为
  **系统自己**调了 `onUpdate`；之后 App 主动刷新的广播在 MagicOS / EMUI 这类
  ROM 上被吞掉，于是「第一次能用、之后永远不动」。
- 修复：新增通道 `com.feige.bikegarage/widget`，MainActivity 收到 `refresh` 后
  直接调 `AppWidgetManager.updateAppWidget()` 把 RemoteViews 推给桌面上所有组件
  实例，完全不经过广播；插件广播只在通道不可用（测试 / 未来 iOS）时兜底。
- 组件渲染逻辑抽成 `buildWidgetViews(context, data, layoutRes)`，系统 `onUpdate`
  与直刷共用同一份，两条路径画面一致。
- `updateBikeWidget` 现在返回 `WidgetUpdateResult`（刷了几个实例 / 错误原因），
  「设为桌面组件」的提示不再是写死的「已更新」：桌面没组件时明确提示去添加，
  失败时把原因显示出来，不再静默成功。

### 组件状态行显示「车在哪」
- 之前组件只显示**常驻位置**；用户记完「停车位置」发现组件没变化，会以为刷新坏了。
  现在状态行优先级：**停车位置（显示为「车在 XX」）→ 常驻位置 → 未设置位置**。
  停车位置也会随 `bike_parked_at` 一起推给组件。
- 记停车位置 / 保存车辆后都会触发一次直刷，组件立刻反映最新位置。

## 0.5.1（2026-11-28）

0.5.0 出包后按代码评审清单收尾的一轮修缮，全部为「用户能感觉到」的小毛病与
两个数据/隐私层面的隐患。

### 数字显示统一
- 同一屏曾同时出现 `¥4999`、`¥1.2 万`、`4,999` 三种写法。现在统一走
  `AppTheme.formatKm` / `formatMoney` / `formatMoneyExact`：千分位整数、
  金额一律 `¥` 前缀、**不再有「万」**，带小数的花费固定两位。
- 覆盖面：首页车卡、详情里程与保养历史、统计页全部数字、我的车库四数概览、
  记骑行/登记保养弹窗的「当前累计」、车型库与联网预览的价格。
- 桌面组件里程同样加千分位（Kotlin `NumberFormat`），与 App 内读数一致。
- 记骑行成功提示抽成 `rideLoggedMessage()`，三个页面共用一份，不再各写一遍。

### 数据与隐私隐患
- **多车用户的保养项串车**：`MaintenanceItemStore.ensureForBike` 在「这辆车已有项目」时
  返回的是**全量列表**，详情页会把别的车的保养项一起渲染出来。改为只返回本车项目；
  同时 `addKmForBike` 补一次全量读取，避免收窄后把别车数据写丢（已加回归测试）。
- **JSON 数值容错**：`price` / `odometerKm` 等字段用 `int.tryParse('${json[...]}')`，
  遇到 `8999.0` 这种 double 会解析失败并静默归 0（里程归零 = 数据看起来消失了）。
  新增 `_asInt()`：int / num / 字符串数字都能取，`1200.6 → 1201`。
- **provider 读时写盘**：`maintenanceItemsProvider` 原来在读取时调用 `ensureForBike`
  落盘（一次渲染触发磁盘写，多页面同时 watch 还会重复写）。改为纯读，
  模板补齐移到写入口：加入车库、保存车辆、推送桌面组件。
- **`checkAndNotify()` 未捕获**：`main()` 里 fire-and-forget 且没有 catch，
  未处理的异步错误会挂到 zone 上。改为 `unawaited + catchError` 并打日志。

### 通知权限改为主动开启
- 原来在冷启动第一帧前就弹 Android 13+ 的通知授权框，没有上下文解释，拒一次之后
  系统基本不再给机会。现在启动不申请；「我的车库」在有车且未授权时显示一条
  「保养到期提醒还没开：点这里开启（每日本地检查，不联网）」，点了才申请，
  授权后状态即时刷新，被拒则提示去系统设置。

### 仓库与文档
- `.gitignore` 里 `*.apk` / `*.aab` 重复出现两次，去掉后一处。
- README 补 `showcase.dart`（视觉样板独立入口，不进 App）与 `spec_row.dart` 的说明。



## 0.5.0（2026-11-28）

对照 ProBikeGarage / WatchMy.bike / BikeCare / ChainLog 等车库类竞品做功能盘点，
补上「记录闭环 + 成本账 + 预测」三块（P0 高价值低成本项）。
本版为 0.3.2 / 0.4.0 / 0.5.0 三轮功能的合并出包（`versionName 0.5.0` / `versionCode 5`）。

### 入口精简与长文本（同版本内，2026-11-28）
- **首页「添加自行车」只留一个入口**：AppBar 的「+」与 FAB 是同一个动作，
  空车库时还会和空态按钮三处并存。现在有车走 FAB、空车库走空态按钮。
- **我的车库页删掉 AppBar 上 4 个无文字图标**：统计 / 设置 / 导出 / 导入在下面的
  头部列表里已有带文案的入口，图标版纯属重复且易误触。
- **空态文案不再指错地方**：原来写「点右上角「+」，录入第一辆车吧」，
  而这页右上角根本没有 + 按钮；改为文案 + 一颗真正的「添加自行车」按钮。
- **配置参数不再溢出**：详情页 / 编辑页原来用 `ListTile.trailing` 放参数值，
  trailing 没有宽度约束，长值（「Shimano 105 R7100 12 速」）会挤压标题甚至触发
  RenderFlex 溢出。统一换成 `lib/widgets/spec_row.dart`：两侧都有约束、最多两行。
- **组件里程大字按位数收字号**：4×2 左栏只有约 3/5 卡宽，5~6 位里程在 40sp 下会顶出去。
  Kotlin 侧按量级给字号（≥1 万 → 75%、≥10 万 → 55%），配合 `maxLines="1"`。
  统计页「骑 X km · 养 ¥Y」也补了收缩与省略。

### 可访问性（同版本内，2026-11-28）
- **组件圆钮触控区 30dp → 48dp**：视觉仍是 30dp 圆，点击容器撑到 Android 最小可点尺寸
  （4×2 三个钮、2×2 记骑行钮都改），并压缩周边间距保持卡片高度基本不变。
- **组件图标补 `contentDescription`**：记骑行 / 查看保养 / 打开车辆详情 / 车辆图片，
  读屏不再念到一串没有语义的图标。
- **对比度**：`AppTheme.textHint` 从 `#6E6E78` 提到 `#8A8A94`（surface 上 3.4:1 → 5.2:1）；
  组件 11sp 灰字 `#8A9198` → `#5F6670`（浅蓝卡上 2.8:1 → 5.0:1）；
  「下次保养」文案蓝 `#2F7FE0` → `#1F66C0`（3.5:1 → 4.9:1）。
  进度条填充色不动——图形元素不适用文字对比度要求。

### 隐私口径与联网入口（同版本内，2026-11-28）
- **统计页不再自动联网**：骑行建议卡原来在 `initState` 里直接请求大模型，
  只要配过 Key，每次进统计页都会把里程摘要发给服务商并计费，与「不点就不联网」冲突。
  现在卡片先给 `localRideAdvice()` 本地规则结果，只有点「让 AI 分析」才发一次请求；
  失败保留本地建议并注明「AI 暂时不可用」；骑行数据变化后 AI 文案会退回本地规则，
  避免「建议说本月 30 km、页面显示 300 km」的自相矛盾。
- 隐私页与 README 同步改为「会联网的两处，都必须你主动点」，
  不再宣称「唯一联网点」。

### 类别下拉框不再显示旧值（同版本内，2026-11-28）
- `DropdownButtonFormField` 只在首帧读 `initialValue`，联网查参数 / 本地车型库
  改了类别之后，字段仍显示旧类别，而保存的是新值。给类别与主色下拉框加
  `key: ValueKey(值)`，值一变就重建字段。
- 类别白名单去重：编辑页原来自己维护一份 `_categories`，与 `bike_lookup.dart` 的
  `kLookupCategories` 重复且无约束保证一致（不一致时下拉框直接断言崩溃），现在共用一份。

### 入口与交互修正（同版本内，2026-11-28）
- **「保养」圆钮不再是「详情」的复制品**：首页四个圆钮里，保养与详情原来都跳
  `/detail/<id>`，只是文案不同。现在保养带 `?action=service`，详情页首帧把
  部件保养卡滚到视口上部；组件上的保养圆钮同一条链路，也真的定位过去。
  旧实现只弹一句「向下滚动可查看部件保养」，等于让用户自己找。
  为此详情页正文由惰性 `ListView` 改为 `SingleChildScrollView` —— 视口外的卡片
  不会被 build，`Scrollable.ensureVisible` 拿不到 context 就滚不过去。
- **记骑行的「静默丢弃」修掉**：输入 12.5 km 时 `int.tryParse` 返回 null，
  旧逻辑直接关窗，用户以为什么都没发生。现在校验在弹窗内部：错误挂在对应
  输入框上、弹窗不关、已填内容不丢；花费填了非数字同样有明确提示。
- **保养项表单不再丢输入**：以前「先关窗再校验」，阈值填错只弹一个 SnackBar，
  名称/里程/天数三项全部清空。现在同样改成弹窗内校验 + 错误挂在字段上。
- **顺带修掉一个真崩溃**：三个弹窗（记骑行 / 登记保养 / 保养项）都在
  `await showDialog(...)` 之后立刻 dispose `TextEditingController`，而弹窗退场
  动画期间 `TextField` 仍会重建并访问 controller，debug 下抛
  「A TextEditingController was used after being disposed」。控制器改为由弹窗
  自身 `State.dispose` 释放；这条以前没有测试覆盖，`test/ride_dialog_test.dart`
  补了 5 条把它钉住。
- **图片丢失有提示了**：`BikeImageWidget` 原来对缺失/失效的图片返回
  `SizedBox.shrink()`，用户只看到一块空的浅灰底，分不清「没设图」和「图坏了」。
  现在显示「图片已丢失」图标 + 文案；路径校验未返回时仍保持空白，避免闪一下提示。
- **隐私页裸 Markdown**：正文是纯 `Text`，不解析 Markdown，`**不进导出的备份包**`
  会在屏幕上直接显示星号，去掉。
- **无障碍**：首页功能圆钮套 `Semantics(button, label)`，「保养」的角标会说成
  「保养，2 项待保养」，不再是一个纯红点数字。

### 手感修复：写操作不再整页闪骨架（同版本内，2026-11-28）
- 现象：记一次骑行 / 标记已保养 / 保存车辆后，首页、我的车库、统计、详情
  四个页面都会整页变成居中菊花一瞬，回来时列表重建、滚动位置回到顶部。
- 根因：页面用 `FutureProvider.isLoading` 做整页门禁，而任何写操作都会 bump
  版本号让所有 provider 重算；重算期间 `isLoading` 变回 true，但**旧值其实还在**
  （`hasValue` 仍为 true，Riverpod 的 copyWithPrevious 行为，已在
  `test/async_ui_test.dart` 用真实 provider 状态钉住）。
- 修复：新增 `lib/async_ui.dart` 的 `isFirstLoad` / `firstLoadPending`，
  判据改为「有没有值 / 有没有错」，四个页面统一。
  首屏行为不变（等数据齐了再画），重算时继续渲染旧值，新值到了自动替换。
- 首页 hero 与「共 N 辆」原来也用 `isLoading` 判断，重算时 hero 会消失一下，
  一并改成按有没有数据判断。
- 回归测试：`test/ui_test.dart` 新增「版本号 bump 时列表保持可见、不出现整页菊花」，
  已验证把门禁改回 `isLoading` 该用例会失败（找到 1 个 CircularProgressIndicator）。

### 桌面组件与 App 的进度条语义统一（同版本内，2026-11-28）
- 现象：同一辆车 4236 km，首页 hero 进度条 23.6%，桌面组件进度条 84.7%。
- 根因：hero 用 `odometerKm % 1000 / 1000`（本周期进度），Kotlin 用
  `odoKm / goal`（累计里程占下一个整千的比例）。后者只会在 83%~100% 之间来回，
  组件上几乎永远满格，也是「快到 5000」和「刚过 5000」长得一样的来源。
- 取舍：**统一为本周期进度**（上一个整千 → 下一个整千的完成度，跨整千重置）。
  `odo_goal.dart` 新增 `odoProgress()`，一次返回目标、周期起点、比例、剩余；
  `odoProgress().fraction` 给 hero，`odoProgress().percent` 经
  `bike_odo_progress` 推给原生，Kotlin 只画百分比不再算比例。
  旧数据没有 `bike_odo_progress` 时按旧口径回退，升级不会出现空进度条。
- 测试：`core_test` 改写进度断言（含「恰好 4000 时归零而不是 99.9%」，
  以及旧口径下 4236 会算成 0.847 的反证）；`widget_chain_test` 断言组件数据包里的
  百分比与 `odoProgress().percent` 同源。

### 设为桌面组件后 App 内状态不同步（同版本内，2026-11-28）
- 现象：点了「设为桌面组件」，首页 hero 与「桌面组件中」角标仍停在旧车，
  要等下次任意车库写入或重启才追上。
- 根因：详情页与车库页直接调 `updateBikeWidget()`，写进原生的是 `widget_bike_id`，
  但没有任何版本号变化，`widgetBikeIdProvider` 不会重读。
- 修复：新增 `widgetBindingRevisionProvider` + `AppActions.setWidgetBike()`，
  绑定变化单独 bump 一条链路。**不复用 `garageRevision`**——为一个 id 变化
  把车库 / 骑行 / 保养全部重算一遍不划算。

### 保养 / 换件历史（记录闭环）
- 原「已保养」直接把里程清零，历史全丢。现在点「已保养」先弹窗登记花费与备注
  （都选填），**先写一条不可变历史再清零**——中途失败也不会留下「已清零但无历史」。
- 新增 `lib/service_log.dart`（`ServiceRecord` + `ServiceLogStore`）：
  独立 `service_log.json`，原子写 / 坏记录隔离 / Web 兼容 / 上限 500 条，
  记录日期、里程快照、关联项目、项目名快照、花费、备注。
  项目后来改名或删除，历史仍可读。
- 详情页保养卡显示「历史 N」入口，底部弹层按时间倒序展示时间线；
  `service_actions.dart` 收口登记交互与先写后清编排。

### 每公里成本（成本账）
- 新增 `lib/cost.dart`：`(购车价 + 累计骑行花费 + 累计保养花费 − 残值) / 总里程`。
  残值默认 0、不预估二手行情；无里程时返回 null 而不是编造 0 元。
  只统计本车数据，不串账。详情页里程卡与统计页逐车卡片展示。
- 取舍记录：不引入残值估算 API，避免为一个数字引入不可信外部行情；
  公式口径对齐 WatchMy.bike / BikeCare。

### 到期日期预测
- 用**近 3 个月真实月均里程**外推剩余里程的天数，与天数轴取先到者，
  与 `maintenanceStatus` 的双周期判定一致。
- 关键取舍：分母取「最早有骑行记录的那个月到现在」的跨度，而非固定 3 个月。
  新用户才骑 1 个月时若按 3 个月除，月均被压到 1/3，预测严重偏晚。
- 不追第三档「天气 / 路面 / 爬升加权磨损」——那需要 GPS 轨迹数据，
  与本App「不申请定位权限」的隐私承诺冲突。

### 备份与校验
- `service_log.json` 进备份白名单，导入按 id 合并不覆盖；
  `garage_report.csv` 增加「保养历史」行（日期/里程快照/花费/备注）；
  `ImportSummary` 增加 `serviceRecordsAdded`。
- 新增 `test/service_log_test.dart`、`test/cost_test.dart` 共 16 项；
  `flutter test` **144 项全过**，`flutter analyze` 无问题。按约定未本地编译。

### 桌面组件车图修正：组件里必须是 App 里那辆（同版本内，2026-11-28）
- 现象：飞哥实测截图里，App 详情是白车黑轮弯把公路车，组件里却是黑色直把车，
  「不是一辆自行车」。模拟器排查分两层：
  1. 模拟器装的是 00:40 的旧包（`versionName` 未升，肉眼分不出），14:55 新包没装上去；
     重装后组件已是弯把公路车，款式对上了。
  2. 但 `recolor_for_light` 把整车按亮度反相成中性石墨剪影，白车变黑车——
     这是第二层「不是同一辆」的观感来源。
- 取舍：不反相。改为**保留原配色**——亮部（白车架）压到冷银灰 `#D6DBE0`
  与浅蓝卡拉开明度差，黑轮胎保持不动，沿 alpha 外扩 2px 石墨描边保证浅底轮廓。
  `tools/prepare_bike_art.py light` 重新生成车图与两个预览图，README 同步。
- 结论：组件里是同一辆白车黑轮公路车，只是为浅底做了明度适配，不再像另一辆。

### 组件里程数字回归黑色（同版本内，2026-11-28）
- 飞哥指出：九号参考截图里里程数字的绿色，是因为他的电动车在充电中，不是常态配色。
- 4×2 / 2×2 的 `bike_odo` 从 `#2F7FE0` 蓝改回 `#1C2024` 深墨黑；
  `tools/prepare_bike_art.py` 预览图同步。亮蓝仍只在进度条与保养提醒两处，
  充电态状态色不适用于自行车，不引入。

### 桌面图标重进 App 回首页 + 预览图同步（同版本内，2026-11-28）
- 模拟器复验发现：组件深链进详情 → HOME → 再点 App 图标，仍停在详情页，
  退不到首页/我的。根因是 Activity 热恢复走 `onNewIntent`，Flutter 导航栈没重置。
- `MainActivity.onNewIntent` 识别普通图标启动（无深链 data / 非组件 LAUNCH action），
  经 MethodChannel 通知 `_MainShellState` 走 `context.go('/')` 清栈回首页；
  组件深链仍走 push 保留栈，详情页返回照旧能回首页。
- 组件选择器里的静态预览图 `widget_preview*.png` 数字还是蓝色，且
  `gen_widget_preview.py` 读的是旧深色资源。改为统一走 `prepare_bike_art.py`
  的浅色预览逻辑，浅蓝底 + 黑数字与真实组件一致。
  顺带修 `prepare_bike_art.py light` 误调 `make_preview` 与预览脚本 5 色断言过期的 bug。
- 校验：`flutter analyze` 干净、`flutter test` 146 项全过、`pubspec.lock` 未被污染。

### 桌面组件圆角与边距微调（同版本内，2026-11-28）
- 卡片圆角 24dp → 20dp，收敛到九号那种中等圆角，不再偏「胶囊」。
- 4×2 / 2×2 卡片内边距从 `12/10/10/8` 统一为四边 12dp，留白均匀；
  4×2 的 km 文字间距 5dp → 4dp 归到 4 的倍数。控件 id 与深链不变。
- `widget_bg_light.xml`、`bike_widget*.xml`、`prepare_bike_art.py` 预览圆角同步；
  两张选择器预览图重生成。仅资源改动，Dart 逻辑与 144 项测试不受影响。

## 0.4.0（2026-11-26，待出包）

全项目 UI 按九号出行 App 视觉语言重构，功能与数据契约不变。

### 桌面组件改版：方案 C 浅色玻璃（2026-11-28）
- 问题：深色「深空驾驶舱」组件在桌面壁纸上仍显拼贴——白底车图像贴片、
  左右两半割裂、状态小字挤在图下。给出三套方案（A 深色仪表盘 / B 横置英雄图 /
  C 浅色玻璃）并画图后，选定 C：直接复刻九号那种浅色卡观感。
- 布局：4×2 改为「上排左信息右整车 + 下排状态一行 + 三枚圆钮」；
  2×2 改为浅卡 + 深蓝灰车身 + 大里程 + 记骑行圆钮。全部仍在 RemoteViews 白名单内。
- **白底根因处理**：内置车不再走 `renderFlutterWidget` 离屏渲染，改由 Android
  静态透明资源 `drawable-nodpi/widget_bike_light.png` 显示；Dart 推送
  `widget_bike_builtin` 标记并清空旧 `bike_image` 路径，Kotlin 据此选静态图或渲染图。
  用户上传图仍走渲染，白底与浅卡自然融合。
- 车身资源：`tools/prepare_bike_art.py` 新增 `light` 模式（按亮度重映射为深蓝灰，
  不是简单反相——反相会把黑轮胎变浅灰）；同时生成浅色 4×2 / 2×2 选择器预览图。
- 深链与数据契约不变；`flutter test` 130 项全过，`flutter analyze` 无问题。
- unslop 配色复核（同日）：保留浅蓝卡，但收敛蓝色使用——删标题蓝点，
  按钮描边改中性 `#DDE1E4`，文字收敛为 `#1C2024 / #5B6269 / #8A9198` 三档，
  车身改为中性石墨（不再染蓝）。蓝色现在只出现在进度条和保养提醒两处。

### 上传图片去背景 + 自适应提亮（同版本内，2026-11-27）
- 需求：用户上传非透明背景的自行车实拍图，需转成样例那样的透明车图，
  否则近黑桌面组件里会出现刺眼亮块。
- 路线 1 落地：`flutter_app/tools/prepare_bike_art.py`——照片→抠图→自适应提亮→裁切→成品 PNG + 组件预览。
  抠图后端可插拔（WorkBuddy 抠图服务 / 本地 rembg），后处理只用 Pillow+numpy。
  用飞哥给的 4 张 VCG 实拍图实测：全部抠图成功（车占 8.6%-17%，背景全清），
  边缘质量好（辐条分明、无白边），成品在深色组件里清晰可用。
- **关键发现**：抠图质量不是主要矛盾，对比度才是。暗车（红/黑车）抠完直接贴深底会融进去；
  统一提亮 1.75x 会让白车过曝、黑车仍暗；亮蓝轮廓光像霓虹灯（已否决）；衬底多一块矩形（已否决）。
  最终采用**按主体平均亮度的自适应 gamma**：暗车多提（黑车 gamma=1.90）、亮车不动（银车 1.10），
  只提亮不压暗——四张车全部清晰。
- 自适应提亮进 App：`lib/image_lift.dart`（纯函数 computeLiftGamma/averageLumaOfOpaque/applyGammaLut，
  LUT 优化），与 Python 脚本算法一致；`widget_helper.dart` 渲染前先 `loadLiftedImage()`，
  用 `RawImage` 同步绘制（因 `renderFlutterWidget` 一次性 build/paint、不等待 FutureBuilder，
  顺带绕开本地图路径校验 FutureBuilder 在离屏渲染不生效的隐患）。
- 新增 9 项单测（test/image_lift_test.dart）；`flutter analyze` 干净、`flutter test` 129 项全过。
- 路线 2（端侧一键去背）暂不实现，方案见 `BACKGROUND_REMOVAL_PLAN.md`：
  推荐先对 `flutter_bg_remover`（U2Net 端侧包）做 PoC，验证辐条细节/推理耗时后再定。

### 覆盖安装后桌面组件「无法加载小部件」修复（同版本内）
- 现象：0.4.0 包覆盖安装后，桌面上已有的两个组件显示「无法加载小部件」，
  九号出行组件正常（排除 launcher 本身问题）。
- 根因：本次 UI 重构新增 4 个 drawable + 1 个图片资源，资源 id 表重排
  （实测 `id/widget_root` 从 `0x7f0800dd` 变为 `0x7f0800e1`）；launcher 缓存的旧
  RemoteViews 指向失效 id。原启动逻辑只在 `widget_bike_id` 为空时推送组件，
  旧包已写过该值 → 冷启动不会重渲染，故障不自愈。
- 排查佐证：用 aapt2 核对新 APK，两个 receiver 在 Manifest/dex、布局/drawable/id/
  `initialLayout`/字符串齐全，资源混淆后的短文件名属 R8 正常行为，排除打包丢资源。
- 修复：`main.dart` 改为每次冷启动都重推当前绑定的组件车（读不到则回退内置车），
  用新资源 id 重建 RemoteViews；不会覆盖用户在「我的」里选好的车。
- 立即可用 alternatives：删除桌面两个组件重新添加，效果相同。
- 验证：`flutter analyze` 无问题；`flutter test` 120 项全过。

### 二次排查：组件仍加载不了，定位到 vector drawable + setInt 反射（同版本内）
- 飞哥删掉旧组件重新添加、用新包（22:10）冷启动后仍显示「无法加载小部件」，
  推翻「资源 id 漂移」假设——问题在 onUpdate / 布局 inflate 本身。
- 对比 0.3.x（组件正常）与 0.4.0 的差异，锁定两处新引入的东西：
  1. `ImageView android:src` 指向 `<vector>` drawable（`widget_ic_*`）——AppWidget 的
     RemoteViews 由桌面进程 inflate，MagicOS/EMUI 等 ROM 对 vector src 支持有坑，
     会直接抛 InflateException 让整个组件加载失败。
  2. `RemoteViews.setInt(..., "setTextColor"/"setBackgroundColor", ...)` 反射改色——
     同属部分 ROM 上的不稳定调用。
- 修复：新增 `tools/gen_widget_icons.py`（PIL 4 倍超采样）把 3 个图标导出为 PNG
  （`widget_ic_*_png.png`），两布局 `android:src` 改指 PNG；Kotlin 移除两处 setInt，
  保养状态改为只靠 hint 文字（「已到期」/「剩 N 天」/「剩 N km」）表达。
- 视觉：图标形状/颜色（#3B6FA8）不变；状态色这层弱化掉，换取多 ROM 可用性。
- 验证：XML 全解析、13 个 id 两布局齐全且 Kotlin 引用无缺失、analyze 干净、test 120 全过。

### 三次排查（真因）：布局中的裸 `<View>` 不在 RemoteViews 白名单（同版本内）
- 飞哥开启 Android 模拟器，用 adb 现场复现：添加 4x2 组件后显示 "Can't load widget"，
  抓 logcat 得到决定性异常（launcher 进程 inflate）：
  ```
  W AppWidgetHostView: Error inflating RemoteViews
  android.view.InflateException: Binary XML file line #26 in com.feige.bikegarage:layout/bike_widget
  Caused by: java.lang.InflateException: Class not allowed to be inflated android.view.View
  ```
- **真因**：`bike_widget.xml` / `bike_widget_small.xml` 里有一个隐藏占位
  `<View android:id="@+id/bike_service_dot" ... android:visibility="gone">`。
  RemoteViews 由桌面进程 inflate，只放行白名单控件；裸 `android.view.View` 不在其中，
  即便 gone 也会在 inflate 阶段抛异常，导致整个组件加载失败。这与 vector 图标、setInt
  反射无关——前两轮判断均错，本次以 logcat 铁证推翻。
- 修复：两处裸 `<View>` 改为 `TextView`（在 RemoteViews 白名单内），0dp + gone、id 不变，
  视觉与 Kotlin 引用契约零变化。
- 验证：`aapt2 compile --dir res` 全资源编译通过；模拟器现场复现 → 定位 → 修复闭环。
  修复后 APK 因会话内 Gradle 卡 I/O 未能打出，待飞哥本地出包后装机确认。

### 组件换肤：方案 A「深空驾驶舱」（同版本内）
- 飞哥要在几款组件方案里选一款与 App 风格一致，给了 4 款对比稿
  （A 深空驾驶舱 / B 极简里程表 / C 冰川白玻璃 / D 奶油极简），选定 A。
- 视觉：近纯黑底 `#0B0B0D`（App bg token）+ 亮蓝 `#4DA3FF`（App primary）+ 白车身透明抠图，
  与 App 深色车控页同一套 token。状态色不靠反射，全部落在 drawable 与文字色上。
- 改动：
  - `drawable/widget_bg.xml` → 近黑纯色；`widget_progress.xml` → 轨道 `#34343D` / 填充 `#4DA3FF`；
    `widget_circle_button.xml` → 深灰 `#1A1A1F` + 细描边。
  - `tools/gen_widget_icons.py` 图标色 → `#4DA3FF`，三个 PNG 重生成。
  - 两布局 textColor 换深色 ramp；2x2 数字 34sp→26sp 防 `km` 溢出；里程数字去千分位逗号与 Kotlin 对齐。
  - 内置车组件图 `vook_one_widget_light.png` → `vook_one_cutout.png`（白车身深底高对比），pubspec 同步。
  - `tools/gen_widget_preview.py` 重写为从纯色资源派生配色，两张预览图重生成。
- 验证：XML 11 个合法、无裸 `<View>`、两布局 13 id 与 Kotlin 对齐无重复、车图已声明、预览图无跑版；
  `flutter analyze` 干净、`flutter test` 120 项全过。pubspec.lock 被镜像源污染已 git 恢复为官方源。

### 依据
飞哥发 4 张九号出行截图（深色车控页 / 功能列表 / 我的页 / 浅蓝白桌面组件），
要求「以图为准、UI 不满足就全部重构」。只搬视觉语言，不搬电动车专属功能
（电量 / 蓝牙解锁 / 座桶 / 开机）——本 App 是自行车车库。

### App 侧（深色化）
- `theme.dart` 全面翻深：底 `#0B0B0D`、卡片 `#1A1A1F`、白字、亮蓝强调 `#4DA3FF`；
  所有页面共用 token，零逐页硬编码。`main.dart` ThemeData 切 `ColorScheme.dark`，
  底部导航改九号式扁平图标 + 标签（无药丸指示器）。
- `home_screen.dart` 重构为车控面板：顶部 hero = 车名 + 56sp 大里程 + 亮蓝进度 +
  车图 + 4 个圆形功能钮（记骑行 / 保养 / 统计 / 详情）；
  下方保留「我的自行车」列表与空态。
- `profile_screen.dart` 加图3式头部：头像 + 四数概览 + 功能入口列表（统计 / 查询 /
  导出 / 导入 / 隐私），车辆列表移到下方。
- `detail_screen.dart` 加 `action` 参数承接组件圆钮深链。

### 组件侧（推翻 0.3.2 的曜石黑）
- 按图4 改浅蓝白渐变玻璃卡：`widget_bg.xml` 用 gradient drawable，
  `widget_progress.xml` 亮蓝 `#3B8EF0`，新增圆钮背景与 3 个矢量图标 drawable。
- 白车身在浅底会糊 → 新增 `vook_one_widget_light.png`（带深色柔光轮廓），
  `widget_helper.dart` 离屏渲染时对内置车替换路径。
- 3 个圆钮深链 `bikeapp://detail/<id>?action=ride|service`，路由 redirect 白名单校验，
  详情页首帧触发记账弹窗 / 保养定位。

### 验证
- `flutter analyze` 无问题；XML 解析、两布局 13 个 id 与 Kotlin 引用对齐、无重复 id。
- 预览图由 `gen_widget_preview.py` 重画（渐变取色 + 5 处 textColor 断言），两尺寸无跑版。
- APK 待飞哥本地终端出包（会话内 Gradle 卡 I/O 老问题）。

### 联网查参数：检索增强（同版本内新增）
- **根因**：此前所谓「联网查询」只是把品牌型号丢给大模型凭记忆吐 JSON，没有任何检索；
  模型不认识就编，准确率差是必然。
- 改为**先检索再抽取**：`web_search.dart` 调 Tavily `/search`（免费 1000 次/月，basic 1 credit/次），
  取 5 条网页正文片段（每条截断 1800 字符）拼进提示词；大模型只依据资料提取，
  每条参数返回 `{value, source, confidence}`，预览页可看来源链接与可信度。
- 检索失败**降级**为旧行为并明确标注「未联网检索 + 原因」，不静默伪装准确。
- 低可信参数（无来源或模型自评 low）预览页标黄、**不自动填入**，避免误采纳。
- **实测**：用真 key 查 VOOK ONE，Tavily 返回 5 条资料（野途/骑行家/什么值得买/知乎），
  8.3kg / 6069 / 13速 / 3998 / T700 / 160mm / 1630g 全部命中。
  发现资料混入 VOOK ONE 2.0（7.8kg/2999元）和竞品，故在提示词层强化
  「只提取与目标型号完全一致的车型，忽略其它代与竞品」。
- 曾尝试用正则硬过滤其它型号，因短型号（ONE）在英文里误判率高而撤回，改用提示词约束。
- 密钥沿用 `lookup_config.json` 应用私有目录，与大模型 key 同级，不进版本库/APK/备份包。

## 0.3.2（2026-11-24，待出包）

桌面组件视觉第三次迭代：收敛为「九号式极简 + 曜石黑/荧光绿」。功能与数据结构不变。

### 决策记录
- 飞哥连续反馈暖白/深墨绿两版都「不如九号好看」。对比四套配色后选定**曜石黑底 + 荧光绿**，
  并同步把布局改成极简（此前两版只换颜色、没减信息，这是根本问题）。
- 根因：车图是白车身 + 透明底，浅底下白车与背景糊在一起；九号好看的实质是**深底高对比 +
  大数字锚点 + 信息少**，不是某个具体色相。
- 方向：车名降为顶部小标签、里程做唯一视觉重心、底部只留保养状态；去掉位置、类别芯片、
  里程进度条、累计里程文案。强调色荧光绿全组件只出现两次（状态圆点 + 保养刻度）。

### 改动
- `drawable/widget_bg.xml` → `#151816` 曜石黑 + `#2A2F2B` 描边；`widget_progress.xml` →
  轨道 `#333A34` / 填充 `#C3F53C`；`widget_chip.xml` → 深底兼容色（极简布局已 gone）。
- `layout/bike_widget*.xml` → 极简布局，里程 46sp / 38sp；隐藏占位保留全部 10 个 id，
  Kotlin 渲染逻辑零改动即可兼容。
- `BikeWidgetReceiver.kt` → 语义色翻转为深底高亮：正常 `#C3F53C` / 临近 `#F5B942` /
  到期 `#FF6B5A`。
- `tools/gen_widget_preview.py` → 按新布局重写取色顺序，加 4 处 textColor 断言防漂移；
  重生成两张 `widget_preview*.png`，与实机一致。

### 验证
- 5 个 XML 全部 ET 解析通过；两布局 10 个 id 与 Kotlin 引用完全对齐；
  `flutter analyze` 无问题；`flutter test` 112 项全过。
- APK 待飞哥本地终端 `flutter build apk --release` 出包（会话内 Gradle 卡 I/O 老问题）。

## 0.3.1+4（2026-11-17）

视觉重塑：从「干净的 Material 模板」收敛为有产品身份的界面，不动功能、数据结构与页面顺序。

### 设计方向

- Product：给骑行者管自己的车、里程，和桌面上那一眼。
- Character：冷静、精确、带点车库油渍感。
- World：工作台与公路车——水泥灰中性底、金属与车架漆色、胎纹和刻度。
- Moments：车库卡里那辆车的大图；桌面组件里的大里程数字与进度条。
- Signature：里程表式等宽数字 + 一道胎纹刻度线。

### 修复

- **产品身份**：车库空态、底部 Tab、无图占位此前都画着汽车，全部换成自行车。
- **组件配色**：0.2.0 文档称「组件已去渐变」，实际只有 App 内做到，组件仍是蓝色渐变 +
  蓝色进度条。本版改为水泥灰纯底 + 单一青绿进度条，与 App 共用一套中性 ramp 和文字色；
  两张 `previewImage` 用 `tools/gen_widget_preview.py` 重画，不再与实机脱节。
- **重复入口与对齐轴**：去掉首页右上重复的「添加」入口，只留一个主按钮；
  车库卡的编辑/删除/动作按钮统一到同一条左对齐轴上，不再三套对齐。
- **强调色收敛**：`ColorScheme.fromSeed` 派生的一整套跳色改为明确指定的单强调色方案；
  统计卡去掉填充图标，价格不再抢成第二个强调色；AI 提示去掉 sparkle 图标和琥珀色块。
- **字号/字重**：全 App 收敛到五档字号、400/500/600 三档字重，去掉 w700 与 11/12/15/17/18 混用。

### 新增

- `AppTheme.figure()`：里程表式等宽数字，全 App 数字统一走这里。
- `TreadScale`：里程数字下方的胎纹刻度，是本产品的 signature 细节，只出现在里程上。

### 评审收尾（双轴评审后补齐上述承诺）

- **配色漂移**：`AppTheme.bg` 为 `#F2F1ED`，组件底衬 `widget_bg.xml` 却是 `#F4F3EF`，
  与「共用一套中性 ramp」不符。统一到 `#F2F1ED`；`gen_widget_preview.py` 改为直接从
  res 的 drawable / layout 读取颜色，不再自存一份，杜绝预览与组件再次漂移。
- **字号/数字未全量收敛**：补齐 5 处残留 `fontSize: 12` 与散落的 13/14 字面量，全 App 字号
  统一走 `AppTheme.fs*` 常量；车库卡里程、卡片价格、骑行弹窗累计里程三处数字改走
  `AppTheme.figure()`（参数化保留原字号/字重/颜色，仅加等宽数字特性）。
- **对齐轴**：车库卡此前编辑/删除在首行右端、另两个动作在次行左端。四个操作统一进一条
  左对齐的 `Wrap`，窄屏自动换行，抽出 `_cardAction()` 消除四份重复样式。
- **死代码**：删除零引用的 `primarySoft`、`accent/accentSoft/accentDark` 兼容别名与
  `NoticeBar.bgColor`；`TreadScale` 的两个从未传入的构造参数内联为常量。
- 验证：`flutter analyze` 无问题；`flutter test` 57 项全通过。

### 架构收敛（胖 Screen 拆编排 + 组件链路补测）

- **抽出编排层** `lib/garage_actions.dart`：把原先散落在四个 Screen 的规则收拢成不依赖
  BuildContext 的纯 Dart 函数——`addBikeToGarage`（home/detail 的加入去重）、
  `removeBikeFromGarage`（profile/detail 的删车 + 组件回退）、`afterBikeSaved`（add_bike 的
  孤儿图清理 + 按条件刷组件）、`buildBikeForSave`（以原记录为底构车，不丢新增字段）。
  UI 只保留收集输入、反馈、导航。
- **组件链路可测化**：`widget_helper.dart` 抽出纯函数 `buildWidgetData`（车型/类别/位置/
  里程/进度目标/id 的组装）；`main.dart` 抽出 `parseWidgetDeepLinkId`（深链 id 白名单校验）。
  顺带修正边界 bug：`bikeapp://detail/` 缺 id 时原会把路径前缀 `detail` 误当车 id。
- **新增测试 18 条**：`widget_chain_test.dart`（组件数据组装、双 Provider 契约、深链白名单
  12 条）+ `garage_actions_test.dart`（构车字段保全、id 生成、specs 独立副本 6 条）。
  全量测试 57 → 75 条，`flutter analyze` 无问题。

### 四阶段技术演进（不推倒重来）

在既有架构上分四阶段加能力，功能 / 数据结构 / 页面顺序均不变。验证：
`flutter analyze` 无问题；`flutter test` 86 项全过；`flutter build apk --debug` 成功。

- **阶段一 · 颜值**：新增 `flutter_animate`、`lucide_icons_flutter`。
  首页车型卡 stagger 入场（淡入 + 上移）、FAB 延迟入场，图标统一换细线 lucide。
  `theme.dart` 增量补深色 hero token（`ink` / `primaryOnDark`）、动效 token
  （`motionFast/Base/Slow/StaggerStep`、`motionCurve`）与 `AppTheme.formatKm()`，
  既有 token 一个未删。
  - 依赖坑：`lucide_icons` 已过时（SDK 上限 `<3.0.0`、`extends IconData`），
    analyzer 放行但 VM 编译失败；换维护中的 `lucide_icons_flutter` 解决。
- **阶段二 · 数据可视化**：新增 `fl_chart`。统计页加「里程趋势」近 6 个月柱状图，
  当月高亮。数据由 `RideStore.monthlyKm()` 纯函数算（跨年 / 按车过滤，有 3 条测试），
  图表组件只负责画，延续纯逻辑与 UI 分离。
- **阶段三 · 架构演进**：新增 `flutter_riverpod`、`go_router`。
  - Riverpod 兼容层 `lib/providers.dart`：`bikesProvider` / `ridesProvider` 包装静态 store，
    `garageRevisionProvider` 版本号驱动自动刷新。静态 API 全部保留，75 条旧测试零改动。
    `_MainShell` 的车库变更同时 bump 版本号与原 `ValueKey` 机制，渐进迁移。
    - 坑：Notifier 内 `invalidate` 依赖它的 provider 会触发 `CircularDependencyError`；
      改为只改 state、靠 `ref.watch` 自动重算。
  - go_router 顶层先收编深链：`/` 主框架 + `/detail` 详情（Bike 走 extra），
    `bikeapp://detail/<id>` 经 `parseWidgetDeepLinkId` 校验后走 `context.go('/detail')`。
    这一步是兼容层；全量迁移见下方「阶段三全量迁移」。
- **阶段四 · AI 能力**：新增 `dio`。新建 `lib/ai_advice.dart` 用 dio 做骑行建议：
  复用现有 `LookupConfig`（不内置端点 / 密钥）、仅 HTTPS、禁跟随重定向防密钥外泄、
  输入只传聚合数字。无配置走 `localRideAdvice()` 本地规则兜底，UI 永远有内容。
  统计页新增「骑行建议」卡片，AI 失败静默降级。既有 `bike_lookup.dart` 的
  HttpClient 安全链路未动（已验证，避免安全倒退）。

### 阶段三全量迁移（2026-11-22）

- **路由**：`createAppRouter()` 成为唯一路由表工厂，双 Tab 改 `StatefulShellRoute.indexedStack`；
  新增 `/garage`、`/add-bike`、`/bike/:id/edit`、`/stats`、`/settings`、`/settings/privacy`。
  详情页改为 `/detail/:id`，不再传 Bike 对象；桌面深链只传 id，与列表点击走同一条路径。
  所有 `Navigator.push` / `MaterialPageRoute` 从 Screen 中移除（对话框的 `Navigator.pop` 保留）。
- **状态**：`providers.dart` 扩为完整读写入口。新增 `maintenanceProvider`、`widgetBikeIdProvider`、
  `lookupConfigProvider`、`bikeByIdProvider`、`configRevisionProvider`，以及 `appActionsProvider`
  （统一写操作 + bump）。页面只 `ref.watch` / `ref.read`，删除 `onBikesChanged`、`onSaved`、
  `onChanged` 转发与 `ValueKey(_bikeVersion)` 强制重建；建议卡也改从 provider 读配置。
- **副作用收口**：`ride_actions.dart` 拆成 `askRideKm()`（弹窗 UI）与 `recordRide()`（纯编排），
  写盘由 AppActions 统一驱动；停车、保养、备份导入同理。
- **验证**：新增 `test/routing_test.dart`（全路由直达、列表点击、深链同构、旧入口静态守卫）与
  AppActions 写后 bump 闭环测试；`flutter analyze` 无问题，全量测试 86 → **90 条通过**。

### 双周期保养 + 主动通知（2026-11-22）

参考 Biky / Bikebook / VeloStatus / ServiceMyRide 等同类 App 后落地：

- **双周期**：`MaintenanceItem` 新增 `intervalDays` / `lastDoneAt`，`maintenanceStatus(it, now)`
  纯函数算里程与时间两条轴，谁先到算谁。默认 5 项带天数阈值（链条 90 / 胎压 30 / 刹车 180 /
  线管 365 / 大保养 365 天）。UI / 组件 / CSV 共用同一份 hint；旧 JSON 缺字段时按规则 key
  补模板并从当下起算，老用户不会升级后时间轴失效。
- **主动通知**：新增 `flutter_local_notifications 23` + `workmanager 0.10`。每日后台读本地
  JSON 判定到期 / 临近，每车一条通知；同日同状态指纹只提醒一次，状态变化当天会再提醒。
  Android 13+ 请求 POST_NOTIFICATIONS，加 WAKE_LOCK / RECEIVE_BOOT_COMPLETED 权限。
  通知 payload 只带车 id，冷启动与运行中点击都走 `/detail/:id` 同一路由。
- **构建链**：flutter_local_notifications 23 依赖 androidx.core 1.19，要求 compileSdk 37
  （本机已装）并开启 core library desugaring（desugar_jdk_libs 2.1.5）。
  KGP 警告新增 workmanager_android，与 home_widget 同为 Flutter 文本扫描误报，0.10.10 已是最新版。
- **验证**：`flutter analyze` 无问题；`flutter test` 94 → **106 条全过**（新增双周期 7 条 +
  通知内容 6 条）；`flutter build apk --debug` 与 `--release` 均成功，R8 构建链通过。

### 浏览器测试模式（2026-11-22）

- **目标**：不用手机模拟器，在电脑浏览器里点同一套 Flutter UI。新增条件导入的
  `web_storage.dart`（Web 端 `dart:html localStorage`，原生端空实现），
  `BikeStore` / `RideStore` / `MaintenanceItemStore` / `MaintenanceStore` / `LookupConfigStore`
  在 `kIsWeb` 分支读写 localStorage，刷新页面数据仍在。
- **原生能力降级**：`main.dart` 在 Web 跳过通知初始化 / 冷启动深链 / HomeWidget 订阅；
  `checkAndNotify()` 与 `updateBikeWidget()` 直接 no-op；图片改走 `Image.network` 显示
  blob URL，跳过 `dart:io` 删除。手机端行为完全不变。
- **验证**：`flutter analyze` 无问题；`flutter test` 106 条全过；
  `flutter build web --release` 成功，本地 `http.server` 可直接预览。

### 车型目录收敛（2026-11-22）

- **决策**：飞哥确认「只保留 VOOK ONE，其他都清理」。`allBikes` 从 9 款示例车缩到 1 款
  `demoBike`；Trek / Specialized / Giant / 九号 C80 / 小米 QiCycle / Cannondale / 美利达 /
  童车等示例一并删除。它们本是 `mock_data.py` 的本地化样本，含电动车与骑行台，
  价格/规格会过时且与「人力自行车」定位不符。
- **行为变化**：`lookupBikes()` 无命中时不再回退展示全部，改为返回空，由添加页弹窗提示
  「车型库里没有匹配的车，试试联网查参数」；用户自己的车全部走车库，不依赖内置目录。
- **保留用途**：`demoBike` 继续负责桌面组件默认车、深链兜底与添加页一键预填。
- **验证**：`core_test` 车型搜索组改为 5 条（目录唯一 / 空查询 / 命中 / 无结果 / findBikeById），
  `flutter analyze` 与 `flutter test` 全过。文档 README / ARCHITECTURE 同步。

### UI 细节修复（2026-11-22）

- **配置参数改为可选**：`add_bike_screen.dart` 去掉 `_specs.isEmpty` 的强制校验（原提示
  「请至少添加一条配置参数」）。品牌/型号/价格/里程等核心信息本就可独立保存，配置参数
  （车架、变速、轮组）只是补充；车型库收敛到 1 辆后，手填自己的车被逼编一条参数不合理。
- **统计卡等高**：`theme.dart` 的 `StatTile` 把单位行从「有 unit 才渲染」改为始终占位。
  原先「车库总里程 / 待保养」有 unit 共三行、「本月花费」无 unit 只有两行，三卡宽度由
  `Expanded` 均分却高度不齐；现在全局等高（含 `stats_screen` 的同类卡片）。

### 桌面组件视觉重做（2026-11-24）

- **问题**：飞哥真机截图对比九号出行组件，觉得自家 VOOK ONE 组件「好丑」。诊断三点：
  浅米底上白车发飘没有主体感；里程数字小（28sp）无视觉锚点；信息全平铺无层级。
- **重做**（taste 三条原则：真实内容当主角 / 清晰层级 / 克制配色）：
  - `widget_bg.xml` 浅米纯色 → 深墨绿同色相渐变，让浅色车身跳出来；
  - `widget_progress.xml` / `widget_chip.xml` 适配深底（深槽 + 亮青绿填充、描边芯片）；
  - `bike_widget.xml` / `bike_widget_small.xml`：里程放大到 42sp / 34sp 做第一落点，
    车图占近一半宽度且顶到底，顶行车名次级、位置三级，保养状态用圆点 + 文字；
  - `BikeWidgetReceiver.kt`：新增 `bike_service_dot` 按状态上色（到期亮红 / 临近亮橙 / 常态灰），
    状态色改亮以适配深底。
- **验证**：5 个改动 XML 全部通过 ET 解析；会话内 debug 构建又遇 Gradle daemon 消失（老问题），
  交飞哥本地打包真机看效果。Kotlin `setInt(setBackgroundColor)` 对 View 是 RemoteViews 标准支持。

### 桌面组件 unslop 重做（2026-11-24）

- **问题**：飞哥反馈上一轮 taste 深墨绿版本「还是难看，不如九号」。挂 unslop 技能重新审计，
  发现上一轮踩了 unslop 明令禁止的雷：① 深墨绿色相渐变背景（richness 铺在背景 = slop、
  背景读起来是绿色就过了、还跟草地壁纸撞色）；② `vook_one_widget.png` 自带蓝色地面光晕
  （colored glow）、透明像素是纯黑导致缩放渗黑边；③ 青绿强调色满屏（单位/进度/圆点/芯片字）
  + 类别 pill + 双进度条，全高亮等于没焦点。
- **方向**（unslop 五行）：车库码表 / calm·exact·a little warm / 车库工作台 / 唯一的 rich 是
  带落地阴影的白车 / signature 是一条细的青绿进度刻度。核心：把 richness 从背景挪回车本身。
- **重做**：
  - 新增 `build/gen_widget_art.py`：从 `vook_one_cutout.png`（无光晕）重制 `vook_one_widget.png`，
    去掉蓝晕、烘焙中性落地阴影、全透明像素 RGB 归一为白（消除渗边）；原图备份在 `build/`。
  - `widget_bg.xml` 深墨绿渐变 → 中性暖白 `#F6F5F1` + 浅描边（跟 App surface 同色系）；
    `widget_progress.xml` 降为细刻度 + App 主色单点强调；`widget_chip.xml` 浅描边安静芯片。
  - 两个 layout 改横向布局：车图独占右半、顶到底、`fitCenter`；左列信息三级（车名 / 38sp 大里程 /
    保养状态），文字回中性墨色，状态圆点降级为语义色。Kotlin 状态色改降饱和 `#B4483F`/`#9A6B1F`。
- **验证**：5 个 XML 通过 ET 解析；10 个控件 id 在两个布局齐全；`build/widget_new_mock.png` /
  `widget_direction_preview.jpg` 为按真实配色合成的预览。会话内构建仍受 Gradle I/O 老问题影响，
  交飞哥本地打包。

### DeepSeek 联网查询「模型没有返回内容」修复（2026-11-24）

- **问题**：飞哥在联网查询设置用 DeepSeek 预设报「模型没有返回内容」。
  核实 DeepSeek 官方文档：当前有效模型名就是 `deepseek-flash`（V4.1-Flash，预设没错），
  但 **V4 默认开启 thinking 模式**（effort=high），思考走 `reasoning_content`、最终答案才在
  `content`；且 thinking 模式下 `temperature` 静默失效、`max_tokens` 被思考大量消耗。
  本 App 查参数传的 `max_tokens: 16`（测试连接）/ `900`（查参数）被思考吃光 → `content` 空。
- **修复**：`bike_lookup.dart` 抽出纯函数 `buildChatRequestBody()`，对 DeepSeek（域名或模型名
  含 deepseek）显式加 `thinking: {type: disabled}`，让 max_tokens / temperature 作用于答案；
  其它服务商不带这个私有字段。`_messageContent` 增强兼容：content 空时兜底取
  `reasoning_content`（部分中转把答案塞这里），并对 `finish_reason=length` 给出精准提示。
- **验证**：新增 `bike_lookup_test.dart` 3 条（DeepSeek 关闭 thinking / 中转 deepseek 模型也关 /
  其它服务商不带私有字段），`flutter analyze` 无问题，`flutter test` 109 → **112 条全过**。

### 桌面组件深链冷启动修复（2026-11-23）

- **问题**：飞哥真机从桌面组件打开 App 报错。根因是两条深链跳转时机不一致——通知深链
  延迟到首帧后跳，桌面组件却在 `initState` 里 `await initiallyLaunchedFromHomeWidget()`
  后直接 `context.go()`；冷启动时 router / shell 尚未挂载完，此刻跳路由抛异常。
- **修复**：`main.dart` 统一为一条 `postFrameCallback` 处理两条深链（组件 + 通知），
  新增 `_goToDetail()` 收口，内部 `mounted` + `try/catch` 兜底；运行中 `widgetClicked`
  也走同一收口。详情页对空车本就有「找不到这辆车」兜底，不是本次报错源。
- **验证**：`flutter analyze` 无问题，`flutter test` 107 条全过。

### 桌面组件深链 404 修复（2026-11-24）

- **问题**：飞哥装上新包后从桌面组件点进 App，显示红字 `Page Not Found /
  GoException: no routes for location: bikeapp://detail/vook_one`。上次修的是跳转时机，
  这次是**路由匹配本身**：Kotlin `BikeWidgetReceiver` 用 intent data 传
  `bikeapp://detail/<id>`，Android 冷启动时 Flutter engine 把它当 App 初始路由交给 go_router；
  路由表只有 `/detail/:id`，完整 scheme URI 匹配不到 → 默认 404 页。
  `_goToDetail()` 的 `context.go('/detail/$id')` 在首帧后才跑，来不及纠正初始匹配。
- **修复**：`main.dart` 的 `createAppRouter()` 加顶层 `redirect`，在匹配前把
  `bikeapp://detail/<id>` 与 `bikeapp://<id>` 两种形式统一规范化成 `/detail/<id>`；
  异常形式（如缺 id）回首页而不是 404。路由层拦截，冷启动 / 热点击都覆盖。
- **验证**：`routing_test` 新增 2 条（完整 URI 规范化到详情、异常 URI 回首页，均断言不 404），
  `flutter analyze` 无问题，`flutter test` 107 → **109 条全过**。

### 首页改为车库列表（2026-11-22）

- **产品决策**：用户反馈首页内置 9 款车型目录「没什么用」。首页不再展示热门车型与车型搜索，
  改为读 `bikesProvider` 展示用户自己的车库；空态引导添加，卡片点击进 `/detail/:id`。
  编辑 / 删除 / 记骑行 / 设组件仍集中在「我的车库」Tab，首页保持轻量。
- **保留范围**：`local_data.dart` 的内置目录不删，只退回幕后——用于添加页资料预填与详情页
  `bikeByIdProvider` 兜底；桌面组件默认车与深链解析不受影响。
- **验证**：`ui_test` 首页两条改测空态与「有车时只显示自己的车」，`routing_test` 首页点击改从
  车库车辆进入详情；`flutter analyze` 无问题，90 条测试全过。

### 部件保养 / 组件升级 / 明细导出（2026-11-22）

按用户选定的 P0/P1/P2 清单一次落地：

- **P0 保养项化**：`maintenance.dart` 由「全局规则 + 整车里程推算」升级为 `MaintenanceItem`：
  每条项目自带 `km` 与 `intervalKm`，支持默认 5 项 + 自定义新增/改阈值/删除；
  `maintenance_items.json` 独立持久化，旧 `maintenance.json` 在首次读取时折算迁移。
  详情页改为「部件保养」列表，显示「已跑 X km · 阈值 Y km · 剩余 Z km / 已到期」。
- **P0 里程摊分**：记一次骑行时 `recordRide()` 调用 `addKmForBike()`，里程只加到这辆车的
  所有保养项；弹窗新增「本次花费（选填）」，`RideEntry.costYuan` 向后兼容旧记录（默认 0）。
- **P1 桌面组件**：`buildWidgetData()` 写入 `next_service_name/remaining/state/progress`；
  Kotlin 端按状态上色（到期红 / 临近琥珀 / 正常灰）并画细刻度；4×2 与 2×2 两种布局、
  `gen_widget_preview.py` 预览图同步更新。状态公式只在 Dart 侧算一次。
- **P1 开放明细**：备份 zip 新增 `garage_report.csv`（车辆/骑行/保养项三类行，Excel 直接可读）
  与 `maintenance_items.json`；导入时按 id 合并不覆盖，旧包无该文件自动跳过。
- **P2 首页概览**：首页顶部加「车库总里程 / 待保养数 / 本月花费」三数卡；
  待保养只统计当前车库车辆，花费按 `RideStore.monthCost()` 单月口径。
- **验证**：`flutter analyze` 无问题；`flutter test` 90 → **94 条全过**；
  `flutter build apk --debug` 成功（KGP 警告仍是已确认的 Flutter 文本误报）。

### 构建链修复：Built-in Kotlin 迁移

- 起因：Flutter 3.47 起对 AGP 9+ 启用 Built-in Kotlin，插件若以 legacy 方式 apply KGP
  （`home_widget` 0.7.0+1 的 buildscript 写死 `kotlin 1.9.0` + AGP 8.1.2）会在未来版本
  变成硬错误。debug / release 构建均出现 `plugins that apply Kotlin Gradle Plugin (KGP): home_widget` 警告。
- 处理：`home_widget` 0.7.0+1 → **0.9.2+1**（0.9.2 修 AGP 9.x 兼容 #420，0.9.2+1 修
  built-in Kotlin 下的 KGP apply #425）；`android/gradle.properties` 设
  `android.builtInKotlin=true`，AGP 内置 Kotlin 接管编译。
- **残留警告说明**：Flutter 3.47.7 的检测器是**纯文本正则扫描**插件 build.gradle
  （`FlutterPluginUtils.kt`，源码注释说明刻意不用运行时查询以规避 Gradle 生命周期问题）。
  0.9.2+1 与最新 0.10.0 的 build.gradle 均仍保留 `apply plugin: 'kotlin-android'` 字符串
  （包在 `if (!useBuiltInKotlin)` 条件内，运行时不会执行），因此警告仍会出现，属误报。
  真实 KGP 冲突已消除；彻底清除警告需等插件删掉该字符串或检测器升级。
- 验证：`flutter analyze` 无问题；`flutter test` 86 项全过；
  `flutter build apk --debug` 与 `--release`（56.4MB，R8 正常）均成功。

## 0.3.0+3（2026-11-16）

对外可信度收口：修正上版文档中的不实表述，补齐验证闭环、可见门面与治理短板。

### 修复

- **CHANGELOG 失实更正**：0.1.0 条目曾写「自适应图标」，实际当时只有默认 Flutter 占位图；
  该句已删除，本版才真正加入自适应图标。
- **统计口径**：累计 / 本月 / 次数 / 最近骑行此前按全部骑行日志计算，删车后里程不减；
  现按当前车库车辆过滤（`RideStore.forBikes`）。
- **系统备份机制**：Android 12+ 换机直传（D2D）不受旧 `fullBackupContent` 规则约束，
  新增 `data_extraction_rules.xml`，云备份与 D2D 都显式排除联网密钥；旧规则保留给 Android 11-。
- **导入体积上限**：备份包超过 50 MB 或解压后超过 300 MB 直接拒绝，防止坏包 / zip bomb 拖垮 App。
- **图片恢复计数**：Snackbar 的「N 张图」改为实际写入数，不再报计划数。
- **骑行合并上限**：`RideStore.mergeFrom` 补上 500 条封顶，与 `add()` 口径一致。
- **导出清理**：只打包车辆实际引用的图片（剔除孤儿图）、文件名精确到秒、并发防连点、
  私有目录最多保留 3 份 zip。
- 移除 `lookup_config` 里无效的 `chmod 600` 子进程调用（Android 私有目录本就按 UID 隔离）。

### 新增

- **启动图标**：脚本绘制自行车图标，含 `mipmap-anydpi-v26` 自适应前景/背景与各密度方形/圆形图标
  （`tools/gen_launcher_icons.py`，不用 AI 生图）；启动页改为品牌主色 + 自行车。
- **名字统一**：应用显示名「自行车车库」、Dart 包名 `bike_garage`、桌面快捷名全部对齐。
- **导出 / 导入真测试**：`test/backup_io_test.dart` 用临时目录跑真实文件 IO 往返
  （导出→清空→导入→恢复），补上此前高危 IO 路径零测试的缺口。
- **应用内隐私说明页**：「我的 → 联网查询设置」中可直接查看完整隐私与权限说明。
- **LICENSE**（MIT）与 CI 工作流（analyze + test + build）。
- **AAB 与分 ABI APK** 交付形态，降低安装体积。
- 架构文档同步备份模块：ARCHITECTURE.md / architecture.svg / README 目录树。

### 说明（取舍）

- 导入「合并不覆盖」在同车跨设备互导时会丢弃备份里较新的里程：本地版本优先是刻意取舍，
  导入前弹窗已明确告知。

## 0.2.0+2（2026-11-16）

功能性更新：数据备份闭环 + 桌面组件选择器预览。

### 新增

- **导入备份**：「我的」页还原图标，从系统文件选择器选 zip 恢复车库。
  - 合并不覆盖：只补本机没有的车辆 / 骑行 / 保养，已有里程与位置不回退。
  - 校验 `schemaVersion`，高版本备份拒绝导入；单条坏记录跳过。
  - 密钥文件永不进包、导入端也只读白名单，篡改包里的密钥不会被读取。
- **桌面组件预览图**：4×2 与 2×2 都配了 `previewImage`，Android 12+ 选择器里直接看到真实外观。
- **页面渲染测试**：`test/ui_test.dart` 覆盖 6 个页面，抓出并修复两个隐藏 UI bug
  （被整行注释掉的「类别分布」标题、缩略图里溢出的占位图图标）。

### 修复

- `backup_rules.xml` 密钥排除路径错误：旧写法 `support/` `Documents/` 未命中真实路径，
  改为 `lookup_config.json`（Android 上 support 目录即 `getFilesDir()`）。
- 组件 UI 去渐变、统一中性配色与字号体系（taste-frontend 原则），全 App 收敛为单一强调色。

## 0.1.0+1

首个可用版本，纯本地架构。

- 首页车型搜索、加入车库；我的车库管理（编辑 / 删除 / 设为组件 / 记里程）。
- 车辆详情：记骑行、按里程保养提醒、停车位置、AI 参数核对提示。
- 车库统计：车辆 / 价值 / 骑行 / 类别分布。
- 4×2 与 2×2 两种桌面组件，点击深链跳详情；进度条公式 Dart 单点计算。
- 可选的联网查车型参数（用户自备 Key，结果需人工核对）。
- 数据原子写、坏记录隔离、损坏文件隔离；一键导出 zip 备份。
- 发布态：独立签名、R8、包名 `com.feige.bikegarage`。
