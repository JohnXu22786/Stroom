/// Website aliases only. The caller must supply verified session capabilities.
enum CodexWebFamily { luna, sol }

({String model, String effort}) codexWebModel(
  String id, {
  required CodexWebFamily family,
  required bool pro,
  required Set<String> grantedAliases,
  String? effort,
}) {
  final alias = id.replaceFirst(RegExp(r'^chatgpt-web-codex/'), '');
  final (target, level) = switch (alias) {
    'luna' => (CodexWebFamily.luna, 'low'),
    'think' => (CodexWebFamily.luna, 'medium'),
    'instant' => (CodexWebFamily.sol, 'low'),
    'medium' => (CodexWebFamily.sol, 'medium'),
    'high' => (CodexWebFamily.sol, 'high'),
    'extra-high' => (CodexWebFamily.sol, 'xhigh'),
    'pro' => (CodexWebFamily.sol, 'max'),
    _ => throw const FormatException('Unknown website model'),
  };
  if (!grantedAliases.contains(alias) ||
      family != target ||
      (!pro && (alias == 'extra-high' || alias == 'pro'))) {
    throw StateError('Unavailable website model');
  }
  if (effort != null && (effort == 'ultra' ? 'max' : effort) != level) {
    throw const FormatException('Incompatible reasoning effort');
  }
  return (model: 'gpt-5.6-${target.name}', effort: level);
}
