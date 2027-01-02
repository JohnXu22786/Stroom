# Stroom

**面向在校学生的 AI 学习工作台：整理学习资料、理解内容、制作复习材料，并把常用任务串成流程。**

Stroom 正在持续开发中。核心功能和使用流程还在完善，界面与功能范围可能随版本变化。本文介绍当前版本已提供的功能方向和下载方式。

## 用 Stroom 做什么

学习时，资料可能来自讲义图片、网页、文档、语音和视频。Stroom 把 AI 对话、资料处理、复习工具和任务流放在同一个应用里，帮助你从收集资料继续到理解和复习。

例如，你可以从一张讲义图片开始，用 OCR 提取文字，再在 AI 对话中围绕内容提问，并把重点整理成 Anki 闪卡。每个步骤也可以单独使用。

## 当前功能

- **AI 对话**：配置模型服务，与 AI 讨论问题和学习资料。
- **资料整理**：管理应用内文件和媒体，下载网页资源；OCR 可从图片中提取文字。
- **语音与媒体工具**：语音识别、语音合成和音频分离。
- **复习与表达**：制作 Anki 闪卡，使用数学绘图和图表工具辅助理解、表达想法。
- **任务流**：把受支持的功能块组成可复用的流程，并查看任务执行记录。

部分功能需要先配置相应的模型服务或参数。OCR 的设置、使用说明和已知限制见 [OCR 使用指南](docs/ocr-guide.md)。

## 下载 Stroom v0.5.0

前往 [v0.5.0 Release 页面](https://github.com/JohnXu22786/Stroom/releases/tag/v0.5.0) 下载对应平台的文件：

| 平台 | Release 产物 |
| --- | --- |
| Windows x64 | 安装程序 |
| macOS Apple Silicon (arm64) | ZIP |
| macOS Intel (x64) | ZIP |
| Linux x64 | ZIP |
| Web | Web 构建 ZIP |
| Android | APK |
| iOS | 未签名 IPA，需要自行完成签名后安装 |

## 开始使用

1. 从 Release 页面下载适合你设备的版本。
2. 首次使用 AI 对话或依赖模型的功能前，在设置中配置模型服务和模型。
3. 从对话、OCR、Anki 或任务流等功能开始，按自己的学习方式组合使用。

### 聊天中的离线科学绘图

当前源码版本将 SMILES、TikZ、chemfig、pgfplots 等绘图库随应用打包。绘图时无需联网或打开外部浏览器。普通公式和 Mermaid 使用 Flutter 原生组件。复杂绘图在应用内使用 WebAssembly、测量 SVG 并生成图片。

AI 流式回复中出现 SMILES、TikZ、chemfig、pgfplots 代码块时，应用会预热对应引擎。普通数学公式、简单化学方程式和单位沿用轻量的原生排版。LaTeX 中出现绘图命令才会预热编译器。预热只传递引擎类型，代码块结束后才提交完整源码。

普通会话优先复用已生成的图片。内存最多保留 32 项、约 16 MiB 图像数据。应用缓存目录或 Web 的 IndexedDB 最多保留 2,048 项、约 100 MiB 数据，按最近使用时间淘汰。不同会话、语言、源码、主题和渲染版本分别缓存。图片可能含有原文信息，缓存不参与聊天备份。临时会话不保存这些结果，切换到临时模式、删除会话或清空聊天记录时会清理对应缓存。系统回收空间或禁用存储后，应用会重新绘制。

- **Linux x64** 随包提供 QuickJS 和预编译的 TeX 引擎（WAMR AOT）。独立进程使用 librsvg 和 Cairo 生成图片，无需 WebKitGTK。请解压整个 ZIP，保留 `lib/stroom_science` 的执行权限和 `lib/science/`、`data/` 目录。Debian 和 Ubuntu 缺少运行库时可安装 `librsvg2-2`（2.46 或以上）和 `libseccomp2`。从源码构建另需 Python 3、`librsvg2-dev`、`libseccomp-dev` 和 `zlib1g-dev`，首次构建时 CMake 会联网下载并校验 QuickJS、WAMR 和编译器。Linux AArch64 也可从源码构建；交叉构建需要 AArch64 Linux CMake toolchain 和目标依赖。原生 ARM64 构建需要将 `SCIENCE_WAMRC` 指向可在构建主机上运行的 WAMR 2.4.4 编译器。AArch64 源码支持不表示当前 Release ZIP 提供 ARM64 版本。
- **Windows x64** 使用 Windows 11 和大多数 Windows 10 设备自带的 WebView2 Runtime。缺少此组件时，可以提前准备微软的 [x64 独立离线安装包](https://go.microsoft.com/fwlink/?linkid=2124701)。
- **Android** 使用系统 WebView，请确保该组件已启用并保持更新。**iOS 和 macOS** 使用系统 WKWebView。
- **Web** 使用当前页面的引擎。自托管时请完整部署 Web 构建目录，保留 `assets/assets/vendor/science/`。页面首次打开时会从同源预取约 6 MB 的绘图资源，使用时才执行对应脚本。加载完成后，即使断网也能在当前页面创建图表。

## 项目状态

Stroom 仍在开发中。现有功能可以体验，但完整的学生学习工作流尚未全部完成；功能、稳定性和操作方式会继续迭代。使用前请查看对应版本的 [Release 说明](https://github.com/JohnXu22786/Stroom/releases)，问题和建议可以提交到 [GitHub Issues](https://github.com/JohnXu22786/Stroom/issues)。
