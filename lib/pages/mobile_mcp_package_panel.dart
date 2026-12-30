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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(title: '本地 npm 包'),
        if (package == null)
          const Text(
              '暂不支持此命令。请使用 npx [-y] 包名[@版本] [参数]，仅支持 npm 仓库中的小写包名，版本请用 latest 或确切版本号（如 1.2.3）。')
        else ...[
          Text(package, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          const Text(
              '移动端本地 Node.js 运行时按需启动。部分依赖可能不兼容；安装不会启用配置组，请在安装后手动开启。更新遵循指定版本，同名包由多个配置共用。'),
          const SizedBox(height: 8),
          _PackageActions(
              key: ValueKey(package), spec: package, manage: manage),
        ],
      ],
    );
  }
}

class _PackageActions extends StatefulWidget {
  const _PackageActions({super.key, required this.spec, required this.manage});
  final String spec;
  final Future<MobilePackageStatus> Function(String, String) manage;

  @override
  State<_PackageActions> createState() => _PackageActionsState();
}

class _PackageActionsState extends State<_PackageActions>
    with AutomaticKeepAliveClientMixin {
  String? _busy;
  bool _inUse = false;
  MobilePackageStatus? _status;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _run('status', '读取');
  }

  Future<void> _run(String action, String label) async {
    if (_busy != null) return;
    setState(() => _busy = label);
    MobilePackageStatus? result;
    try {
      result = await widget.manage(action, widget.spec);
    } on PlatformException catch (error) {
      _inUse = error.message == 'MCP_PACKAGE_IN_USE';
    } catch (_) {
      _inUse = false;
      // Broker errors can contain local paths or private registry details.
    }
    if (!mounted) return;
    setState(() {
      _status = result;
      _busy = null;
    });
  }

  Future<void> _confirm(String action, String label) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text('确认$label？'),
        content: Text(
            '${widget.spec}\n\n${action == 'remove' ? '卸载后，使用此包的配置将无法启动。' : '将从 npm 下载包及其依赖。启用后会在本机运行第三方代码，请确认来源可信。'}'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('确认')),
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
        Text('正在$_busy…'),
        const LinearProgressIndicator(),
      ]);
    }
    if (status == null) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
            _inUse
                ? '此包正在使用中。请先停用使用它的配置组，再重试。'
                : '无法确认包状态。请检查网络和本地 Node.js 环境，重试将重新读取状态。',
            style: TextStyle(color: Theme.of(context).colorScheme.error)),
        TextButton(
            onPressed: () => _run('status', '读取'), child: const Text('重试')),
      ]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (status.version == null)
          const Text('未安装')
        else
          Text('已安装 ${status.version} · 占用 ${formatFileSize(status.bytes)}'),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (status.version == null)
            FilledButton(
                onPressed: () => _confirm('install', '安装'),
                child: const Text('安装'))
          else ...[
            FilledButton(
                onPressed: () => _confirm('update', '更新'),
                child: const Text('更新')),
            OutlinedButton(
                onPressed: () => _confirm('remove', '卸载'),
                child: const Text('卸载')),
          ],
        ]),
      ],
    );
  }
}
