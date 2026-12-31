import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/widgets/provider_surfaces/provider_surfaces.dart';

Widget _app(Widget child, {Size size = const Size(390, 844), Locale? locale}) =>
    MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: MediaQuery(
        data: MediaQueryData(size: size),
        child: Scaffold(body: child),
      ),
    );

void main() {
  testWidgets('provider group independently toggles its account rows', (
    tester,
  ) async {
    var expanded = true;
    await tester.pumpWidget(
      _app(
        StatefulBuilder(
          builder: (context, setState) {
            return ProviderGroupCard(
              name: 'Example',
              accountCount: 1,
              logo: const Icon(Icons.cloud),
              expanded: expanded,
              onToggle: () => setState(() => expanded = !expanded),
              children: const [ListTile(title: Text('Account row'))],
            );
          },
        ),
      ),
    );

    expect(find.text('Account row'), findsOneWidget);
    await tester.tap(find.text('Example'));
    await tester.pumpAndSettle();
    expect(find.text('Account row'), findsNothing);
  });

  testWidgets('form key visibility toggles while keeping its control present', (
    tester,
  ) async {
    final name = TextEditingController(text: 'Account');
    final key = TextEditingController(text: 'private-key');
    final url = TextEditingController(text: 'https://example.invalid/v1');
    addTearDown(name.dispose);
    addTearDown(key.dispose);
    addTearDown(url.dispose);

    await tester.pumpWidget(
      _app(
        ProviderFormSurface(
          nameController: name,
          apiKeyController: key,
          urlController: url,
          protocol: 'Chat',
          protocols: const ['Chat'],
          credentialIdentity: 'account-a',
          onProtocolChanged: (_) {},
        ),
      ),
    );
    expect(find.byTooltip('Show API key'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(
            find.widgetWithText(TextField, 'private-key').first,
          )
          .obscureText,
      isTrue,
    );
    await tester.tap(find.byTooltip('Show API key'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Hide API key'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(
            find.widgetWithText(TextField, 'private-key').first,
          )
          .obscureText,
      isFalse,
    );
  });

  testWidgets('form can preserve a fixed provider destination', (tester) async {
    final name = TextEditingController(text: 'Preset account');
    final key = TextEditingController();
    final url = TextEditingController(text: 'https://api.example.test/v1');
    addTearDown(name.dispose);
    addTearDown(key.dispose);
    addTearDown(url.dispose);

    await tester.pumpWidget(
      _app(
        ProviderFormSurface(
          nameController: name,
          apiKeyController: key,
          urlController: url,
          protocol: 'openai.chat_completions',
          protocols: const ['openai.chat_completions'],
          credentialIdentity: 'preset-account',
          urlReadOnly: true,
          onProtocolChanged: (_) {},
        ),
      ),
    );

    final urlField = tester.widget<TextField>(
      find.byWidgetPredicate(
        (widget) => widget is TextField && widget.controller == url,
      ),
    );
    expect(urlField.readOnly, isTrue);
    expect(url.text, 'https://api.example.test/v1');
  });

  testWidgets('account picker filters and returns the selected account', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    ProviderReusableAccount? selected;
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              selected = await showProviderAccountPicker(
                context: context,
                accounts: const [
                  ProviderReusableAccount(
                    id: 'a',
                    name: 'Alpha',
                    authSummary: 'API key',
                  ),
                  ProviderReusableAccount(
                    id: 'b',
                    name: 'Beta',
                    authSummary: 'OAuth',
                  ),
                ],
              );
            },
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Beta');
    await tester.pumpAndSettle();
    expect(find.text('Alpha'), findsNothing);
    await tester.tap(find.widgetWithText(ListTile, 'Beta'));
    await tester.pumpAndSettle();
    expect(selected?.id, 'b');
  });

  testWidgets('brand directory search narrows available providers', (
    tester,
  ) async {
    final search = TextEditingController();
    addTearDown(search.dispose);
    await tester.pumpWidget(
      _app(
        ProviderBrandDirectory(
          searchController: search,
          options: const [
            ProviderBrandOption(id: 'a', name: 'Alpha'),
            ProviderBrandOption(id: 'b', name: 'Beta'),
          ],
          onSelected: (_) {},
        ),
      ),
    );
    search.text = 'beta';
    await tester.pumpAndSettle();
    expect(find.text('Alpha'), findsNothing);
    expect(find.text('Beta'), findsOneWidget);
  });

  testWidgets('protocol selection follows account changes from the parent', (
    tester,
  ) async {
    final name = TextEditingController();
    final key = TextEditingController();
    final url = TextEditingController();
    addTearDown(name.dispose);
    addTearDown(key.dispose);
    addTearDown(url.dispose);
    var protocol = 'Chat';
    await tester.pumpWidget(
      _app(
        StatefulBuilder(
          builder: (context, setState) => Column(
            children: [
              TextButton(
                onPressed: () => setState(() => protocol = 'Responses'),
                child: const Text('Select account'),
              ),
              Expanded(
                child: ProviderFormSurface(
                  nameController: name,
                  apiKeyController: key,
                  urlController: url,
                  protocol: protocol,
                  protocols: const ['Chat', 'Responses'],
                  credentialIdentity: 'account-a',
                  onProtocolChanged: (value) =>
                      setState(() => protocol = value!),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.text('Chat'), findsOneWidget);
    await tester.tap(find.text('Select account'));
    await tester.pumpAndSettle();
    expect(find.text('Responses'), findsOneWidget);
  });

  testWidgets('switching accounts hides a previously revealed key', (
    tester,
  ) async {
    final name = TextEditingController(text: 'First account');
    final key = TextEditingController(text: 'first-secret');
    final url = TextEditingController(text: 'https://example.invalid');
    addTearDown(name.dispose);
    addTearDown(key.dispose);
    addTearDown(url.dispose);
    var identity = 'first';
    await tester.pumpWidget(
      _app(
        StatefulBuilder(
          builder: (context, setState) => Column(
            children: [
              TextButton(
                onPressed: () {
                  key.text = 'second-secret';
                  name.text = 'Second account';
                  setState(() => identity = 'second');
                },
                child: const Text('Switch account'),
              ),
              Expanded(
                child: ProviderFormSurface(
                  nameController: name,
                  apiKeyController: key,
                  urlController: url,
                  protocol: 'Chat',
                  protocols: const ['Chat'],
                  credentialIdentity: identity,
                  onProtocolChanged: (_) {},
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Show API key'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Hide API key'), findsOneWidget);
    await tester.tap(find.text('Switch account'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Show API key'), findsOneWidget);
    expect(find.byTooltip('Hide API key'), findsNothing);
  });

  testWidgets('provider reuse labels follow the selected locale', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        const ProviderAccountReuseEntry(accountCount: 2, onPressed: _noop),
        locale: const Locale('zh', 'CN'),
      ),
    );
    expect(find.text('复用已有账号'), findsOneWidget);
    expect(find.text('可用账号数：2'), findsOneWidget);
  });

  testWidgets('English account count uses the correct plural label', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        const ProviderAccountReuseEntry(accountCount: 2, onPressed: _noop),
        locale: const Locale('en', 'US'),
      ),
    );
    expect(find.text('2 available accounts'), findsOneWidget);
  });

  testWidgets('read-only key reveal stays private and can be hidden', (
    tester,
  ) async {
    final name = TextEditingController(text: 'Protected account');
    final key = TextEditingController(text: 'shared-controller-value');
    final url = TextEditingController(text: 'https://example.invalid/v1');
    addTearDown(name.dispose);
    addTearDown(key.dispose);
    addTearDown(url.dispose);
    var revealCalls = 0;

    await tester.pumpWidget(
      _app(
        ProviderFormSurface(
          nameController: name,
          apiKeyController: key,
          urlController: url,
          protocol: 'Chat',
          protocols: const ['Chat'],
          credentialIdentity: 'account-a',
          credentialReadOnly: true,
          credentialMaskSuffix: '94b8',
          onRevealCredential: () async {
            revealCalls++;
            if (revealCalls == 1) return 'ephemeral-test-credential';
            if (revealCalls == 2) return null;
            throw StateError('credential unavailable');
          },
          onProtocolChanged: (_) {},
        ),
      ),
    );

    expect(revealCalls, 0);
    expect(find.text('••••  94b8'), findsOneWidget);
    expect(find.text('shared-controller-value'), findsNothing);
    final keyField = tester.widget<TextField>(find.byType(TextField).at(1));
    expect(keyField.readOnly, isTrue);
    expect(keyField.enableInteractiveSelection, isFalse);
    expect(keyField.obscureText, isFalse);

    await tester.tap(find.byTooltip('Show API key'));
    await tester.pumpAndSettle();
    expect(revealCalls, 1);
    expect(find.text('ephemeral-test-credential'), findsOneWidget);
    expect(key.text, 'shared-controller-value');

    await tester.tap(find.byTooltip('Hide API key'));
    await tester.pumpAndSettle();
    expect(find.text('ephemeral-test-credential'), findsNothing);
    expect(find.text('••••  94b8'), findsOneWidget);
    expect(key.text, 'shared-controller-value');

    await tester.tap(find.byTooltip('Show API key'));
    await tester.pumpAndSettle();
    expect(revealCalls, 2);
    expect(find.text('ephemeral-test-credential'), findsNothing);
    expect(find.text('••••  94b8'), findsOneWidget);

    await tester.tap(find.byTooltip('Show API key'));
    await tester.pumpAndSettle();
    expect(revealCalls, 3);
    expect(find.text('ephemeral-test-credential'), findsNothing);
    expect(find.text('••••  94b8'), findsOneWidget);
    expect(key.text, 'shared-controller-value');
  });

  testWidgets('late reveal result is discarded after switching accounts', (
    tester,
  ) async {
    final name = TextEditingController(text: 'First account');
    final key = TextEditingController(text: 'unused shared value');
    final url = TextEditingController(text: 'https://example.invalid/v1');
    final pendingReveal = Completer<String?>();
    Future<String?> reveal() => pendingReveal.future;
    addTearDown(name.dispose);
    addTearDown(key.dispose);
    addTearDown(url.dispose);
    var identity = 'first';
    await tester.pumpWidget(
      _app(
        StatefulBuilder(
          builder: (context, setState) => Column(
            children: [
              TextButton(
                onPressed: () {
                  name.text = 'Second account';
                  setState(() => identity = 'second');
                },
                child: const Text('Switch selected account'),
              ),
              Expanded(
                child: ProviderFormSurface(
                  nameController: name,
                  apiKeyController: key,
                  urlController: url,
                  protocol: 'Chat',
                  protocols: const ['Chat'],
                  credentialIdentity: identity,
                  credentialReadOnly: true,
                  credentialMaskSuffix: identity == 'first' ? 'a111' : 'b222',
                  onRevealCredential: reveal,
                  onProtocolChanged: (_) {},
                ),
              ),
            ],
          ),
        ),
      ),
    );

    await tester.tap(find.byTooltip('Show API key'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.tap(find.text('Switch selected account'));
    await tester.pumpAndSettle();
    pendingReveal.complete('old-account-secret');
    await tester.pumpAndSettle();
    expect(find.text('old-account-secret'), findsNothing);
    expect(find.text('••••  b222'), findsOneWidget);
    expect(find.byTooltip('Show API key'), findsOneWidget);
  });

  testWidgets('background clears a reveal and unavailable reveal is disabled', (
    tester,
  ) async {
    final name = TextEditingController(text: 'Protected account');
    final key = TextEditingController(text: 'shared-controller-value');
    final url = TextEditingController();
    addTearDown(name.dispose);
    addTearDown(key.dispose);
    addTearDown(url.dispose);
    await tester.pumpWidget(
      _app(
        ProviderFormSurface(
          nameController: name,
          apiKeyController: key,
          urlController: url,
          protocol: 'Chat',
          protocols: const ['Chat'],
          credentialIdentity: 'account-a',
          credentialReadOnly: true,
          credentialMaskSuffix: '94b8',
          onRevealCredential: () async => 'ephemeral-test-credential',
          onProtocolChanged: (_) {},
        ),
      ),
    );
    await tester.tap(find.byTooltip('Show API key'));
    await tester.pumpAndSettle();
    expect(find.text('ephemeral-test-credential'), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(find.text('ephemeral-test-credential'), findsNothing);
    expect(find.text('••••  94b8'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    await tester.pumpWidget(
      _app(
        ProviderFormSurface(
          nameController: name,
          apiKeyController: key,
          urlController: url,
          protocol: 'Chat',
          protocols: const ['Chat'],
          credentialIdentity: 'account-b',
          credentialReadOnly: true,
          credentialMaskSuffix: 'a123',
          onProtocolChanged: (_) {},
        ),
      ),
    );
    final unavailableEye = tester.widget<IconButton>(
      find
          .ancestor(
            of: find.byTooltip('API key cannot be revealed'),
            matching: find.byType(IconButton),
          )
          .first,
    );
    expect(unavailableEye.onPressed, isNull);
  });

  testWidgets('shell add follows the selected tab', (tester) async {
    var providerAdds = 0;
    var modelAdds = 0;
    await tester.pumpWidget(
      _app(
        ProviderSurfacesShell(
          title: 'Provider management',
          providersBuilder: (_) => const Text('Provider tab content'),
          modelsBuilder: (_) => const Text('Model tab content'),
          onAdd: () => providerAdds++,
          onAddModel: () => modelAdds++,
        ),
      ),
    );
    await tester.tap(find.byTooltip('Add'));
    expect(providerAdds, 1);
    expect(modelAdds, 0);
    await tester.tap(find.text('Models'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Add'));
    expect(providerAdds, 1);
    expect(modelAdds, 1);
  });

  testWidgets('localized protocol label keeps the stable protocol code', (
    tester,
  ) async {
    final name = TextEditingController();
    final key = TextEditingController();
    final url = TextEditingController();
    addTearDown(name.dispose);
    addTearDown(key.dispose);
    addTearDown(url.dispose);
    String? selectedCode;
    await tester.pumpWidget(
      _app(
        ProviderFormSurface(
          nameController: name,
          apiKeyController: key,
          urlController: url,
          protocol: 'chat-completions',
          protocols: const ['chat-completions', 'responses'],
          protocolLabels: const {
            'chat-completions': 'Localized chat label',
            'responses': 'Localized responses label',
          },
          credentialIdentity: 'draft',
          onProtocolChanged: (value) => selectedCode = value,
        ),
      ),
    );
    await tester.tap(find.text('Localized chat label'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Localized responses label').last);
    await tester.pumpAndSettle();
    expect(selectedCode, 'responses');
  });

  testWidgets('empty form labels stay visible and URL rejects newlines', (
    tester,
  ) async {
    final name = TextEditingController();
    final key = TextEditingController();
    final url = TextEditingController();
    addTearDown(name.dispose);
    addTearDown(key.dispose);
    addTearDown(url.dispose);
    await tester.pumpWidget(
      _app(
        ProviderFormSurface(
          nameController: name,
          apiKeyController: key,
          urlController: url,
          protocol: 'Chat',
          protocols: const ['Chat'],
          credentialIdentity: 'draft',
          onProtocolChanged: (_) {},
        ),
        size: const Size(320, 640),
      ),
    );
    expect(find.text('Account name'), findsOneWidget);
    expect(find.text('e.g. My account'), findsOneWidget);
    expect(find.text('Paste an API key'), findsOneWidget);
    expect(find.text('https://api.example.com/v1'), findsOneWidget);
    final urlField = tester.widget<TextField>(find.byType(TextField).at(2));
    expect(urlField.maxLines, 2);
    expect(urlField.inputFormatters, hasLength(1));
    await tester.enterText(
      find.byType(TextField).at(2),
      'https://example.invalid/v1\nsecond-line',
    );
    await tester.pump();
    expect(url.text, 'https://example.invalid/v1second-line');
    expect(url.text.contains('\n'), isFalse);
  });

  testWidgets('16-account picker is bounded and outside tap dismisses', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final accounts = [
      for (var index = 0; index < 16; index++)
        ProviderReusableAccount(
          id: 'account-$index',
          name: 'Account $index',
          authSummary: 'API key',
        ),
    ];
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                showProviderAccountPicker(context: context, accounts: accounts),
            child: const Text('Open account picker'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open account picker'));
    await tester.pumpAndSettle();
    final sheet = find
        .ancestor(of: find.text('Account 0'), matching: find.byType(Material))
        .first;
    final sheetRect = tester.getRect(sheet);
    expect(sheetRect.height, lessThanOrEqualTo(640));
    expect(sheetRect.height, greaterThan(300));
    await tester.enterText(find.byType(TextField).last, 'Account 15');
    await tester.pumpAndSettle();
    expect(find.text('Account 0'), findsNothing);
    final filteredAccount = find.widgetWithText(ListTile, 'Account 15');
    expect(filteredAccount, findsOneWidget);
    final filteredSheet = find
        .ancestor(of: filteredAccount, matching: find.byType(Material))
        .first;
    expect(tester.getRect(filteredSheet).height, lessThan(sheetRect.height));
    await tester.enterText(find.byType(TextField).last, 'no-matches');
    await tester.pumpAndSettle();
    expect(find.text('No matching accounts found'), findsOneWidget);
    final noResults = find.text('No matching accounts found');
    final noResultsSheet = find
        .ancestor(of: noResults, matching: find.byType(Material))
        .first;
    expect(tester.getRect(noResultsSheet).height, lessThan(sheetRect.height));
    await tester.tapAt(const Offset(10, 20));
    await tester.pumpAndSettle();
    expect(find.text('Choose an account'), findsNothing);
  });
}

void _noop() {}
