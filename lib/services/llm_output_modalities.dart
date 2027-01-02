void requireTextOutput(Map body) {
  if (requestedOutputModalities(body).any((mode) => mode != 'text')) {
    throw const FormatException('Expected text output');
  }
}

Set<String> requestedOutputModalities(Map? extraParams) {
  final modalities = <String>{};
  void addFrom(Map? options) {
    if (options == null) return;
    for (final key in const {
      'modalities',
      'output_modalities',
      'outputModalities',
      'response_modalities',
      'responseModalities',
    }) {
      final value = options[key];
      final values = value is Iterable ? value : [value];
      for (final item in values) {
        if (item is String) modalities.add(item.toLowerCase());
      }
    }
    if (options['audio'] is Map) modalities.add('audio');
  }

  addFrom(extraParams);
  final generationConfig = extraParams?['generationConfig'];
  if (generationConfig is Map) addFrom(generationConfig);
  return modalities;
}
