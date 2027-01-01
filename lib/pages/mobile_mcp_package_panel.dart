import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/mobile_mcp_packages.dart';
import '../utils/format_file_size.dart';
import 'mcp_server_config_shared.dart';

class MobileMcpPackagePanel extends StatelessWidget {
  const MobileMcpPackagePanel({
    super.key,
    required this.spec,
    this.manage = manageMobilePackage,
  });

  final String? spec;
  final Future<MobilePackageStatus> Function(String, String) manage;

  @override
  Widget build(BuildContext context) {
    final package = spec;
    final english = Localizations.localeOf(context).languageCode == 'en';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: english ? 'Local npm package' : '本地 npm 包'),
        if (package == null)
          Text(english
              ? 'Package controls are available for supported npx package commands. Check the command and package name; use latest or an exact version such as 1.2.3.'
              : '当前命令无法识别为可管理的 npm 包。请检查 npx 命令和包名；版本请使用 latest 或确切版本号（如 1.2.3）。')
        else ...[
          Text(package, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          Text(english
              ? 'The local Node.js runtime starts when needed. Some packages or dependencies may not support this device. Installing does not enable the MCP group; enable it after installation. Matching package specs share one install.'
              : '本地 Node.js 运行时会按需启动。部分包或依赖可能不支持此设备。安装不会启用 MCP 配置组，请在安装后手动开启。相同包规格会共用一次安装。'),
          const SizedBox(height: 8),
          _PackageActions(
              key: ValueKey(package),
              spec: package,
              manage: manage,
              english: english),
        ],
      ],
    );
  }
}

class _PackageActions extends StatefulWidget {
  const _PackageActions(
      {super.key,
      required this.spec,
      required this.manage,
      required this.english});
  final String spec;
  final Future<MobilePackageStatus> Function(String, String) manage;
  final bool english;

  @override
  State<_PackageActions> createState() => _PackageActionsState();
}

class _PackageActionsState extends State<_PackageActions>
    with AutomaticKeepAliveClientMixin {
  String? _busy;
  String? _failureCode;
  String? _failedAction;
  String? _failedLabel;
  MobilePackageStatus? _status;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _run('status', widget.english ? 'Checking package status' : '读取');
  }

  Future<void> _run(String action, String label) async {
    if (_busy != null) return;
    setState(() => _busy = label);
    MobilePackageStatus? result;
    try {
      result = await widget.manage(action, widget.spec);
    } on PlatformException catch (error) {
      final message = error.message;
      _failureCode = message != null && message.startsWith('MCP_PACKAGE_')
          ? message
          : error.code;
      if (action != 'status') {
        _failedAction = action;
        _failedLabel = label;
      }
    } catch (_) {
      // Broker errors can contain local paths or private registry details.
      _failureCode = 'unknown';
      if (action != 'status') {
        _failedAction = action;
        _failedLabel = label;
      }
    }
    if (!mounted) return;
    setState(() {
      _status = result;
      if (result != null) {
        _failureCode = null;
        _failedAction = null;
        _failedLabel = null;
      }
      _busy = null;
    });
  }

  Future<void> _confirm(String action, String label) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(widget.english ? 'Confirm $label?' : '确认$label？'),
        content: Text(
            '${widget.spec}\n\n${widget.english ? (action == 'remove' ? 'Configurations using this package will not start after removal.' : 'This downloads the package and its dependencies from npm. Enabling it runs third-party code on this device; check that you trust the source.') : (action == 'remove' ? '卸载后，使用此包的配置将无法启动。' : '将从 npm 下载包及其依赖。启用后会在本机运行第三方代码，请确认来源可信。')}'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(widget.english ? 'Cancel' : '取消')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(widget.english ? 'Confirm' : '确认')),
        ],
      ),
    );
    if (mounted && confirmed == true) await _run(action, label);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final status = _status;
    if (_busy != null) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(widget.english ? 'Working: $_busy…' : '正在$_busy…'),
        const LinearProgressIndicator(),
      ]);
    }
    if (status == null) {
      final error = switch (_failureCode) {
        'MCP_PACKAGE_IN_USE' => widget.english
            ? 'This package is in use. Disable the MCP group that uses it, then retry.'
            : '此包正在使用中。请先停用使用它的 MCP 配置组，再重试。',
        'MCP_PACKAGE_RESOLUTION' || 'MCP_PACKAGE_BUNDLE' => widget.english
            ? 'This package or one of its dependencies may not support this device. Check package compatibility and version.'
            : '此包或其依赖可能不支持当前设备。请检查包的平台兼容性和版本。',
        'MCP_PACKAGE_NETWORK' ||
        'MCP_PACKAGE_DNS' ||
        'MCP_PACKAGE_TIMEOUT' ||
        'MCP_PACKAGE_TLS' ||
        'MCP_PACKAGE_FETCH' =>
          widget.english
              ? 'Could not reach npm. Check your connection and retry.'
              : '无法连接 npm。请检查网络后重试。',
        'MCP_PACKAGE_RATE_LIMIT' => widget.english
            ? 'npm is limiting requests. Wait a little, then retry.'
            : 'npm 请求过于频繁，请稍后重试。',
        'MCP_PACKAGE_HTTP' => widget.english
            ? 'npm rejected the request. Check the package name and access, then retry.'
            : 'npm 拒绝了请求。请检查包名和访问权限后重试。',
        'MCP_PACKAGE_STORAGE' => widget.english
            ? 'The device could not write package files. Check available storage and permissions.'
            : '设备无法写入包文件。请检查可用空间和权限。',
        _ => widget.english
            ? 'Package status is unavailable. Check the connection and local Node.js runtime, then retry.'
            : '无法确认包状态。请检查网络和本地 Node.js 环境后重试。',
      };
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(error,
            style: TextStyle(color: Theme.of(context).colorScheme.error)),
        TextButton(
            onPressed: () => _run(
                'status', widget.english ? 'Checking package status' : '读取'),
            child: Text(_failedAction == null
                ? (widget.english ? 'Retry' : '重试')
                : (widget.english ? 'Check status' : '重新检查状态'))),
        if (_failedAction != null)
          FilledButton.tonal(
            onPressed: () => _confirm(_failedAction!, _failedLabel!),
            child: Text(widget.english
                ? 'Retry ${_failedLabel!.toLowerCase()}'
                : '重试${_failedLabel!}'),
          ),
      ]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (status.version == null)
          Text(widget.english ? 'Not installed' : '未安装')
        else
          Text(widget.english
              ? 'Installed ${status.version} · ${formatFileSize(status.bytes)}'
              : '已安装 ${status.version} · 占用 ${formatFileSize(status.bytes)}'),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (status.version == null)
            FilledButton(
                onPressed: () =>
                    _confirm('install', widget.english ? 'Install' : '安装'),
                child: Text(widget.english ? 'Install' : '安装'))
          else ...[
            FilledButton(
                onPressed: () =>
                    _confirm('update', widget.english ? 'Update' : '更新'),
                child: Text(widget.english ? 'Update' : '更新')),
            OutlinedButton(
                onPressed: () =>
                    _confirm('remove', widget.english ? 'Remove' : '卸载'),
                child: Text(widget.english ? 'Remove' : '卸载')),
          ],
        ]),
      ],
    );
  }
}
