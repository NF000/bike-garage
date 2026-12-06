# 环境配置与软件清单

本文档说明构建/运行本项目所需的软件版本、环境变量与系统设置。正文是**通用要求**，
任何机器照着配即可；原作者的本机实际路径集中在文末附录，仅供参考，不是前置条件。

> **架构提示**：App 是**本地优先**架构（无后端、无服务器、无账号体系），
> 只有两处会主动发 HTTPS——「联网查车型参数」与统计页「让 AI 分析」（骑行建议），
> 都必须用户点击触发，地址与密钥由用户自己配置，因此申请了 INTERNET 权限；其余功能全部离线可用。
> 主工程是纯 Flutter 工程，构建与运行**完全不需要 Python**（`flutter_app/tools/` 下的图片处理脚本按需可选）。

---

## 一、必须安装的软件及版本

| 软件 | 推荐版本 | 作用 |
|---|---|---|
| **Flutter SDK** | **3.47.x (stable)** | 框架核心（含 Dart SDK 3.13.x） |
| **Android SDK** | platform **android-37 (API 37)**，build-tools **36.0.0** | Android 构建/运行 |
| **Android NDK** | **r28c = 28.2.13676358** | `home_widget` 插件的 `jni` 模块需要**真实的 NDK 工具链** |
| **Java (JDK)** | JDK 17 / 21 LTS，或用 Android Studio 自带 JBR | Gradle/Kotlin 编译；低于 17 不行 |
| **Android Studio** | 最新版（含 Emulator / SDK Manager / JBR） | 模拟器、SDK 管理、IDE |
| **Git** | 任意较新版本 | 版本管理 |
| **Python** | 可选（**主工程不需要**） | 仅 `flutter_app/tools/` 下的图片/图标处理脚本按需使用 |

> ⚠️ 版本红线：
> - `home_widget` 保持 **0.9.2+1**：2026-12-06 试升 0.10.0 失败——该版自身 Kotlin 源码引用了不存在的
>   `HomeWidgetGlanceStateDefinition` / `HomeWidgetLaunchIntent`，`:home_widget:compileReleaseKotlin` 报错，属上游包缺陷，已回滚。
>   旧版 0.4.x 不兼容 Flutter 3.47 的 `ViewConfiguration` API。
> - `xml` 锁在 **7.1.0**：7.2.0 要求 Dart SDK ^3.14，而本项目跟随 Flutter 3.47.7（Dart 3.13.5），升不上去；要升 xml 必须先升 Flutter。
> - Gradle 9.3.1 **要求 JDK 17+**。
> - NDK 不能只放空目录，否则 `:jni:configureCMakeDebug` 失败。

---

## 二、JDK / JAVA_HOME

**最省事的做法：不设 `JAVA_HOME`。** Flutter 会自动探测 Android Studio 自带的 JBR，
这是官方支持的用法。

如果确实要自己装：

1. 装 **JDK 17 LTS** 或 **JDK 21 LTS**（推荐 Eclipse Temurin 或 Oracle，https://adoptium.net）。
   不要装 JDK 8 / 11——Gradle 9 会拒绝。
2. 设置 `JAVA_HOME = <JDK 安装根目录>`（**不要**指向 `jre` 子目录），并把 `%JAVA_HOME%\bin` 加入 `PATH`。
3. 两种用法二选一，不要混用：让 Flutter 用 JBR，或设 `JAVA_HOME` 指向你装的 JDK。
   关键是保持一致，避免版本错乱。

---

## 三、环境变量

> ⚠️ **Windows 跨盘符大坑**：Kotlin 增量缓存会把「引用文件」和「缓存」的盘符根目录做相对路径计算。
> 只要**项目目录、pub 缓存、Gradle 主目录不在同一盘符**，就会报 `different roots` 编译失败。
> 下面标 ✅ 的两个变量必须与项目放在同一盘。macOS / Linux 用户不受此限制，用默认位置即可。

| 变量名 | 必须？ | 建议值 | 作用 |
|---|---|---|---|
| `PUB_CACHE` | ✅ Windows 必须 | `<项目所在盘>\pub_cache` | Dart/Flutter 包缓存，必须与项目同盘 |
| `GRADLE_USER_HOME` | ✅ Windows 必须 | `<项目所在盘>\gradle_home` | Gradle 主目录，必须与项目同盘 |
| `ANDROID_SDK_HOME` | Windows 建议 | `<项目所在盘>\android_home` | `.android` 目录（AVD 镜像、adb key），默认在用户目录占几个 GB |
| `ANDROID_HOME` / `ANDROID_SDK_ROOT` | 可选 | SDK 安装路径 | Flutter 也能通过 `android/local.properties` 的 `sdk.dir` 自动找到 |
| `FLUTTER_ROOT` | 可选 | Flutter 安装路径 | 个别脚本需要 |
| `JAVA_HOME` | 可选 | 见第二节 | 不设也能跑 |
| `CHROME_EXECUTABLE` | 可选 | Chrome 路径 | 仅 Web 调试需要 |

**加入 PATH**：`flutter\bin`、`Git\bin`、`Android\sdk\platform-tools`（adb）、
`Android\sdk\cmdline-tools\latest\bin`（sdkmanager）。

---

## 四、其它系统设置

- **Windows 开发人员模式必须打开**（设置 → 开发者设置），或以管理员身份运行终端。
  否则构建 Android 插件时会卡在 `Building with plugins requires symlink support`。
- 首次配置后执行 `flutter doctor --android-licenses` 并全部同意。

---

## 五、新机器从零搭建

1. 安装 **Flutter 3.47.x stable**，把 `flutter\bin` 加入 PATH。
2. 安装 **Android Studio** 最新版。
3. SDK Manager 安装：Platform **android-37**、**build-tools 36.0.0**、
   **NDK 28.2.13676358**（`sdkmanager "ndk;28.2.13676358"`）。
4. JDK 用 Android Studio 的 JBR，或自行安装 17/21 LTS（见第二节）。
5. Windows 用户设置第三节的环境变量，**确保 `PUB_CACHE`、`GRADLE_USER_HOME` 与项目同盘**。
6. `flutter doctor --android-licenses` → 全部同意；打开 Windows 开发人员模式。
7. 创建 API 37 的 Android 模拟器（如 Pixel 设备镜像），或连接真机。
8. 构建运行：

   ```bash
   cd flutter_app
   flutter pub get
   flutter run
   ```

无需后端、账号或 API Key。没有签名文件时 release 构建会回退 debug 签名，不影响开发与测试。

---

## 六、缓存位置

构建产物在项目内：`flutter_app/build`、`flutter_app/android/.gradle`、`flutter_app/.dart_tool`。
依赖缓存按第三节的环境变量决定（Windows 上务必与项目同盘）。
这些目录都已列入 `.gitignore`，不要提交。

> **跑 `flutter test` 的坑**：某些 Agent / 代理工具会注入 `HTTP_PROXY` 等变量，
> 导致 flutter_tester 的本地 WebSocket 握手被代理拦截，报
> `WebSocketException: Invalid WebSocket upgrade request`。Git Bash 下绕过：

```bash
env -u HTTP_PROXY -u HTTPS_PROXY -u http_proxy -u https_proxy \
  NO_PROXY=localhost,127.0.0.1 flutter test
```

---

## 七、release 签名与私钥（务必备份）

| 项 | 值 |
|---|---|
| keystore | `flutter_app/android/keystore/bike-release.jks` |
| 口令文件 | `flutter_app/android/key.properties`（storeFile / keyAlias / storePassword / keyPassword） |
| 别名 | `bike-release-2026`（RSA 2048，自签 CN=Feige/O=BikeGarage，有效期 10950 天） |
| 当前证书 SHA-256 | `66:0B:21:C3:6D:50:4F:0B:6D:2D:CD:2B:D5:8C:19:2E:35:2E:B3:09:49:86:CD:87:BF:32:B9:A8:77:CA:21:BC` |
| applicationId | `com.feige.bikegarage` |
| 生成工具 | JDK 的 `keytool`（可能不在 PATH，用 JDK/JBR 全路径） |

- 2026-12-06 已做签名轮转：旧证书 SHA-256 `59:D3:57:DA:B8:E4:0E:E8:69:DD:DA:1E:85:7A:FE:F0:79:E0:DC:48:BA:8B:53:A0:F0:F3:4A:33:56:63:15:1F` 已作废；v0.9.0 及更早版本签名身份不再延续，用户需卸载重装。旧材料备份在 `D:\backup\bike-garage-signing\v0.9.0\`，新证书与口令备份在 `D:\backup\bike-garage-signing\new-2026-12-06\`（**这两个备份目录在项目外，勿删**）。
- `build.gradle.kts` 读 `key.properties` 配置 release 签名；文件缺失时自动回退 debug 签名。
- `*.jks`、`key.properties`、`android/keystore/` 已被两层 `.gitignore` 拦截，**绝不入库**。
- **私钥丢失就无法再发布同包名的更新**：请把 `.jks` 与口令另存到项目外的安全位置。
- release 已开启 R8；`proguard-rules.pro` 保留 WorkManager / Room / home_widget / Flutter 反射类，
  改动这些依赖后务必重新做一次冷启动回归。

---

## 附录 A：原作者本机环境（仅参考，不是前置条件）

原作者开发机为 Windows 11，软件装在 `D:\software\`，项目在 `D:\project\`：

| 项 | 原作者实际值 |
|---|---|
| Flutter | `D:\software\flutter\flutter` |
| Android SDK | `D:\software\Android\sdk`（API 37 / build-tools 36.0.0 / NDK 28.2.13676358） |
| JDK | Android Studio 自带 JBR（OpenJDK 25.0.3），未设 `JAVA_HOME` |
| 缓存 | `PUB_CACHE=D:\pub_cache`、`GRADLE_USER_HOME=D:\gradle_home`、`ANDROID_SDK_HOME=D:\android_home`（均与项目同盘） |
| Git | `D:\software\Git\bin\git.exe` |
| Python | Miniconda `D:\software\miniconda3`（仅翻阅历史原型用） |

环境变量已通过 `setx` 持久化在用户环境变量 `HKCU\Environment`；新开终端自动继承。
PATH 里含 `D:\software\flutter\flutter\bin`、`D:\software\Git\bin`、
`D:\software\Android\sdk\platform-tools`、`D:\software\Android\sdk\cmdline-tools\latest\bin`。

快速自检（原作者机器）：

```bat
flutter doctor -v
echo %PUB_CACHE%
echo %GRADLE_USER_HOME%
echo %ANDROID_SDK_HOME%
```
