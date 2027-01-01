import 'package:flutter/widgets.dart';

/// Scoped copy for MCP import and saved review records.
/// English is selected for English device locales; all other locales use Chinese.
class McpImportStrings {
  McpImportStrings._(this._english);

  final bool _english;

  static McpImportStrings get current {
    final language =
        WidgetsBinding.instance.platformDispatcher.locale.languageCode;
    return McpImportStrings._(language.toLowerCase() == 'en');
  }

  String get importTitle => _english ? 'Import MCP configuration' : '导入 MCP 配置';
  String get scriptStudioTitle => _english ? 'Custom scripts' : '自定义脚本';
  String get pasteHint => _english
      ? 'Paste JSON containing mcpServers. Import and review never install or run commands.'
      : '粘贴包含 mcpServers 的 JSON。导入和审核都不会安装或运行命令。';
  String get serversTitle =>
      _english ? 'Choose servers to import' : '选择要导入的服务器';
  String get cancel => _english ? 'Cancel' : '取消';
  String get continueLabel => _english ? 'Continue' : '继续';
  String get noModel => _english
      ? 'No configured chat model is available. Retry or turn off review to import directly.'
      : '没有可用的已配置聊天模型；可重试或取消勾选后直接导入。';
  String get consentTitle => _english
      ? 'Send a configuration summary for AI review?'
      : '发送配置摘要供 AI 审核？';
  String consentBody(String provider, String model, String endpoint) => _english
      ? 'The request will go to $provider / $model ($endpoint). The destination shows an opaque route fingerprint without path or query text. It sends server names, transport, command, npx package identifiers, endpoint hostname and port, and environment/header names. Values, other command arguments, URL paths and query parameters are removed. The model provider may process the summary outside this app.'
      : '审核请求将发送给 $provider / $model ($endpoint)。目的地址仅显示不透明路由指纹，不显示路径或查询文本。发送服务器名称、传输方式、命令、npx 包标识、端点主机名和端口，以及环境变量/请求头名称。变量值、其他命令参数、URL 路径和查询参数会移除。模型服务商可能在应用外处理数据。';
  String get cancelImport => _english ? 'Cancel import' : '取消导入';
  String get consentAction => _english ? 'Agree and review' : '同意并审核';
  String get reportTitle => _english ? 'AI review report' : 'AI 审核建议';
  String get reportLimit => _english
      ? 'This advisory covers only the visible configuration summary. Source code and transitive dependencies were not inspected; it does not establish safety or trust.'
      : '此建议仅覆盖可见配置摘要；未检查源代码或传递依赖，也不代表安全或可信。';
  String get backToEdit => _english ? 'Back to edit' : '返回修改';
  String get importDisabled => _english ? 'Import (keep disabled)' : '导入（保持禁用）';
  String get reviewFailedTitle => _english ? 'Review did not finish' : '审核未完成';
  String get reviewFailedBody => _english
      ? 'You can retry or explicitly skip AI review and import. Skipping will not send another review request.'
      : '可以重试，或明确跳过审核后导入。跳过不会发送审核请求。';
  String get retry => _english ? 'Retry' : '重试';
  String get skipReviewImport =>
      _english ? 'Skip review and import' : '跳过审核并导入';
  String get importAction => _english ? 'Import' : '导入';
  String get saving => _english ? 'Saving…' : '保存中…';
  String get reviewing => _english ? 'Reviewing…' : '审核中…';
  String get reviewCheckbox =>
      _english ? 'AI review (on by default)' : '使用 AI 审核（默认开启）';
  String get reviewSkipHint => _english
      ? 'Turn off to import directly without calling the model.'
      : '取消勾选可直接导入，不调用模型。';
  String get previewTitle => _english ? 'Import preview' : '导入预览';
  String get purposeLabel => _english ? 'Purpose in this config' : '配置中提供的用途';
  String get purposeMissing => _english
      ? 'No purpose is included in this config. Stroom will not guess.'
      : '配置中没有提供用途说明；Stroom 不会猜测。';
  String get remoteHttpTransport => _english
      ? 'Detected remote HTTP transport from the URL.'
      : '已根据 URL 识别为远程 HTTP 传输。';
  String get remoteHttpAvailability => _english
      ? 'Remote HTTP is supported here. The endpoint must be reachable.'
      : '当前平台支持远程 HTTP；仍需确保端点可访问。';
  String get localStdioTransport => _english
      ? 'Detected local command transport (stdio).'
      : '已识别为本地命令传输（stdio）。';
  String get localStdioAvailable => _english
      ? 'Local commands are supported on this platform. The command must be installed and compatible.'
      : '当前平台支持本地命令；需要已安装且兼容的命令。';
  String get mobileStdioAvailable => _english
      ? 'Node Mobile is enabled in this build. Only Node.js entry scripts and installed npx packages are supported.'
      : '此版本已启用 Node Mobile；仅支持 Node.js 入口脚本和已安装的 npx 包。';
  String get stdioUnavailable => _english
      ? 'Local stdio is not supported in this app build. Use a remote URL if available.'
      : '此应用版本不支持本地 stdio；如有远程 URL，请改用远程服务。';
  String get setupHintsTitle => _english ? 'Check before enabling' : '启用前请检查';
  String missingField(String name) => _english
      ? '$name is empty or a placeholder. Add its value to the pasted JSON before importing.'
      : '$name 为空或仍是占位符；请在导入前将真实值写入粘贴的 JSON。';
  String missingArgument(int position) => _english
      ? 'Argument $position is empty or a placeholder. Replace it in the pasted JSON before importing.'
      : '第 $position 个参数为空或仍是占位符；请在导入前修改粘贴的 JSON。';
  String get missingNpxPackage => _english
      ? 'Add the npm package name after npx before installing.'
      : '请在 npx 后添加 npm 包名后再安装。';
  String get noArgumentsNotice => _english
      ? 'No command arguments are listed. Check the server instructions for any required arguments.'
      : '配置中没有命令参数；请查看服务器说明，确认是否需要参数。';
  String get toolInputNotice => _english
      ? 'This config does not include tool input requirements. Required tool fields appear after connecting to a server that provides tools.'
      : '此配置不包含工具输入要求；连接到提供工具的服务器后，才会显示工具必填项。';
  String get reviewModel => _english ? 'Review model' : '审核模型';
  String get modelChanged => _english
      ? 'The review model configuration changed. Select it again and retry.'
      : '审核模型配置已更改，请重新选择后再试。';
  String get reviewUnavailable => _english ? 'Review unavailable.' : '审核不可用：';
  String get invalidJson => _english
      ? 'Invalid MCP configuration. Check the JSON and server fields.'
      : 'MCP 配置无效，请检查 JSON 和服务器字段。';
  String get saveFailed =>
      _english ? 'Could not save imported configuration.' : '无法保存导入配置。';
  String get recordTitle => _english ? 'Import review record' : '导入审核记录';
  String get recordTitleGeneric => _english ? 'Import record' : '导入记录';
  String get recordReviewed => _english ? 'AI reviewed' : 'AI 已审核';
  String get recordSkipped => _english ? 'AI review skipped' : '跳过 AI 审核';
  String get recordInvalidated => _english
      ? 'Previous review is invalid after editing this configuration.'
      : '此前审核已失效，配置编辑后未重新审核';
  String get timeLabel => _english ? 'Time' : '时间';
  String get invalidatedTimeLabel => _english ? 'Invalidated' : '失效时间';
  String get modelLabel => _english ? 'Model' : '模型';
  String get close => _english ? 'Close' : '关闭';
  String get cardReviewed => _english ? 'Import review: reviewed' : '导入审核：已审核';
  String get cardSkipped => _english ? 'Import review: skipped' : '导入审核：已跳过';
  String get cardInvalidated =>
      _english ? 'Import review: invalidated' : '导入审核：已失效';
  String get recordTooltip =>
      _english ? 'View import review record' : '查看导入审核记录';

  String recordStatus(String? status) => switch (status) {
        'reviewed' => recordReviewed,
        'invalidated' => recordInvalidated,
        _ => recordSkipped,
      };

  String cardStatus(String? status) => switch (status) {
        'reviewed' => cardReviewed,
        'invalidated' => cardInvalidated,
        _ => cardSkipped,
      };

  String cardLabel(String? status, String? timestamp) =>
      '${cardStatus(status)} · ${timestamp ?? ''}';

  String modelProvenance(String provider, String model) =>
      _english ? 'Model: $provider / $model' : '模型：$provider / $model';
}
