import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/bundled_official_assistant_catalog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('bundled catalog loads every versioned official prompt offline',
      () async {
    final assistants = await loadBundledOfficialAssistantCatalog();

    expect(assistants.map((item) => item.catalogId).toSet(), {
      'stroom.homework-tutor',
      'stroom.shige-guide',
    });
    expect(assistants.every((item) => item.assistant.official), isTrue);
    expect(
        assistants.every((item) => item.assistant.prompt.isNotEmpty), isTrue);
    expect(assistants.map((item) => item.assistant.remoteVersion).toSet(),
        {'1.1.1'});
  });
}
