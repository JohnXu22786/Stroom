import 'llm_oauth_flow.dart';

const graphChatPermissions = {
  'Sites.Read.All',
  'Mail.Read',
  'People.Read.All',
  'OnlineMeetingTranscript.Read.All',
  'Chat.Read',
  'ChannelMessage.Read.All',
  'ExternalItem.Read.All',
};

final _guid = RegExp(r'^[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$');

/// For a tenant-specific public client registered with a loopback redirect.
LlmOAuthAuthorizationAttempt startGraphChatAuthorization({
  required String tenantId,
  required String clientId,
  required Uri redirectUri,
}) {
  if (!_guid.hasMatch(tenantId) ||
      !_guid.hasMatch(clientId) ||
      tenantId.toLowerCase() == '9188040d-6c67-4c5b-b112-36a304b66dad') {
    throw const LlmOAuthFlowException();
  }
  return LlmOAuthAuthorizationAttempt.nativePkce(
    redirectUri: redirectUri,
    endpoint: Uri.https(
      'login.microsoftonline.com',
      '/$tenantId/oauth2/v2.0/authorize',
    ),
    clientId: clientId,
    scope: graphChatPermissions
        .map((name) => 'https://graph.microsoft.com/$name')
        .join(' '),
  );
}
