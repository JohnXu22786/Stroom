import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/assistant_catalog_transport.dart';

void main() {
  test('browser transport leaves address resolution to the browser', () async {
    if (!kIsWeb) return;

    await expectLater(
      lookupAssistantCatalogAddresses('raw.githubusercontent.com'),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          'Browser assistant downloads use the browser network stack.',
        ),
      ),
    );
  });
}
