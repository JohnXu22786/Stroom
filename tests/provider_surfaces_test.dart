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
}

void _noop() {}
