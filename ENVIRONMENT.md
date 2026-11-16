# 环境配置与软件清单（Bike Showcase Flutter App）

本文档说明构建/运行本项目所需的**软件版本**、**必须设置的环境变量**，以及本机当前实际状态。按文档配置即可在一台新机器上从零跑起来。

> **架构提示**：当前 App 是**本地优先**架构（无后端、无服务器、无账号体系），
> 只有「联网查车型参数」会在用户主动点击时向自己配置的大模型服务发一次 HTTPS 请求，
> 因此申请了 INTERNET 权限；其余功能全部离线可用。
> `backend/` 只是早期 FastAPI 原型，构建与运行主工程**完全不需要 Python**。
> 环境清单里的 Python 仅为将来翻阅历史原型时参考。

---

## 一、必须安装的软件及版本

| 软件 | 推荐版本 | 作用 | 本机实际位置 |
|---|---|---|---|
| **Flutter SDK** | **3.47.x (stable)** | 框架核心（含 Dart SDK） | `D:\software\flutter\flutter` |
| **Dart SDK** | 随 Flutter（3.13.x） | 内置在 Flutter 内 | `D:\software\flutter\flutter\bin\cache\dart-sdk` |
| **Android SDK** | platform **android-37 (API 37)**，build-tools **36.0.0** | Android 构建/运行 | `D:\software\Android\sdk` |
| **Android NDK** | **r28c = 28.2.13676358** | `home_widget` 插件的 `jni` 模块需要真正的 NDK 工具链 | `D:\software\Android\sdk\ndk\28.2.13676358` |
| **Java (JDK)** | 见下方「JDK 专节」 | Gradle/Kotlin 编译 | 当前用 Android Studio 自带 JBR（OpenJDK 25.0.3），见 `D:\software\Android\Android Studio\jbr` |
| **Android Studio** | 最新版（含 Emulator / SDK Manager / JBR） | 模拟器、SDK 管理、IDE | `D:\software\Android\Android Studio` |
| **Git** | 任意较新版本 | 版本管理 | `D:\software\Git\bin\git.exe` |
| **Python** | 仅历史后端原型需要（**主工程不需要**） | `backend/` 里的 FastAPI Demo | Anaconda 已于 2026-10-29 卸载，现为 Miniconda：`D:\software\miniconda3`（裸 `python` 不在 PATH，需先 `conda activate <env>`） |

> ⚠️ 版本红线：
> - **不要**用 Flutter 老版本；`home_widget` 必须 **0.7.0+1**（旧版 0.4.x 不兼容 Flutter 3.47 的 `ViewConfiguration` API）。
> - Gradle 9.3.1 **要求 JDK 17+**，低于 17 会直接报版本不兼容。
> - NDK 必须装**真实工具链**（不能只放空目录），否则 `:jni:configureCMakeDebug` 失败。

---

## 二、JDK / JAVA_HOME 专节（重点）

### 当前状态
- 本机**没有**设置 `JAVA_HOME`，项目**照样能编译通过**。
- 原因：Flutter 会自动探测并使用 **Android Studio 自带的 JBR**（路径 `D:\software\Android\Android Studio\jbr`，即 OpenJDK **25.0.3**）。这是官方推荐的用法，无需你单独装 JDK。

### 如果你要自己安装/设置 JAVA_HOME
1. **装什么版本**：安装 **JDK 17 LTS** 或 **JDK 21 LTS**（最低 JDK 17，因为 Gradle 9.3.1 + AGP 8.x 都要求 Java 17+）。
   - ❌ 不要装 JDK 8 / 11（太旧，Gradle 9 会拒绝）。
   - ✅ 推荐下载 **Eclipse Temurin JDK 17/21 LTS**：https://adoptium.net （或 Oracle JDK 17/21 LTS）。
2. **安装后设置**：
   - 新建系统/用户变量 `JAVA_HOME = C:\...\jdk-17.x.x`（指向 JDK 安装根目录，**不要**指向 `jre` 子目录）。
   - 把 `%JAVA_HOME%\bin` 加入 `PATH`。
3. **两种用法二选一，不要混用**：
   - 方案 A（最简单，当前在用）：**不设 JAVA_HOME**，让 Flutter 用 Android Studio 的 JBR。
   - 方案 B：设 `JAVA_HOME` 指向你装的 JDK 17/21（或指向 JBR 目录也行）。
   - 关键是保持**一个一致的 JDK 17+**，避免版本错乱。

---

## 三、必须配置的环境变量

> ⚠️ **Windows 跨盘符大坑（最重要）**：本项目在 **D 盘**。Kotlin 增量缓存在 Windows 上会把“引用文件”和“缓存”的盘符根目录做相对路径计算，**只要项目、pub 缓存、Gradle 主目录不在同一盘符，就会报 `different roots` 编译失败**。因此下面三个缓存变量**必须和项目放在同一盘（D 盘）**。

| 变量名 | 必须？ | 推荐值 | 作用 |
|---|---|---|---|
| `PUB_CACHE` | ✅ 必须 | `D:\pub_cache` | Dart/Flutter 包缓存。**必须与项目同盘**（否则触发 Kotlin 跨盘符报错）。 |
| `GRADLE_USER_HOME` | ✅ 必须 | `D:\gradle_home` | Gradle 主目录（含 wrapper 发行包、依赖缓存、守护进程）。**必须与项目同盘**。 |
| `ANDROID_SDK_HOME` | 强烈建议 | `D:\android_home` | Android 的 `.android` 目录（含 AVD 模拟器镜像、adb key）。默认在 `C:\Users\你\.android`，占几个 GB，挪到 D 既省 C 盘又避免潜在跨盘问题。 |
| `ANDROID_HOME` / `ANDROID_SDK_ROOT` | 建议 | `D:\software\Android\sdk` | 指向 Android SDK。Flutter 也能通过 `android/local.properties` 里的 `sdk.dir` 自动找到，可不设；但部分命令行工具需要。 |
| `FLUTTER_ROOT` | 可选 | `D:\software\flutter\flutter` | Flutter 安装目录。一般不用设，flutter 自身能定位；个别脚本需要。 |
| `JAVA_HOME` | 可选 | 见第二节 | 不设也能跑（用 JBR）；要设就指向 JDK 17+。 |
| `CHROME_EXECUTABLE` | 可选 | Chrome 路径 | 仅做 Web 调试时需要（本机未装 Chrome，Web 端不可用）。 |

### 需要加入 `PATH` 的目录
- `D:\software\flutter\flutter\bin`
- `D:\software\Git\bin`
- `D:\software\Android\sdk\platform-tools`（含 `adb`）
- `D:\software\Android\sdk\cmdline-tools\latest\bin`（含 `sdkmanager`）
- （可选）`%JAVA_HOME%\bin`

### 本机当前已设置（持久化在用户环境变量 `HKCU\Environment`）
- ✅ `PUB_CACHE = D:\pub_cache`
- ✅ `GRADLE_USER_HOME = D:\gradle_home`
- ✅ `ANDROID_SDK_HOME = D:\android_home`
- ⬜ `ANDROID_HOME` / `ANDROID_SDK_ROOT` / `FLUTTER_ROOT` / `JAVA_HOME` = 空（由安装路径/`local.properties` 自动推断，无需设）

> 这些变量已通过 `setx` 持久化，新开的终端会自动继承。若某个旧终端没生效，可在该终端临时设：
> ```bat
> set PUB_CACHE=D:\pub_cache
> set GRADLE_USER_HOME=D:\gradle_home
> set ANDROID_SDK_HOME=D:\android_home
> ```

---

## 四、其它系统设置

- **Windows 开发人员模式必须打开**（设置 → 开发者设置 → 开“开发人员模式”），或**用管理员身份**运行终端。
  - 原因：构建 Android 插件时需要 Windows 符号链接权限，`flutter build/run` 否则会卡在 `Building with plugins requires symlink support`。
- **Android 许可**：首次配置后执行 `flutter doctor --android-licenses` 并全部同意（本机已完成）。

---

## 五、在一台新机器上从零搭建的步骤

1. 安装 **Flutter 3.47.x**（stable），把 `flutter\bin` 加入 PATH。
2. 安装 **Android Studio**（最新版）。
3. 用 SDK Manager / sdkmanager 安装：
   - Android SDK Platform **android-37 (API 37)**
   - **build-tools 36.0.0**
   - **NDK r28c (28.2.13676358)**：`sdkmanager "ndk;28.2.13676358"`
4. （可选）安装 **JDK 17 或 21 LTS** 并设置 `JAVA_HOME`；或不设（用 Android Studio 的 JBR）。
5. 设置环境变量（见第三节），**确保 `PUB_CACHE`、`GRADLE_USER_HOME`、项目目录都在同一盘**。
6. `flutter doctor --android-licenses` → 全部同意。
7. 打开 **Windows 开发人员模式**（或以管理员运行终端）。
8. 启动模拟器：`flutter emulators --launch Pixel_10`（AVD 需自行创建：API 37 的 Pixel 设备）。
9. 构建运行：
   ```bat
   cd D:\project\app-project\bicycle\flutter_app
   flutter pub get
   flutter run -d emulator-5554
   ```

---

## 六、缓存位置一览（当前都在 D 盘）

| 缓存 | 当前位置 | 原默认位置（已停用） |
|---|---|---|
| Pub 包缓存 | `D:\pub_cache` | `C:\Users\你\AppData\Local\Pub\Cache` |
| Gradle 主目录 | `D:\gradle_home` | `C:\Users\你\.gradle` |
| Android / AVD | `D:\android_home\.android` | `C:\Users\你\.android` |
| Flutter SDK 内部缓存 | `D:\software\flutter\flutter\bin\cache` | （同，一直在 D） |
| 项目构建产物 | `flutter_app/build`、`flutter_app/android/.gradle`、`flutter_app/.dart_tool` | （项目目录内，D 盘） |

> 注：C 盘目前仍残留三份孤儿缓存（`C:\Users\你\.gradle`、`C:\Users\你\AppData\Local\Pub\Cache`、`C:\Users\你\.android`），它们已不被使用，仅占用空间，可在你自己的终端里手动删除：
> ```bat
> rmdir /s /q "C:\Users\你\.gradle"
> rmdir /s /q "C:\Users\你\AppData\Local\Pub\Cache"
> rmdir /s /q "C:\Users\你\.android"
> ```

---

## 七、快速自检命令

```bat
flutter doctor -v        :: 检查工具链是否齐全（本机应除 Chrome/VS 外全绿）
echo %PUB_CACHE%         :: 应为 D:\pub_cache
echo %GRADLE_USER_HOME%  :: 应为 D:\gradle_home
echo %ANDROID_SDK_HOME%  :: 应为 D:\android_home
"D:\software\Android\Android Studio\jbr\bin\java.exe" -version   :: 裸 java 不在 PATH，须用 JBR 全路径
```

> **跑 `flutter test` 的坑**：WorkBuddy / 代理工具会注入 `HTTP_PROXY` 等变量，
> 导致 flutter_tester 的本地 WebSocket 握手被代理拦截，报
> `WebSocketException: Invalid WebSocket upgrade request`。
> 在 Git Bash 里绕过：
> ```bash
> env -u HTTP_PROXY -u HTTPS_PROXY -u http_proxy -u https_proxy \
>   NO_PROXY=localhost,127.0.0.1 flutter test
> ```

---

## 八、release 签名与私钥（务必备份）

| 项 | 位置 / 值 |
|---|---|
| keystore | `flutter_app\android\keystore\bike-release.jks` |
| 口令文件 | `flutter_app\android\key.properties`（storeFile / keyAlias / storePassword / keyPassword） |
| 别名 | `bike-release`（RSA 2048，有效期 10000 天） |
| applicationId | `com.feige.bikegarage` |
| 生成工具 | `D:\software\Android\Android Studio\jbr\bin\keytool.exe`（裸 `java` / `keytool` 不在 PATH） |

- `build.gradle.kts` 读 `key.properties` 配置 release 签名；该文件缺失时自动回退 debug 签名，
  clone 后仍可直接 `flutter run --release`。
- `*.jks`、`key.properties`、`android/keystore/` 已被两层 `.gitignore` 拦截，**绝不入库**。
- **私钥丢失就无法再发布同包名的更新**，请把 `.jks` 与口令另存到项目外的安全位置。
- release 已开启 R8；`proguard-rules.pro` 保留 WorkManager / Room / home_widget / Flutter 反射类，
  改动这些依赖后务必重新做一次冷启动回归。
