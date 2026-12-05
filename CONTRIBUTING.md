# 参与开发

先读 [`README.md`](README.md) 的功能与隐私说明，以及 [`ARCHITECTURE.md`](ARCHITECTURE.md) 的分层约定。
主工程在 `flutter_app/`；`archive/backend-fastapi/` 是已停止维护的历史原型，不参与构建，不要在里面改代码。

## 环境

Flutter 3.47.x stable（含 Dart 3.13.x）、Android SDK API 37 / build-tools 36.0.0、NDK r28c、JDK 17+。
完整版本清单与本机配置见 [`ENVIRONMENT.md`](ENVIRONMENT.md)。

## 本地跑起来

```bash
cd flutter_app
flutter pub get
flutter test    # 220 项；改动后必须全绿
flutter analyze # 必须 No issues found
flutter run
```

`key.properties` 不需要：缺失时 release 构建会回退 debug 签名，不影响开发与测试。
浏览器模式（`flutter build web --release` + `python tools/serve_web.py`）可在无模拟器时检查 UI，
但桌面组件、通知、备份文件 IO、相册持久化必须真机验证。

## 改动约定

- **提交信息**用 conventional 前缀：`feat:` / `fix:` / `perf:` / `refactor:` / `docs:` / `chore(deps):`，
  后面跟一句中文说明。发版提交在末尾附 `；发版 x.y.z+N`。
- **分层不要打通**：`lib/` 下 UI（`screens/` `widgets/`）→ provider（`providers.dart`）→ store（纯文件 IO + 纯函数）→
  `JsonFileStore`（原子写 / tmp 恢复 / Web 分支）。统计和预测计算放在 store 的纯函数里，不放进 Widget。
- **写操作收口**：新增写路径要同步更新 `JsonFileStore` 缓存并确保 bump `garageRevision`，
  否则 UI 不会刷新；不要绕过 store 直接写 JSON 文件。
- **联网是例外，不是常态**：默认离线。新增联网能力必须用户主动触发、只走 HTTPS、显式拒绝 3xx 重定向、
  不内置端点或密钥，并在 `README.md` 的隐私说明中同步列出。
- **不提交的东西**：签名私钥（`*.jks` / `keystore/`）、`key.properties`、`.env*`、
  构建产物（`build/`）、APK / AAB、测试沙盒、调试截图、设计中间产物。`.gitignore` 已覆盖，提交前用
  `git status --ignored` 复核一遍。

## 测试

- 逻辑与 widget 测试放 `test/`；涉及文件的测试每个用例换独立临时目录，不要复用固定沙盒路径。
- 补测试优先于补注释：修 bug 的 PR 应带一条能复现该 bug 的测试。
- 真机回归清单：深链（组件 / 通知）、桌面组件刷新、通知权限、备份导出 → 导入往返、GPX/TCX/FIT 批量导入。

## PR

一个 PR 只做一件事；描述里写清「改了什么 / 为什么 / 怎么验证」。
涉及架构或依赖增删时，同步更新 `ARCHITECTURE.md` 末尾的决策记录表和 `README.md` 对应章节——
项目约定是**改实现必须反向改文档**，不要只留代码。
