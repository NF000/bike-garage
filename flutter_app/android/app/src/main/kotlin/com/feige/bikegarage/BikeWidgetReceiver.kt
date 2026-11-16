package com.feige.bikegarage

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.graphics.BitmapFactory
import android.net.Uri
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * 标准版 4x2 桌面小组件：左列 型号钉顶 / 里程 + 进度条居中 / 类别标签压底，
 * 右列 常驻位置 + 车辆图（带落地投影）。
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
                // 进度条目标由 Flutter 侧的 odo_goal.dart 单点计算后通过
                // bike_odo_goal 推送（规则：严格大于当前里程的下一个整千公里），
                // 这里只负责把数值画到 ProgressBar，不重复实现公式，避免两端漂移。
                // 兼容旧数据：老版本没写过 bike_odo_goal 时回退到 1000。
                val odoKm = (widgetData.getString("bike_odo_km", null)?.toIntOrNull() ?: 0)
                    .coerceAtLeast(0)
                setTextViewText(R.id.bike_odo, "$odoKm")
                val goal = (widgetData.getString("bike_odo_goal", null)?.toIntOrNull() ?: 1000)
                    .coerceAtLeast(1)
                setProgressBar(R.id.bike_progress, goal, odoKm.coerceAtMost(goal), false)

                // 车辆图片
                val imagePath = widgetData.getString("bike_image", null)
                if (!imagePath.isNullOrEmpty()) {
                    val bmp = BitmapFactory.decodeFile(imagePath)
                    if (bmp != null) setImageViewBitmap(R.id.bike_image, bmp)
                }

                // 点击整个组件 → 直接拉起 App 并带上深链 data，
                // Flutter 侧通过 HomeWidget.widgetClicked / initiallyLaunchedFromHomeWidget
                // 拿到 bikeapp://detail/<bikeId> 后跳转对应详情页
                val bikeId = widgetData.getString("widget_bike_id", null) ?: "vook_one"
                val pendingIntent = HomeWidgetLaunchIntent.getActivity(
                    context,
                    MainActivity::class.java,
                    Uri.parse("bikeapp://detail/$bikeId")
                )
                setOnClickPendingIntent(R.id.widget_root, pendingIntent)
            }
            appWidgetManager.updateAppWidget(appWidgetId, views)
        }
    }
}

/** 紧凑版 2x2 组件：只展示品牌型号 + 里程数字 + 车图 */
class BikeWidgetReceiverSmall : BikeWidgetReceiver() {
    override val layoutRes: Int = R.layout.bike_widget_small
}
