# R8 / ProGuard 保留规则（release 已开启 isMinifyEnabled = true）
#
# home_widget 依赖 androidx.work + Room，二者靠反射与注解处理器生成
# WorkDatabase_Impl / *_Dao_Impl 等类。R8 看不到这些反射引用会将其裁掉，
# 表现为启动即闪退：Failed to create an instance of
# androidx.work.impl.WorkDatabase。这是当初关闭混淆的原因。

# --- WorkManager / Room / SQLite 生成类 ---
-keep class androidx.work.** { *; }
-keep class androidx.room.** { *; }
-keep class androidx.sqlite.** { *; }
-keep class androidx.work.impl.WorkDatabase { *; }
-keep class androidx.work.impl.WorkDatabase_Impl { *; }
-keep class * extends androidx.room.RoomDatabase { *; }
-keep class * extends androidx.work.Worker { *; }
-keep class * extends androidx.work.CoroutineWorker { *; }
-keep class * extends androidx.work.ListenableWorker { *; }

# --- home_widget 插件：Manifest 注册的 Receiver / Service 与回调类 ---
-keep class es.antonborri.home_widget.** { *; }

# --- 本项目 Kotlin 组件（Manifest 中以 .XxxReceiver 相对类名注册） ---
-keep class com.feige.bikegarage.** { *; }

# --- Flutter 引擎与插件注册（GeneratedPluginRegistrant 走反射） ---
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.embedding.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class **.GeneratedPluginRegistrant { *; }

# --- 注解与泛型签名：Room / Gson / Kotlin 反射依赖 ---
-keepattributes *Annotation*
-keepattributes Signature
-keepattributes InnerClasses
-keepattributes EnclosingMethod
-keepattributes SourceFile,LineNumberTable

-dontwarn androidx.work.**
-dontwarn androidx.room.**
-dontwarn kotlinx.coroutines.**

# Flutter 引擎内置了 Play Store deferred components（Play Feature Delivery）的桥接类，
# 但本项目没有引入 com.google.android.play:core，也没有启用延迟组件。
# R8 严格模式会把这些「可选依赖缺失」当成编译错误，按 AGP 生成的
# missing_rules.txt 建议统一压制。这些代码路径运行时不会被加载。
-dontwarn com.google.android.play.core.**
