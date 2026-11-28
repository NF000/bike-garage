package com.feige.bikegarage

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val NAV_CHANNEL = "com.feige.bikegarage/navigation"
        private const val WIDGET_LAUNCH_ACTION = "es.antonborri.home_widget.action.LAUNCH"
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
