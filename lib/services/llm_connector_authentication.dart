class LlmConnectorAuthenticationRequired implements Exception {
  const LlmConnectorAuthenticationRequired();

  @override
  String toString() =>
      'The provider account needs valid API credentials or OAuth authorization.';
}
