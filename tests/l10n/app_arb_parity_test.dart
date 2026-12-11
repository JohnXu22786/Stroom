import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';

void main() {
  test(
    'every locale includes the chat search and member count ARB entries',
    () {
      final requiredKeys = {
        'chatSearchAllMode',
        'chatSearchCurrentMode',
        'chatSearchError',
        'chatSearchRetry',
        '@llmGroupMemberCount',
      };
      final arbFiles = Directory('lib/l10n')
          .listSync()
          .whereType<File>()
          .where((file) => file.path.endsWith('.arb'));

      for (final file in arbFiles) {
        final arb = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
        expect(
          arb.keys,
          containsAll(requiredKeys),
          reason: '${file.path} is missing localization entries',
        );
        final memberCountMetadata =
            arb['@llmGroupMemberCount'] as Map<String, dynamic>;
        final placeholders =
            memberCountMetadata['placeholders'] as Map<String, dynamic>;
        final countPlaceholder = placeholders['count'] as Map<String, dynamic>;
        expect(
          countPlaceholder['type'],
          'int',
          reason: '${file.path} must declare the count placeholder as int',
        );

        final localeName = file.uri.pathSegments.last
            .replaceFirst('app_', '')
            .replaceFirst('.arb', '');
        final localeParts = localeName.split('_');
        final localizations = lookupAppLocalizations(
          Locale(
            localeParts.first,
            localeParts.length > 1 ? localeParts[1] : null,
          ),
        );
        expect(
          localizations.chatSearchCurrentMode,
          arb['chatSearchCurrentMode'],
        );
        expect(localizations.chatSearchAllMode, arb['chatSearchAllMode']);
        expect(localizations.chatSearchError, arb['chatSearchError']);
        expect(localizations.chatSearchRetry, arb['chatSearchRetry']);
      }
    },
  );
}
