import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/services/assistant_catalog_service.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations_en.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/l10n/app_localizations_zh.dart';
import 'package:stroom/models/built_in_assistants.dart';
import 'package:stroom/models/built_in_prompts.dart';
import 'package:stroom/models/ocr_output_template.dart';
import 'package:stroom/pages/ocr_page.dart';
import 'package:stroom/pages/assistant/built_in_prompt_selector.dart';
import 'package:stroom/providers/ocr_instructions_provider.dart';
import 'package:stroom/providers/system_assistant_provider.dart';
import 'package:stroom/task_flow/models/task_flow_templates.dart';

void main() {
  group('built-in content localization', () {
    test('Chinese TTS instruction hint is translated', () {
      expect(AppLocalizationsZhCn().ttsInstructionHint, '例如：请用愉快、兴奋的语气说话');
    });

    test('ARB resources have matching keys and valid JSON', () {
      final files = Directory('lib/l10n')
          .listSync()
          .whereType<File>()
          .map((file) => file.path)
          .where(
            (path) => path.startsWith('lib/l10n/app_') && path.endsWith('.arb'),
          )
          .toList()
        ..sort();
      final resources = files
          .map((path) => jsonDecode(File(path).readAsStringSync()) as Map)
          .toList();
      final templateKeys = resources.first.keys.toSet();

      for (final resource in resources.skip(1)) {
        expect(resource.keys.toSet(), unorderedEquals(templateKeys));
      }
      for (final resource in resources) {
        for (final value in resource.values.whereType<String>()) {
          expect(value, isNotEmpty);
        }
      }
      // Match simple ARB arguments and the outer argument in ICU plural/select forms.
      final placeholder = RegExp(r'\{([A-Za-z][A-Za-z0-9_]*)(?:\s*,|\})');
      for (final key in templateKeys.where((key) => !key.startsWith('@'))) {
        final english = placeholder
            .allMatches(resources.first[key] as String)
            .map((match) => match.group(1))
            .toSet();
        for (final resource in resources.skip(1)) {
          final localized = placeholder
              .allMatches(resource[key] as String)
              .map((match) => match.group(1))
              .toSet();
          expect(localized, english, reason: 'Placeholder mismatch for $key');
        }
      }
      final german = resources[files.indexOf('lib/l10n/app_de.arb')];
      final french = resources[files.indexOf('lib/l10n/app_fr.arb')];
      expect(german['languageNameFrench'], 'Französisch');
      expect(german['languageNameGerman'], 'Deutsch');
      expect(french['languageNameGerman'], 'Allemand');
    });

    test('English count labels use singular forms for a count of one', () {
      final strings = AppLocalizationsEnUs();

      expect(strings.taskFlowTemplateCount(1), '1 template');
      expect(strings.taskFlowTemplateCount(2), '2 templates');
      expect(strings.taskFlowBlockCount(1), '1 block');
      expect(strings.taskFlowBlockCount(2), '2 blocks');
      expect(strings.ocrConcurrencyOption(1), '1 concurrent request');
      expect(strings.ocrConcurrencyOption(2), '2 concurrent requests');
      expect(strings.ocrConcurrencyStatus(1), '1 concurrent request');
      expect(strings.ocrConcurrencyStatus(2), '2 concurrent requests');
      expect(strings.ocrSelectedImagesCount(1), '1 image selected');
      expect(strings.ocrSelectedImagesCount(2), '2 images selected');
      expect(
        strings.ocrRechooseRequiredImages(1),
        'Select all 1 image again before retrying.',
      );
      expect(
        strings.ocrRechooseRequiredImages(2),
        'Select all 2 images again before retrying.',
      );
      expect(strings.ocrImagesLoaded(1), 'Loaded 1 image');
      expect(strings.ocrImagesLoaded(2), 'Loaded 2 images');
      expect(strings.contextModelOverrideCount(1), '1 model-specific override');
      expect(
        strings.contextModelOverrideCount(2),
        '2 model-specific overrides',
      );
    });

    test(
      'built-in prompts are available in English and Simplified Chinese',
      () {
        final english = localizedBuiltInPrompts(AppLocalizationsEnUs());
        final chinese = localizedBuiltInPrompts(AppLocalizationsZhCn());

        expect(english, hasLength(builtInPrompts.length));
        expect(chinese, hasLength(builtInPrompts.length));
        expect(english.first.name, 'General Assistant');
        expect(
          english.first.prompt,
          contains('Answer the user in the language they use'),
        );
        expect(chinese.first.name, '通用助手');
        expect(chinese.first.prompt, contains('请使用用户所用的语言回答问题'));
        expect(
          english.map((prompt) => prompt.name).toSet(),
          hasLength(english.length),
        );
      },
    );

    test('system assistant prompts follow the selected app locale', () {
      final english = localizedBuiltInSystemAssistantById(
        kBuiltInTitleAssistantId,
        AppLocalizationsEnUs(),
      )!;
      final chinese = localizedBuiltInSystemAssistantById(
        kBuiltInTitleAssistantId,
        AppLocalizationsZhCn(),
      )!;

      expect(english.name, 'Title Assistant');
      expect(english.prompt, contains('You are a title generator'));
      expect(chinese.name, '标题助手');
      expect(chinese.prompt, contains('你是一个标题生成器'));

      final englishCompaction = localizedBuiltInSystemAssistantById(
        kBuiltInCompactionAssistantId,
        AppLocalizationsEnUs(),
      )!;
      final chineseCompaction = localizedBuiltInSystemAssistantById(
        kBuiltInCompactionAssistantId,
        AppLocalizationsZhCn(),
      )!;
      for (final prompt in [
        english.prompt,
        chinese.prompt,
        englishCompaction.prompt,
        chineseCompaction.prompt,
      ]) {
        expect(prompt, isNot(startsWith('\n')));
        expect(prompt, isNot(endsWith('\n')));
      }

      const customPrompt = 'User-edited prompt: keep this text';
      expect(
        resolveSystemAssistantPrompt(
          const SystemAssistantTaskConfig(prompt: customPrompt),
          defaultAssistantId: kBuiltInTitleAssistantId,
          strings: AppLocalizationsEnUs(),
        ),
        customPrompt,
      );
    });

    test('task flow templates localize labels and created drafts', () {
      final english = localizedTaskFlowTemplates(AppLocalizationsEnUs()).first;
      final chinese = localizedTaskFlowTemplates(AppLocalizationsZhCn()).first;

      expect(english.name, 'Transcribe and Summarize a Recording');
      expect(english.description, contains('speech recognition'));
      expect(english.createDraft().name, english.name);
      expect(chinese.name, '录音转写与总结');
      expect(chinese.createDraft().description, chinese.description);
    });

    test('OCR output templates localize labels and model instructions', () {
      final english = localizedOcrOutputTemplates(AppLocalizationsEnUs()).first;
      final chinese = localizedOcrOutputTemplates(AppLocalizationsZhCn()).first;

      expect(english.label, 'Plain Text');
      expect(english.content, contains('Transcribe all visible text'));
      expect(chinese.label, '纯文本模板');
      expect(chinese.content, contains('请按页面的自然阅读顺序转录'));
      expect(english.selectionValue, chinese.selectionValue);
    });

    test(
      'OCR request localizes built-in instructions but preserves user text',
      () {
        const userInstruction = OcrInstruction(content: 'Keep my OCR wording');

        expect(
          selectedOcrInstructionContent(
            [userInstruction],
            0,
            strings: AppLocalizationsEnUs(),
          ),
          userInstruction.content,
        );
        expect(
          selectedOcrInstructionContent(
            [userInstruction],
            -3,
            strings: AppLocalizationsEnUs(),
          ),
          AppLocalizationsEnUs().ocrTemplatePlainTextContent,
        );
      },
    );

    testWidgets('built-in prompt market renders English, Chinese, and German', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      Future<void> pumpMarket(Locale locale) async {
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              locale: locale,
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              home: const _PromptMarketLauncher(),
            ),
          ),
        );
        await tester.tap(find.byKey(const Key('open-market')));
        await tester.pumpAndSettle();
      }

      await pumpMarket(const Locale('en', 'US'));
      expect(find.text('Add assistant'), findsOneWidget);
      expect(find.text('Official assistants'), findsOneWidget);
      expect(find.text('Link import'), findsOneWidget);
      await tester.tap(find.byTooltip('Local templates'));
      await tester.pumpAndSettle();
      expect(find.text('General Assistant'), findsOneWidget);
      expect(
        find.text(
          'Search built-in assistants',
        ),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await pumpMarket(const Locale('zh', 'CN'));
      expect(find.text('添加助手'), findsOneWidget);
      expect(find.text('官方助手'), findsOneWidget);
      expect(find.text('链接导入'), findsOneWidget);
      await tester.tap(find.byTooltip('本地模板'));
      await tester.pumpAndSettle();
      expect(find.text('通用助手'), findsOneWidget);
      expect(find.text('搜索内置助手'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await pumpMarket(const Locale('de', 'DE'));
      expect(find.text('Assistent hinzufügen'), findsOneWidget);
      await tester.tap(find.byTooltip('Lokale Vorlagen'));
      await tester.pumpAndSettle();
      expect(find.text('Allgemeiner Assistent'), findsOneWidget);
      expect(
        find.text(
          'Integrierte Assistenten suchen',
        ),
        findsOneWidget,
      );
    });
  });
}

class _PromptMarketLauncher extends ConsumerWidget {
  const _PromptMarketLauncher();

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        body: TextButton(
          key: const Key('open-market'),
          onPressed: () => showBuiltInPromptSelector(
            context,
            ref,
            serviceFactory: () => AssistantCatalogService.testing(
              client: MockClient((_) async => http.Response('''
schemaVersion: 1
catalogId: official
assistants:
  - id: stroom.example
    name: Example
    description: Test assistant
    emoji: books
    version: 1.0.0
    file: example.md
    format: stroom-markdown-yaml-v1
''', 200)),
              addressLookup: (_) async => const ['8.8.8.8'],
            ),
          ),
          child: const Text('Open'),
        ),
      );
}
