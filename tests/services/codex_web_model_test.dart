import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/codex_web_model.dart';

void main() {
  for (final (alias, family, level) in const [
    ('luna', 'luna', 'low'),
    ('think', 'luna', 'medium'),
    ('instant', 'sol', 'low'),
    ('medium', 'sol', 'medium'),
    ('high', 'sol', 'high'),
    ('extra-high', 'sol', 'xhigh'),
    ('pro', 'sol', 'max'),
  ]) {
    test('website model $alias validates family and effort', () {
      final selected = CodexWebFamily.values.byName(family);
      final premium = alias == 'extra-high' || alias == 'pro';
      final route = codexWebModel(
        'chatgpt-web-codex/$alias',
        family: selected,
        pro: premium,
        grantedAliases: {alias},
        effort: alias == 'pro' ? 'ultra' : level,
      );
      expect(route, (model: 'gpt-5.6-$family', effort: level));
      expect(
        () => codexWebModel(
          alias,
          family: selected,
          pro: true,
          grantedAliases: {},
        ),
        throwsStateError,
      );
      expect(
        () => codexWebModel(
          alias,
          family: CodexWebFamily.values.firstWhere((f) => f != selected),
          pro: true,
          grantedAliases: {alias},
        ),
        throwsStateError,
      );
      expect(
        () => codexWebModel(
          alias,
          family: selected,
          pro: true,
          grantedAliases: {alias},
          effort: level == 'low' ? 'high' : 'low',
        ),
        throwsFormatException,
      );
      if (premium)
        expect(
          () => codexWebModel(
            alias,
            family: selected,
            pro: false,
            grantedAliases: {alias},
          ),
          throwsStateError,
        );
    });
  }
  test('reject unrelated namespaces', () {
    expect(
      () => codexWebModel(
        'codex/high',
        family: CodexWebFamily.sol,
        pro: true,
        grantedAliases: {'high'},
      ),
      throwsFormatException,
    );
  });
}
