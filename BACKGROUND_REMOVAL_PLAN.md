# 自行车图片去背景 · 技术方案

> 决策记录：2026-11-27。本文讨论「用户上传任意自行车照片，如何变成桌面组件里好看的透明车图」。
> 路线 1（开发期批处理工具）已落地，见 `flutter_app/tools/prepare_bike_art.py`。
> 本文重点是路线 2（App 内一键去背）的可行性与推荐路径，供后续决策，暂不实现。

## 一、问题拆成两个独立子问题

很多人把「去背景」当一件事，其实是两件：

1. **抠图（去背景）**：重活，需要模型。输出透明 PNG。
2. **自适应提亮**：轻活，纯像素运算。让暗车在近黑组件底上清晰。

关键判断：**第 2 件已经解决**（`lib/image_lift.dart`，App 内自动做），
且它是「透明车图在深色组件里好不好看」的真正瓶颈。
实测（4 张 VCG 实拍图）：抠图边缘质量很好，但红车/黑车原始抠图直接贴深底会融进去；
统一提亮会让白车过曝；只有按主体亮度自适应 gamma 才四张都清晰。
结论：**抠图质量不是主要矛盾，提亮才是。** 这直接影响路线 2 的优先级判断。

## 二、路线对比

| 路线 | 做法 | 包体 | 隐私 | 质量 | 结论 |
|---|---|---|---|---|---|
| 1 开发期批处理 ✅已做 | 照片丢文件夹→脚本抠图+提亮+裁切→成品图 | 0 | 本地 | 最高（云端大模型） | 日常够用，推荐主力 |
| 2a 现成包 flutter_bg_remover | 首次下载 U2Net 模型到设备，之后端侧推理 | 模型约几十 MB（按需下载） | 本地 | 中（U2Net 320×320） | 可行但有坑，见下 |
| 2b 自集成 tflite_flutter | 打包 u2netp.tflite（4.5MB）+ 手写前后处理 | +4.5MB | 本地 | 中低 | 可控但工作量大 |
| 2c MediaPipe Selfie Segmenter | 人像分割模型 | 小 | 本地 | 差（对自行车） | 不推荐，模型为人优化 |
| 3 云端抠图 API | 上传图片到服务 | 0 | 外传 | 最高 | 与「本地优先」冲突，不推荐 |

## 三、路线 2 详细分析

### 3.1 现成包 flutter_bg_remover（推荐优先考虑）

pub.dev 包：`flutter_bg_remover`（0.0.3，2025-10 发布，MIT）。
- 原理：U2Net ONNX / onnxruntime，输入 320×320，输出 alpha mask
- 完全端侧，模型首次按需下载（有进度回调），之后离线
- API 简单：`initialize()` → `removeBackground(bytes, quality)` → `pngBytes`
- 提供了 fast/balanced/high 三档边缘质量
- **风险点**：
  1. **Android only** —— 项目目前支持 Web 测试模式，端侧包在 Web 下要条件导入/禁用
  2. **模型按需下载** —— 首次使用要联网且下载几十 MB，弱网体验差；
     可考虑把模型打进 assets 但会增大 APK
  3. **U2Net 320×320 的细节损失** —— 自行车细辐条/链条在 320 分辨率下会糊，
     需要用它的 high 档 + 边缘细化；实测云端大模型抠图辐条根根分明，端侧 U2Net 达不到
  4. 包很新（0.0.x，45 下载量），生产稳定性存疑，需自行验证

### 3.2 自集成 tflite_flutter（备选）

- `tflite_flutter` 0.12.1（TensorFlow 官方，140 points，73.9k 下载），成熟稳定
- u2netp.tflite 约 4.5MB，可直接打进 assets，无首次下载
- 但要自己写：图片 resize 到 320×320 → 归一化 → 推理 → mask 反归一化 →
  按原图尺寸上采样 → 边缘羽化 → alpha 合成。工作量约 2-3 天
- 质量与 2a 同源（都是 U2Net），不会更好；优势只是可控、无联网依赖

### 3.3 推荐路径（如果做路线 2）

**先做 2a 的 PoC 验证，不要直接上生产：**
1. 加 `flutter_bg_remover` 依赖，Web 模式条件跳过
2. 在「添加自行车」页加一个可选的「一键去背」按钮（非强制，用户主动点）
3. 用本次 4 张 VCG 图实测：辐条/链条边缘质量、推理耗时、首次下载体验
4. 若质量可接受 → 接进 `image_lift.dart` 的提亮链路，形成「抠图→提亮→组件图」全自动
5. 若质量不可接受 → 维持路线 1，不强行端侧化

## 四、与现有架构的结合点

- 提亮已落地：`lib/image_lift.dart`（`computeLiftGamma` / `averageLumaOfOpaque` / `applyGammaLut`），
  纯函数可单测，与 `tools/prepare_bike_art.py` 算法一致
- 组件渲染：`lib/widget_helper.dart` 渲染前先 `loadLiftedImage()`，
  用 `RawImage` 同步绘制（离屏渲染不等待 FutureBuilder）
- 路线 2 若实现，插入点在 `lib/screens/add_bike_screen.dart` 的 `_pickImage()`：
  选图后额外调去背，把结果路径作为 Bike.image
- 数据流不变：Bike.image → BikeStore.importImage → JSON → widget_helper → Kotlin RemoteViews

## 五、当前决策

- ✅ 路线 1 已落地，日常使用走它
- ✅ 自适应提亮已进 App，任何透明车图都能在深色组件里清晰
- ⏸ 路线 2 暂不实现，等 2a PoC 验证质量后再定
