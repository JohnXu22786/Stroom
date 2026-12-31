import 'dart:async';
import 'dart:convert';

import '../../models/mcp.dart';
import '../../providers/provider_config.dart';
import '../../services/mcp_client.dart';

const flowMcpInputPlaceholder = r'$flow_input';

/// Parses a JSON object and substitutes the input only where a string value
/// is exactly `$flow_input`. This deliberately has no expression language.
Map<String, dynamic> parseFlowMcpArguments(String source, String input) {
  final decoded = jsonDecode(source);
  if (decoded is! Map) {
    throw const FormatException('MCP arguments must be a JSON object.');
  }
  dynamic substitute(dynamic value) {
    if (value == flowMcpInputPlaceholder) return input;
    if (value is List) return value.map(substitute).toList();
    if (value is Map) {
      return value
          .map((key, value) => MapEntry(key.toString(), substitute(value)));
    }
    return value;
  }

  return Map<String, dynamic>.from(substitute(decoded) as Map);
}

abstract interface class FlowMcpClient {
  Future<bool> connect();
  Future<List<McpTool>> discoverTools();
  Future<String> callTool(
    String name,
    Map<String, dynamic> arguments, {
    void Function(String requestId)? onRequestStarted,
  });
  Future<void> cancelRequest(String requestId);
  void dispose();
}

class _OwnedMcpClient implements FlowMcpClient {
  _OwnedMcpClient(McpServerConfig config) : _client = McpClient(config: config);
  final McpClient _client;
  @override
  Future<bool> connect() => _client.connect();
  @override
  Future<List<McpTool>> discoverTools() => _client.discoverTools();
  @override
  Future<String> callTool(
    String name,
    Map<String, dynamic> arguments, {
    void Function(String requestId)? onRequestStarted,
  }) =>
      _client.callTool(name, arguments, onRequestStarted: onRequestStarted);
  @override
  Future<void> cancelRequest(String requestId) =>
      _client.cancelRequest(requestId, reason: 'Task flow stopped.');
  @override
  void dispose() => _client.dispose();
}

typedef FlowMcpClientFactory = FlowMcpClient Function(McpServerConfig config);

/// Resolves a fresh enabled configuration for each call and owns its short
/// lived client, so cancellation cannot affect a chat session's MCP client.
class FlowMcpToolService {
  FlowMcpToolService({FlowMcpClientFactory? clientFactory})
      : _clientFactory = clientFactory ?? _OwnedMcpClient.new;

  final FlowMcpClientFactory _clientFactory;

  static McpServerConfig? resolveEnabledConfig(
    ProviderEntriesState providers,
    String configId,
  ) {
    final entry = providers.entries
        .where((candidate) => candidate.type == 'mcp')
        .firstOrNull;
    if (entry == null || !entry.enabled) {
      return null;
    }
    final config =
        entry.configs.where((item) => item.id == configId).firstOrNull;
    if (config == null ||
        !isMcpProviderConfigEnabled(config, providers.mcpGroups)) {
      return null;
    }
    final typeConfig =
        config.models.isNotEmpty ? config.models.first.typeConfig : null;
    return McpServerConfig.fromProviderConfig(
      providerName: config.providerName,
      typeConfig: typeConfig,
    );
  }

  Future<String> call({
    required ProviderEntriesState providers,
    required String configId,
    required String toolName,
    required String input,
    required String argumentsJson,
    required Duration timeout,
    required void Function(void Function()? cancel) onCancelChanged,
  }) async {
    final config = resolveEnabledConfig(providers, configId);
    if (config == null) {
      throw StateError(
          'The selected MCP configuration is disabled, deleted, or invalid.');
    }
    if (toolName.trim().isEmpty) {
      throw const FormatException('MCP tool name is required.');
    }
    final arguments = parseFlowMcpArguments(argumentsJson, input);
    final client = _clientFactory(config);
    var cancelled = false;
    String? activeRequestId;
    Future<void>? cancellationCleanup;
    Future<void> cancelOwnedClient() async {
      cancelled = true;
      final requestId = activeRequestId;
      if (requestId == null) {
        client.dispose();
      } else {
        try {
          await client.cancelRequest(requestId);
        } catch (_) {
          // Client disposal still aborts the owned local transport.
        } finally {
          client.dispose();
        }
      }
    }

    void requestCancellation() {
      cancellationCleanup ??= cancelOwnedClient();
    }

    onCancelChanged(requestCancellation);
    try {
      final result = await (() async {
        if (!await client.connect()) {
          throw StateError('MCP server "${config.name}" could not connect.');
        }
        final tools = await client.discoverTools();
        if (!tools.any((tool) => tool.name == toolName)) {
          throw StateError(
              'MCP tool "$toolName" is not available on "${config.name}".');
        }
        final output = await client.callTool(
          toolName,
          arguments,
          onRequestStarted: (requestId) => activeRequestId = requestId,
        );
        if (cancelled) throw const FlowMcpCancelledException();
        if (output.startsWith('Error:')) throw StateError(output);
        return output;
      })()
          .timeout(timeout);
      if (cancelled) throw const FlowMcpCancelledException();
      return result;
    } on TimeoutException {
      final wasCancelled = cancelled;
      requestCancellation();
      await cancellationCleanup;
      if (wasCancelled) throw const FlowMcpCancelledException();
      throw TimeoutException('MCP tool "$toolName" timed out.');
    } catch (_) {
      if (cancelled) throw const FlowMcpCancelledException();
      rethrow;
    } finally {
      onCancelChanged(null);
      if (cancellationCleanup == null) client.dispose();
      await cancellationCleanup;
    }
  }
}

class FlowMcpCancelledException implements Exception {
  const FlowMcpCancelledException();
}
