package com.feige.bikegarage

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.SharedPreferences
import android.graphics.BitmapFactory
import android.net.Uri
import android.util.TypedValue
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider
import java.text.NumberFormat
import java.util.Locale

/**
 * 组件数据键。Flutter 侧 `buildWidgetData` 生成，onUpdate 时用同一张清单从
 * SharedPreferences 还原（只取本 App 的键，避免把插件的内部布尔标记当成数据）。
 */
private val WIDGET_KEYS = listOf(
    "bike_name",
    "bike_category",
    "bike_location",
    "bike_parked_at",
    "bike_odo_km",
    "bike_odo_goal",
    "bike_odo_progress",
    "next_service_name",
    "next_service_hint",
    "next_service_progress",
    "widget_bike_builtin",
    "widget_bike_id",
    "bike_image",
)

/** SharedPreferences → 组件数据 Map（系统触发 onUpdate 时用）。 */
fun prefsToWidgetData(prefs: SharedPreferences): Map<String, String> =
    WIDGET_KEYS.mapNotNull { key ->
        prefs.all[key]?.toString()?.let { key to it }
    }.toMap()

/**
 * 把数据画成 RemoteViews。两个尺寸共用同一套控件 id，差异只在布局文件。
 *
 * [data] 直接来自 Flutter（直刷）或从 SharedPreferences 还原（系统 onUpdate），
 * 两条路径产出完全一致的画面。
 */
fun buildWidgetViews(
    context: Context,
    data: Map<String, String>,
    layoutRes: Int,
): RemoteViews = RemoteViews(context.packageName, layoutRes).apply {
    // 车辆名（品牌 + 型号）
    setTextViewText(R.id.bike_name, data["bike_name"] ?: "未选择车辆")
    setTextViewText(R.id.bike_category, data["bike_category"] ?: "")

    // 位置：优先显示「停车位置」（车现在在哪，用户最关心），没有再退回常驻位置。
    // 早期只显示常驻位置，用户记完「停车位置」却看组件没变化，会以为刷新坏了。
    val parkedAt = data["bike_parked_at"].orEmpty()
    val location = data["bike_location"].orEmpty()
    val placeText = when {
        parkedAt.isNotEmpty() -> "车在 $parkedAt"
        location.isNotEmpty() -> location
        else -> "未设置位置"
    }
    setTextViewText(R.id.bike_location, placeText)

    // 里程：千分位与 App 内一致（App 侧用 AppTheme.formatKm）。
    val odoKm = (data["bike_odo_km"]?.toIntOrNull() ?: 0).coerceAtLeast(0)
    setTextViewText(
        R.id.bike_odo,
        NumberFormat.getIntegerInstance(Locale.CHINA).format(odoKm.toLong()),
    )
    // 按位数收字号：4×2 左栏只有约 3/5 卡宽，5~6 位里程在 40sp 下会顶出边界
    // （RemoteViews 里没法让 TextView 自动缩排，这里按量级直接给字号）。
    val baseSp = if (layoutRes == R.layout.bike_widget_small) 30f else 40f
    val odoSp = when {
        odoKm >= 100000 -> baseSp * 0.55f
        odoKm >= 10000 -> baseSp * 0.75f
        else -> baseSp
    }
    setTextViewTextSize(R.id.bike_odo, TypedValue.COMPLEX_UNIT_SP, odoSp)

    // 进度：目标与百分比都由 Dart 侧 odoProgress() 单点算好
    // （目标 = 严格大于当前里程的下一个整千；百分比 = 本周期完成度），
    // 这里只画，不重复实现公式。旧数据没有 progress 时按老口径回退。
    val goal = (data["bike_odo_goal"]?.toIntOrNull() ?: 1000).coerceAtLeast(1)
    val odoPercent = data["bike_odo_progress"]?.toIntOrNull()
    if (odoPercent != null) {
        setProgressBar(R.id.bike_progress, 100, odoPercent.coerceIn(0, 100), false)
    } else {
        setProgressBar(R.id.bike_progress, goal, odoKm.coerceAtMost(goal), false)
    }

    // 下次保养：名称 + 剩余（「剩 5 天」/「剩 62 km」/「已到期」）。
    // 文案由 Dart 按里程+时间双周期算好，Kotlin 只拼接，不重复实现阈值公式。
    val serviceName = data["next_service_name"].orEmpty()
    val serviceHint = data["next_service_hint"].orEmpty()
    setTextViewText(
        R.id.bike_next_service,
        if (serviceName.isEmpty()) "下次保养 · 未设置" else "$serviceName · $serviceHint",
    )
    // 曾用 RemoteViews.setInt 反射设置状态色，但 MagicOS/EMUI 桌面 inflate 时
    // 会抛异常让整个组件显示「无法加载小部件」。状态只靠上面的文字表达。
    val serviceProgress = (data["next_service_progress"]?.toIntOrNull() ?: 0)
        .coerceIn(0, 100)
    setProgressBar(R.id.bike_service_progress, 100, serviceProgress, false)

    // 车辆图片：内置车用静态透明车身图；用户上传图用 Flutter 渲染结果。
    val builtin = data["widget_bike_builtin"] == "1"
    val imagePath = data["bike_image"].orEmpty()
    if (builtin || imagePath.isEmpty()) {
        setImageViewResource(R.id.bike_image, R.drawable.widget_bike_light)
    } else {
        val bitmap = BitmapFactory.decodeFile(imagePath)
        if (bitmap != null) {
            setImageViewBitmap(R.id.bike_image, bitmap)
        } else {
            setImageViewResource(R.id.bike_image, R.drawable.widget_bike_light)
        }
    }

    // 点击组件 / 圆钮 → 拉起 App 并带深链 data（Flutter 侧再规范化到 /detail/:id）。
    val bikeId = data["widget_bike_id"].orEmpty().ifEmpty { "vook_one" }
    fun intentFor(action: String? = null) = HomeWidgetLaunchIntent.getActivity(
        context,
        MainActivity::class.java,
        Uri.parse(
            if (action == null) "bikeapp://detail/$bikeId"
            else "bikeapp://detail/$bikeId?action=$action"
        ),
    )
    setOnClickPendingIntent(R.id.widget_root, intentFor())
    setOnClickPendingIntent(R.id.widget_action_ride, intentFor("ride"))
    setOnClickPendingIntent(R.id.widget_action_service, intentFor("service"))
    setOnClickPendingIntent(R.id.widget_action_detail, intentFor())
}

/**
 * 不依赖广播的直刷：在主进程直接调 AppWidgetManager.updateAppWidget。
 *
 * 为什么不用 home_widget 的 `updateWidget`：它在原生侧只是对接收器 sendBroadcast，
 * 而我们的两个接收器是 `exported="false"`；在 MagicOS / EMUI 这类 ROM 上，
 * 应用自己发给自己组件的广播经常被吞掉——表现就是「第一次（系统拉起 onUpdate）
 * 显示正常，之后点『更新 / 设为桌面组件』全部无效，也没有任何报错」。
 *
 * 返回实际刷新的组件实例数（0 = 桌面上没有添加组件）。
 */
fun updatePlacedWidgets(context: Context, data: Map<String, String>): Int {
    val manager = AppWidgetManager.getInstance(context)
    val targets = listOf(
        BikeWidgetReceiver::class.java to R.layout.bike_widget,
        BikeWidgetReceiverSmall::class.java to R.layout.bike_widget_small,
    )
    var refreshed = 0
    for ((cls, layout) in targets) {
        val ids = manager.getAppWidgetIds(ComponentName(context, cls))
        for (id in ids) {
            manager.updateAppWidget(id, buildWidgetViews(context, data, layout))
            refreshed++
        }
    }
    return refreshed
}

/**
 * 标准版 4x2 桌面小组件：浅蓝白卡 + 深蓝灰车身 + 品牌蓝进度，
 * 车名 + 大里程 + 进度 + 状态行 + 车辆图 + 三个圆形快捷按钮。
 * [BikeWidgetReceiverSmall] 为紧凑版 2x2，共用同一套渲染逻辑。
 */
open class BikeWidgetReceiver : HomeWidgetProvider() {

    /** 各尺寸组件对应的布局 */
    open val layoutRes: Int = R.layout.bike_widget

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences
    ) {
        // 系统（launcher 添加组件、开机、宿主重启）触发这条路：从 SharedPreferences 还原数据。
        val data = prefsToWidgetData(widgetData)
        for (appWidgetId in appWidgetIds) {
            appWidgetManager.updateAppWidget(appWidgetId, buildWidgetViews(context, data, layoutRes))
        }
    }
}

/** 紧凑版 2x2 组件：车名 + 里程 + 车图 + 记骑行圆钮。 */
class BikeWidgetReceiverSmall : BikeWidgetReceiver() {
    override val layoutRes: Int = R.layout.bike_widget_small
}
