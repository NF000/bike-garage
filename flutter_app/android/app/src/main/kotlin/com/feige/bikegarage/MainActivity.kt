package com.feige.bikegarage

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val NAV_CHANNEL = "com.feige.bikegarage/navigation"
        private const val WIDGET_CHANNEL = "com.feige.bikegarage/widget"
        private const val WIDGET_LAUNCH_ACTION = "es.antonborri.home_widget.action.LAUNCH"
    }

    /**
     * 桌面组件的刷新通道。
     *
     * home_widget 的 `updateWidget` 只是给接收器发广播，而组件接收器是
     * `exported="false"`，在 MagicOS / EMUI 上这条自我广播会被吞，导致
     * 「设为桌面组件 / 更新桌面组件」点了完全没反应（首屏正常是因为系统自己
     * 调了 onUpdate）。这里由主进程直接调 AppWidgetManager.updateAppWidget，
     * 不经过广播，返回实际刷新的组件实例数。
     */
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, WIDGET_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "refresh" -> {
                        val data = call.argument<Map<String, String>>("data") ?: emptyMap()
                        result.success(updatePlacedWidgets(applicationContext, data))
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * 从桌面组件深链进详情后按 HOME，再点 App 图标时 Activity 走 onNewIntent 回到前台，
     * Flutter 导航栈还停在详情页。这里识别「普通图标启动」（无深链 data / 非组件 action），
     * 通知 Flutter 把栈重置到首页/我的；组件深链照常交给 home_widget 处理。
     */
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val isWidgetDeepLink = intent.data != null || intent.action == WIDGET_LAUNCH_ACTION
        if (!isWidgetDeepLink) {
            flutterEngine?.let { engine ->
                MethodChannel(engine.dartExecutor.binaryMessenger, NAV_CHANNEL)
                    .invokeMethod("resetToHome", null)
            }
        }
    }
}
