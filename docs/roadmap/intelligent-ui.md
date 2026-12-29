# Stroom Intelligent UI 调研与后续规划

适用分支 `v0.7-new-chat-UI`，调研基线 `efb9f2e3`。下文保留早期调研和候选方案。已接入版本见[使用指南](../skills-guide.md)。依赖 [Skill 系统与助手编辑器](skills-and-assistants.md)。Visual Math 本轮不动。旧 v0.7 的整页 Web 消息方案不适用于当前原生聊天分支。

## 当前实现

采用 MIT 许可的 `ai_sdk_openui` 与 `open_intelligent_ui_core` 4.0.0。保留 Markdown，按回答的成功加载记录识别顶层 `openui` 围栏，使用 Flutter 控件。只开放本地状态操作和显式写入草稿。此范围优先于后文的候选设计。

用 o200k_base 计数，目录中这条技能简介为 20 tokens，按需加载的完整指令为 6,065 tokens，均不含工具封装和其他技能。没有对真实模型做压缩提示词的生成质量对比，暂保留组件签名。上游 45 个样例的解析、流式分块和求值测试不代表所有组件都向宿主开放。

## 目标与已有能力

- 对标 ChatGPT 在回复中自主组合可操作界面的体验。文字、卡片、表单、测验、计算、图表与绘图可以交错出现。用户先操作滑块，后续流式内容到达时不重置它。默认样式由 Stroom Material 3 主题控制，不额外包统一外框或技术标签。
- [OpenAI 工程说明](https://openai.com/index/how-we-built-intelligent-ui/)描述了类似 MDX 的 Markdown、JSX 和 JavaScript、服务端增量编译、沙箱客户端运行时和移动端原生视图。模型经过专门训练。其私有提示词长度及协议未公开，不能将开源方案的成本和能力归给 ChatGPT。
- Stroom 的 v0.7 曾在 d376afdc、ddfb3177、527705cb 实现 html-preview 和短提示、尺寸与隔离修正。只参考隔离和测量经验。保留现分支的原生 Markdown、思考和工具时间线、直接选取源码、Mermaid、公式和 Linux AOT。普通 html 示例保持代码语义。
- 目标覆盖 Open Intelligent UI 的完整使用场景。优先 Flutter 原生布局、控件、图表和 SVG，复杂循环动画、小游戏、Canvas 等按需使用隔离 HtmlView。普通消息不初始化 WebView。

## 上游与版本边界

- [Thesys 参考实现](https://github.com/thesysdev/open-intelligent-ui/tree/068982d3135664386641faab7f2c31feebb1969f)使用 lang-core 1.1.1 和 intelligent-ui-library 0.0.1。对比 [Flutter 社区移植](https://pub.dev/packages/open_intelligent_ui/versions/4.0.0) 与 [Dart 运行时](https://pub.dev/packages/ai_sdk_openui/versions/4.0.0)。后者基于 lang-core 1.0.0 与参考提交 9df2e64。作者报告 55 个组件、59 个函数和操作均已移植，45 个示例通过解析、流式树和求值校验。该结论仅覆盖其固定版本，未证明当前上游、视觉效果或所有平台一致。详见 [Parity 和已知差异](https://github.com/codenameakshay/ai_sdk_dart/blob/main/packages/open_intelligent_ui/DESIGN.md#parity)。
- 候选组合为 ai_sdk_openui 负责增量解析、验证、状态、函数、动作；open_intelligent_ui_core 负责 Flutter 控件、表格、图表及 CustomPainter SVG。按需适配 math、maps、web。保留 Stroom 会话与输入框，不导入第二套聊天界面。检查 material_ui 主题桥、语言、RTL、字体、依赖许可证和包体。数学优先沿用当前公式渲染，社区版 flutter_math_fork 支持范围小于 KaTeX。A2UI 有官方 Flutter 适配，基础目录需要另补图表、绘图和函数，作为备选。
- 开工前重新锁定版本并对比组件名、参数顺序、可选值、函数和动作。不要把最新 TS 提示词直接交给较旧的 Dart 解释器。先用本地支持的注册表生成提示词。

## 请求、触发与成本

[聊天入口](https://github.com/thesysdev/open-intelligent-ui/blob/068982d3135664386641faab7f2c31feebb1969f/src/lib/chat-handler.ts)的直连路径每轮加入完整 system，并没有单独的 UI 分类模型。整条回答为 OpenUI Lang，普通知识问题可用 Markdown 组件，复杂问题由模型自行组合。默认聊天不靠模型调用搜图工具。Dashboard 单独使用 Query 示例工具。Gateway 发送配置，由网关构建实际提示。Flutter 示例用 intelligentUi.systemPrompt(chatPrompt)。

历史测量使用锁定的 TS 依赖调用 generateSystemPrompt，输入 src/generated/spec.json 与 src/lib/prompt-options.ts，对照 Dart 4.0.0 的 chatPrompt、dashboardPrompt()。用 js-tiktoken 对指令文本编码，不含助手自定义提示、消息封装、历史、额外工具和输出。

| 样本 | 字符 | o200k_base | cl100k_base |
|---|---:|---:|---:|
| Thesys 直连聊天 | 38121 | 10713 | 10723 |
| Dart 完整聊天 | 35338 | 10009 | 10018 |
| Dart Dashboard | 44691 | 12411 | 12414 |
| TS 去掉示例 | 32309 | 8533 | 8535 |
| TS 只保留基础协议、绑定 | 26536 | 7115 | 7107 |
| Gateway 序列化配置 | 69332 | 18238 | 17741 |

Gateway 一行不能视为模型计费。10 轮完整 Dart 指令累计输入约 10 万 Token，缓存折扣和上下文限制取决于供应商。没有证据表明压至 2000～3000 Token 仍能维持生成质量，不以此作为前提。

候选触发方式，尚未决定默认值：

1. 关闭。保持当前 Markdown，不附带目录或工具。
2. 自动。通过后续 Skill 机制提供简短能力说明，模型按需读取 UI 定义。只在当轮加载，允许额外一次往返，记录误触发、漏触发、输出截断和工具上限。不支持工具的模型允许手动指定，避免默默注入完整协议。
3. 始终启用。按助手配置每轮携带完整协议，固定可缓存前缀，展示上下文预算。不得覆盖自定义提示或让模型输出绕开工具权限。

Skill 只能负责发现和装载说明。正式接入另需明确结构化响应标记、解析器和动作宿主。仅处理已选中能力的助手回复，示例代码、引用、用户消息、思考和工具输出不得自动执行。流式未完成的结构只显示安全部分，错误时保留可复制原文和上下文。历史保存原始程序和版本，按话题、消息和组件标识隔离状态，重新生成不继承旧操作，恢复历史不重发请求。敏感输入不默认持久化。

## 平台与安全

| 平台 | 复用边界 |
|---|---|
| Android、iOS、macOS | Flutter 移植版支持 WebView。评估复用 Stroom 现有插件统一实现 HtmlView 和 YouTube，验证手势及沙箱 |
| Windows | 已注册 flutter_inappwebview_windows，可复用 WebView2 接入与可写数据目录经验。检查运行时可用性，独立隔离环境，不复用科学绘图桥 |
| Linux | 当前 6.1.5 路径未注册 Linux WebView，AOT 工作者没有 DOM。原 v0.7 用 6.2.0-beta.3 和 wpe-webkit-2.0 >= 2.40，有 CMake 和兼容头。评估按需隔离进程、随包分发、发行版及 x64/ARM64 依赖、许可证、更新与体积。要求不让用户手装浏览器，暂未验证可行性 |
| Web | sandbox iframe，不授予同源和宿主权限 |

- 社区包在 Windows/Linux 默认降级。无法隔离时显示安全替代与源码，明确标记能力缺失，不能宣称全端已支持。不要复用 html_preview_dialog.dart 的开放权限。只在输出完成且可见时启动 HTML，限制同时活跃实例、资源、消息长度和高度更新频率。离屏暂停或释放，验证长消息、异步尺寸、全屏与返回。
- 禁止任意宿主桥、文件访问、弹窗、顶层导航、静默工具操作。仅收校验来源与实例的尺寸消息。默认自包含 HTML。按配置开放资源，避免第三方获取对话、凭据和本地网络数据。上游 CSP 允许 jsDelivr、unpkg、cdnjs、esm.sh、Google Fonts 和 HTTPS 图像，须独立评估，不照搬为默认权限。
- 普通 SVG 使用受限图元和属性绑定。控件本地更新，不逐次请求模型。对外链接、复制、提交和继续对话区分显式用户动作与模型输出；发送前展示将提交的数据，防重复和跨话题操作。

## 外部服务

[图片搜索](https://github.com/thesysdev/open-intelligent-ui/blob/068982d3135664386641faab7f2c31feebb1969f/src/app/api/image-search/route.ts)由服务端查询英文 Wikipedia，再补 Wikimedia Commons，过滤并缓存。参考地图用 MapLibre、OpenFreeMap 矢量与 Esri 栅格，驾驶路线用 OSRM。Flutter 版用 flutter_map、可替换瓦片和 WikimediaImageSearch、OsrmStreetRoute，图片加载、搜索、地图和路线需设置回调。YouTube 使用 youtube-nocookie。详见 [网络默认值](https://pub.dev/packages/open_intelligent_ui/versions/4.0.0)。

Stroom 应分别控制图片加载、关键词查询、瓦片、坐标路由和嵌入访问。首次联网告知传输内容，允许关闭和更换端点。检查署名、速率、隐私、商用条款和地区可用性。失败提供文字、地点列表或静态图，模型不得假称已取得数据。

## 后续验收（不属于当前 Skill 交付）

先重放 45 个示例，再用真实模型比较普通问答、测验、旅行计划、计算器、动态 SVG、循环动画、错误和超长输入。分别记录生成成功率、额外请求、输入输出 Token、首次可见与首次可交互延迟、长历史滚动、内存回收、暗色及无障碍。组件级验证和六端运行证据分开记录。未经验证不承诺与 ChatGPT 等价。
