/// One ChatViewQuery reply (OmniRoute d1ba822, poe-web.ts).
/// GraphQL can return partial text alongside errors.
String poeWebText(Object? response, {required String completedState}) {
  if (response
      case {
        'data': {'chatWithBot': {'text': String text, 'state': String state}},
      }
      when completedState.trim().isNotEmpty && state == completedState) {
    final errors = response['errors'];
    if ((errors == null || errors is List && errors.isEmpty) &&
        response['error'] == null &&
        text.trim().isNotEmpty) {
      return text;
    }
  }
  throw StateError('Invalid Poe website response');
}
