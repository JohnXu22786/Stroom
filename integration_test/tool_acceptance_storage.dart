import 'tool_acceptance_storage_stub.dart'
    if (dart.library.io) 'tool_acceptance_storage_native.dart'
    if (dart.library.js_interop) 'tool_acceptance_storage_web.dart'
    as fixture;

bool get supportsManifestFixture => fixture.supportsManifestFixture;
Future<void> beginManifestFixture(String token) =>
    fixture.beginManifestFixture(token);
Future<void> endManifestFixture(String token) =>
    fixture.endManifestFixture(token);
