import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/main.dart' show buildStartupAppRoot;
import 'package:stroom/startup/startup_app.dart';
import 'package:stroom/startup/startup_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('launch shows the startup page while setup is pending', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final initializationComplete = Completer<bool>();

    await tester.pumpWidget(buildStartupAppRoot(initializationComplete.future));

    expect(find.byType(StartupApp), findsOneWidget);
    expect(find.byType(StartupPage), findsOneWidget);
    expect(initializationComplete.isCompleted, isFalse);

    initializationComplete.complete(false);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
