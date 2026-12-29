import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/pages/attachment_health_page.dart';
import 'package:stroom/widgets/message_attachment_preview.dart';

class _UiConversationsNotifier extends ConversationsNotifier {
  _UiConversationsNotifier(super.ref);

  @override
  Future<void> recoverAttachments() async {}
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets(
        'missing draft and relink actions fit narrow $brightness layouts',
        (tester) async {
      tester.view.physicalSize = const Size(320, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final file = Attachment(
          fileName: 'scan.png',
          mimeType: 'image/png',
          fileType: 'image',
          hash: 'abc',
          storagePath: '',
          fileSize: 100,
          missingOriginal: true);
      await tester.pumpWidget(ProviderScope(
          overrides: [
            conversationsProvider.overrideWith(
              (ref) => _UiConversationsNotifier(ref),
            ),
          ],
          child: MaterialApp(
            theme: ThemeData(brightness: brightness),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(1.5)),
                child: child!),
            home: Scaffold(
                body: SizedBox(
                    height: 120,
                    child:
                        ListView(scrollDirection: Axis.horizontal, children: [
                      MessageAttachmentPreview(
                          attachment: file,
                          onTap: () => fail('missing file opened'))
                    ]))),
          )));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(MessageAttachmentPreview)),
      );
      final conversations = container.read(conversationsProvider.notifier);
      await conversations.ready;
      conversations.state = [
        Conversation(id: 'a', title: 'Notes', draftAttachments: [file]),
      ];
      await tester.tap(find.byType(OutlinedButton));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(AttachmentHealthPage), findsOneWidget);
      expect(find.textContaining('Draft'), findsOneWidget);
      expect(find.text('Find local copy'), findsOneWidget);
      expect(find.text('Relink file'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
