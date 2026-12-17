class LlmConnectorRequestCancelled implements Exception {
  const LlmConnectorRequestCancelled();

  @override
  String toString() => 'LLM connector request was cancelled.';
}
