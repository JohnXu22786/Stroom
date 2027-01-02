import 'package:uuid/uuid.dart';

import 'llm_connector_service.dart';

const zenMuxStudioBase = 'https://zenmux.ai/api/anthropic/v1';

/// Call only after native Cookie and account origin validation.
({Uri uri, Map<String, String> headers}) zenMuxStudioRequest(String cookie) {
  final token = cookie
      .split(';')
      .map((s) => s.trim())
      .where((s) => s.startsWith('ctoken='))
      .firstOrNull;
  if (token == null) throw const LlmAccountConnectorException();
  final uri = Uri.https('zenmux.ai', '/api/anthropic/v1/messages', {
    'ctoken': token.substring(7),
  });
  return (
    uri: uri,
    headers: {
      'anthropic-version': '2023-06-01',
      'Accept': 'text/event-stream',
      'chat-request-id': const Uuid().v4().replaceAll('-', ''),
      'x-zenmux-apikey-source': 'subscription',
      'x-zenmux-accept-processing': 'true, true',
    },
  );
}
