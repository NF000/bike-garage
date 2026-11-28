package com.feige.bikegarage

import android.appwidget.AppWidgetManager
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
 * 标准版 4x2 桌面小组件（方案 C 浅色玻璃）：浅蓝白卡 + 深蓝灰车身 + 品牌蓝进度，
 * 车名 + 大里程 + 进度 + 状态行 + 车辆图 + 底部三个圆形快捷按钮。
 * [BikeWidgetReceiverSmall] 为紧凑版 2x2，共用本类渲染逻辑。
 *
 * 读取 Flutter 通过 HomeWidget.saveWidgetData 写入的数据，
 * 渲染到对应布局；控件 id 两个布局保持一致（不需要的设为 gone）。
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
        for (appWidgetId in appWidgetIds) {
            val views = RemoteViews(context.packageName, layoutRes).apply {
                // 车辆名（品牌 + 型号）
                val name = widgetData.getString("bike_name", null)
                setTextViewText(R.id.bike_name, name ?: "未选择车辆")

                // 类别
                val category = widgetData.getString("bike_category", null)
                setTextViewText(R.id.bike_category, category ?: "")

                // 常驻位置（App 内编辑录入）
                val location = widgetData.getString("bike_location", null)
                setTextViewText(R.id.bike_location,
                    if (location.isNullOrEmpty()) "未设置位置" else location)

                // 已行驶里程：只显示数字（单位 / 文案由布局里的静态文字承担）。
                // 进度条的目标与百分比都由 Flutter 侧 odo_goal.dart 的 odoProgress()
                // 单点算好后通过 bike_odo_goal / bike_odo_progress 推送
                // （规则：严格大于当前里程的下一个整千为目标，进度是本周期完成度），
                // 这里只负责把百分比画到 ProgressBar，不重复实现公式，避免两端漂移。
                // 兼容旧数据：老版本只写过 bike_odo_goal，没有 progress 时按旧口径回退。
                // 里程：千分位与 App 内一致（App 侧用 AppTheme.formatKm）。
                val odoKm = (widgetData.getString("bike_odo_km", null)?.toIntOrNull() ?: 0)
                    .coerceAtLeast(0)
                setTextViewText(
                    R.id.bike_odo,
                    NumberFormat.getIntegerInstance(Locale.CHINA).format(odoKm.toLong())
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
                val goal = (widgetData.getString("bike_odo_goal", null)?.toIntOrNull() ?: 1000)
                    .coerceAtLeast(1)
                val odoPercent = widgetData.getString("bike_odo_progress", null)?.toIntOrNull()
                if (odoPercent != null) {
                    setProgressBar(R.id.bike_progress, 100, odoPercent.coerceIn(0, 100), false)
                } else {
                    setProgressBar(R.id.bike_progress, goal, odoKm.coerceAtMost(goal), false)
                }

                // 下次保养：名称 + 剩余公里 / 已到期。提示文案（「剩 5 天」/
                // 「剩 62 km」/「已到期」）由 Dart 侧按里程+时间双周期算好，
                // Kotlin 只拼接展示，不重复实现阈值公式。
                val serviceName = widgetData.getString("next_service_name", null)
                val serviceHint = widgetData.getString("next_service_hint", null)
                val serviceText = if (serviceName.isNullOrEmpty()) {
                    "下次保养 · 未设置"
                } else {
                    "$serviceName · ${serviceHint ?: ""}"
                }
                setTextViewText(R.id.bike_next_service, serviceText)
                // 曾用 RemoteViews.setInt("setTextColor"/"setBackgroundColor") 反射
                // 设置状态色，但 MagicOS/EMUI 桌面 inflate 时会抛异常让整个组件
                // 显示「无法加载小部件」。状态改为只靠上面的 hint 文字表达。
                val serviceProgress =
                    (widgetData.getString("next_service_progress", null)?.toIntOrNull() ?: 0)
                        .coerceIn(0, 100)
                setProgressBar(R.id.bike_service_progress, 100, serviceProgress, false)

                // 车辆图片：内置车用静态透明车身图，避开离屏渲染可能带白底的问题；
                // 用户上传图用 Flutter 渲染结果，白底在浅卡上自然融合。
                val builtin = widgetData.getString("widget_bike_builtin", null) == "1"
                val imagePath = widgetData.getString("bike_image", null)
                if (builtin || imagePath.isNullOrEmpty()) {
                    setImageViewResource(R.id.bike_image, R.drawable.widget_bike_light)
                } else {
                    val bmp = BitmapFactory.decodeFile(imagePath)
                    if (bmp != null) {
                        setImageViewBitmap(R.id.bike_image, bmp)
                    } else {
                        setImageViewResource(R.id.bike_image, R.drawable.widget_bike_light)
                    }
                }

                // 点击组件 / 圆钮 → 拉起 App 并带深链 data。
                // Flutter 侧 redirect 把 bikeapp:// 规范化到 /detail/:id：
                //  - 整车点击 → 详情
                //  - 记骑行钮 → 详情 + action=ride（首帧后弹记账）
                //  - 保养钮   → 详情 + action=service（定位保养区）
                val bikeId = widgetData.getString("widget_bike_id", null) ?: "vook_one"
                fun intentFor(action: String? = null) = HomeWidgetLaunchIntent.getActivity(
                    context,
                    MainActivity::class.java,
                    Uri.parse(
                        if (action == null) "bikeapp://detail/$bikeId"
                        else "bikeapp://detail/$bikeId?action=$action"
                    )
                )
                setOnClickPendingIntent(R.id.widget_root, intentFor())
                setOnClickPendingIntent(R.id.widget_action_ride, intentFor("ride"))
                setOnClickPendingIntent(R.id.widget_action_service, intentFor("service"))
                setOnClickPendingIntent(R.id.widget_action_detail, intentFor())
            }
            appWidgetManager.updateAppWidget(appWidgetId, views)
        }
    }
}

/** 紧凑版 2x2 组件：车名 + 里程 + 车图 + 记骑行圆钮。 */
class BikeWidgetReceiverSmall : BikeWidgetReceiver() {
    override val layoutRes: Int = R.layout.bike_widget_small
}
