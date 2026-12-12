import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/utils/web_file_store.dart';

bool get supportsManifestFixture => true;

String _databaseName(String token) => 'stroom_tool_acceptance_$token';

Future<void> beginManifestFixture(String token) async {
  ManifestDatabase.assertUninitializedForTesting();
  WebFileStore.selectDatabaseForTesting(_databaseName(token));
}

Future<void> endManifestFixture(String token) async {
  await ManifestDatabase.closeForTesting();
  await WebFileStore.deleteDatabaseForTesting(_databaseName(token));
}
