import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/providers/ocr_instructions_provider.dart';
import 'package:stroom/providers/provider_config.dart';

class _DelayedProviderEntriesNotifier extends ProviderEntriesNotifier {
  final _ready = Completer<void>();
  final _readyRequested = Completer<void>();

  @override
  Future<void> get ready {
    if (!_readyRequested.isCompleted) _readyRequested.complete();
    return _ready.future;
  }

  void completeWithEntries(List<ProviderEntry> entries) {
    state = ProviderEntriesState(entries: entries, isLoaded: true);
    _ready.complete();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  ProviderEntry _ocrEntryWithInstructions(
    List<Map<String, dynamic>> instructions,
  ) {
    return ProviderEntry(
      id: 'test_ocr',
      type: 'ocr',
      name: 'OCR供应商',
      configs: [
        ProviderConfigItem(
          providerName: 'OpenAI',
          host: 'https://api.openai.com',
          key: 'test-key',
          models: [
            ModelConfig(
              name: 'GPT-4o',
              modelId: 'gpt-4o',
              typeConfig: {'userInstructions': instructions},
            ),
          ],
        ),
      ],
    );
  }

  ProviderContainer _containerWithEntries(List<ProviderEntry> entries) {
    return ProviderContainer(
      overrides: [
        providerEntriesProvider.overrideWith((ref) {
          final notifier = ProviderEntriesNotifier();
          notifier.state = ProviderEntriesState(entries: entries);
          return notifier;
        }),
      ],
    );
  }

  group('migrateLegacyOcrInstructions', () {
    test('migrates the first OCR model with a userInstructions list', () {
      final result = migrateLegacyOcrInstructions([
        _ocrEntryWithInstructions([
          {'name': '发票', 'content': '提取发票号码和金额'},
          {'name': '', 'content': '提取表格内容'},
        ]),
        _ocrEntryWithInstructions([
          {'name': '第二模型', 'content': '不会被取用'},
        ]),
      ]);

      expect(result, const [
        OcrInstruction(name: '发票', content: '提取发票号码和金额'),
        OcrInstruction(content: '提取表格内容'),
      ]);
    });

    test('migrates legacy single-string userInstruction', () {
      final entry = ProviderEntry(
        id: 'test_ocr',
        type: 'ocr',
        name: 'OCR供应商',
        configs: [
          ProviderConfigItem(
            providerName: 'OpenAI',
            host: 'https://api.openai.com',
            key: 'k',
            models: [
              ModelConfig(
                name: 'M',
                modelId: 'm',
                typeConfig: {'userInstruction': '  旧指令内容  '},
              ),
            ],
          ),
        ],
      );

      expect(migrateLegacyOcrInstructions([entry]), const [
        OcrInstruction(content: '旧指令内容'),
      ]);
    });

    test('drops blank-content and trims entries', () {
      final result = migrateLegacyOcrInstructions([
        _ocrEntryWithInstructions([
          {'name': '空白', 'content': '   \n\n '},
          {'name': ' 名称 ', 'content': ' 内容 '},
        ]),
      ]);

      expect(result, const [OcrInstruction(name: '名称', content: '内容')]);
    });

    test('returns empty when no OCR model has instructions', () {
      expect(migrateLegacyOcrInstructions([]), isEmpty);
      expect(
        migrateLegacyOcrInstructions([
          ProviderEntry(
            id: 'test_ocr',
            type: 'ocr',
            name: 'OCR供应商',
            configs: [
              ProviderConfigItem(
                providerName: 'OpenAI',
                host: 'https://api.openai.com',
                key: 'k',
                models: [ModelConfig(name: 'M', modelId: 'm')],
              ),
            ],
          ),
        ]),
        isEmpty,
      );
    });

    test('ignores non-OCR entries', () {
      final result = migrateLegacyOcrInstructions([
        ProviderEntry(
          id: 'test_llm',
          type: 'llm',
          name: 'LLM供应商',
          configs: [
            ProviderConfigItem(
              providerName: 'X',
              host: 'h',
              key: 'k',
              models: [
                ModelConfig(
                  name: 'M',
                  modelId: 'm',
                  typeConfig: {
                    'userInstructions': [
                      {'name': '指令', 'content': '内容'},
                    ],
                  },
                ),
              ],
            ),
          ],
        ),
      ]);
      expect(result, isEmpty);
    });
  });

  group('OcrInstructionsNotifier', () {
    test('loads empty when nothing is stored', () async {
      final container = _containerWithEntries([]);
      await container.read(ocrInstructionsProvider.notifier).load();
      expect(container.read(ocrInstructionsProvider), isEmpty);
      container.dispose();
    });

    test(
      'does not migrate when the store exists with an empty value',
      () async {
        // ignore: invalid_use_of_visible_for_testing_member
        SharedPreferences.setMockInitialValues({'ocr_instructions': ''});
        final container = _containerWithEntries([
          _ocrEntryWithInstructions([
            {'name': '旧版', 'content': '不应迁移'},
          ]),
        ]);
        addTearDown(container.dispose);

        await container.read(ocrInstructionsProvider.notifier).load();

        expect(container.read(ocrInstructionsProvider), isEmpty);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString('ocr_instructions'), '');
      },
    );

    test('add / update / remove mutate the list', () async {
      final container = _containerWithEntries([]);
      final notifier = container.read(ocrInstructionsProvider.notifier);
      await notifier.load();

      await notifier.add('发票', '提取发票号码');
      await notifier.add('', '提取表格内容');
      expect(container.read(ocrInstructionsProvider), const [
        OcrInstruction(name: '发票', content: '提取发票号码'),
        OcrInstruction(content: '提取表格内容'),
      ]);

      await notifier.update(0, '发票更新', '提取发票金额');
      expect(
        container.read(ocrInstructionsProvider).first,
        const OcrInstruction(name: '发票更新', content: '提取发票金额'),
      );

      await notifier.remove(1);
      expect(container.read(ocrInstructionsProvider), const [
        OcrInstruction(name: '发票更新', content: '提取发票金额'),
      ]);
      container.dispose();
    });

    test('blank-content add is ignored', () async {
      final container = _containerWithEntries([]);
      final notifier = container.read(ocrInstructionsProvider.notifier);
      await notifier.add('空', '   \n\n  ');
      expect(container.read(ocrInstructionsProvider), isEmpty);
      container.dispose();
    });

    test('mutations persist and reload in a fresh notifier', () async {
      final container = _containerWithEntries([]);
      final notifier = container.read(ocrInstructionsProvider.notifier);
      await notifier.load();
      await notifier.add('发票', '提取发票号码');
      container.dispose();

      // A brand-new provider scope reads the stored list back.
      final container2 = _containerWithEntries([]);
      await container2.read(ocrInstructionsProvider.notifier).load();
      expect(container2.read(ocrInstructionsProvider), const [
        OcrInstruction(name: '发票', content: '提取发票号码'),
      ]);
      container2.dispose();
    });

    test('loads stored list and drops blank-content entries', () async {
      SharedPreferences.setMockInitialValues({
        'ocr_instructions': jsonEncode([
          {'name': '发票', 'content': '提取发票号码'},
          {'name': '空白', 'content': '  '},
        ]),
      });
      final container = _containerWithEntries([]);
      await container.read(ocrInstructionsProvider.notifier).load();
      expect(container.read(ocrInstructionsProvider), const [
        OcrInstruction(name: '发票', content: '提取发票号码'),
      ]);
      container.dispose();
    });

    test('does not migrate or persist over malformed stored JSON', () async {
      const corruptJson = 'not-json{{{';
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({'ocr_instructions': corruptJson});
      final container = _containerWithEntries([
        _ocrEntryWithInstructions([
          {'name': '旧版', 'content': '不应迁移'},
        ]),
      ]);
      addTearDown(container.dispose);

      await container.read(ocrInstructionsProvider.notifier).load();

      expect(container.read(ocrInstructionsProvider), isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('ocr_instructions'), corruptJson);
      expect(
        prefs.getKeys().where(
              (key) => key.startsWith('ocr_instructions_corrupt_'),
            ),
        isEmpty,
      );
    });

    test(
      'backs up malformed stored JSON shape before an explicit edit',
      () async {
        const corruptJson = '[42]';
        // ignore: invalid_use_of_visible_for_testing_member
        SharedPreferences.setMockInitialValues({
          'ocr_instructions': corruptJson,
        });
        final container = _containerWithEntries([]);
        addTearDown(container.dispose);
        final notifier = container.read(ocrInstructionsProvider.notifier);
        await notifier.load();

        await notifier.add('新指令', '提取发票金额');

        final prefs = await SharedPreferences.getInstance();
        final backupKeys = prefs.getKeys().where(
              (key) => key.startsWith('ocr_instructions_corrupt_'),
            );
        expect(backupKeys, hasLength(1));
        expect(prefs.getString(backupKeys.single), corruptJson);
        expect(
          prefs.getString('ocr_instructions'),
          jsonEncode([
            const OcrInstruction(name: '新指令', content: '提取发票金额').toMap(),
          ]),
        );
      },
    );

    test('preserves a user add while the stored list is loading', () async {
      final stored = OcrInstruction(name: '已保存', content: '旧指令');
      final added = OcrInstruction(name: '新建', content: '新指令');
      SharedPreferences.setMockInitialValues({
        'ocr_instructions': jsonEncode([stored.toMap()]),
      });
      await SharedPreferences.getInstance();

      final container = _containerWithEntries([]);
      addTearDown(container.dispose);
      final notifier = container.read(ocrInstructionsProvider.notifier);
      await notifier.add(added.name, added.content);
      await notifier.load();

      expect(container.read(ocrInstructionsProvider), [stored, added]);
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString('ocr_instructions'),
        jsonEncode([stored.toMap(), added.toMap()]),
      );
    });

    test('replays edits and removals made while stored instructions load',
        () async {
      final stored = OcrInstruction(name: '已保存', content: '旧指令');
      SharedPreferences.setMockInitialValues({
        'ocr_instructions': jsonEncode([stored.toMap()]),
      });
      await SharedPreferences.getInstance();

      final container = _containerWithEntries([]);
      addTearDown(container.dispose);
      final notifier = container.read(ocrInstructionsProvider.notifier);
      final add = notifier.add('临时', '新建指令');
      final update = notifier.update(0, '临时', '编辑后的指令');
      final remove = notifier.remove(0);
      await Future.wait([add, update, remove, notifier.load()]);

      expect(container.read(ocrInstructionsProvider), [stored]);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('ocr_instructions'), jsonEncode([stored.toMap()]));
    });

    test('does not duplicate an add already present in the stored list',
        () async {
      final added = OcrInstruction(name: '已保存', content: '同一条指令');
      SharedPreferences.setMockInitialValues({
        'ocr_instructions': jsonEncode([added.toMap()]),
      });
      // Resolve the preferences singleton first. Provider creation starts its
      // load synchronously; adding immediately then runs before that load's
      // first await resumes, reproducing the actual startup race.
      await SharedPreferences.getInstance();

        final container = _containerWithEntries([]);
        addTearDown(container.dispose);
        final notifier = container.read(ocrInstructionsProvider.notifier);
        await notifier.add(added.name, added.content);
        await notifier.load();

        expect(container.read(ocrInstructionsProvider), [added]);
        final prefs = await SharedPreferences.getInstance();
        expect(
          prefs.getString('ocr_instructions'),
          jsonEncode([added.toMap()]),
        );
      },
    );

    test(
      'seeds from legacy per-model instructions when store is empty',
      () async {
        final container = _containerWithEntries([
          _ocrEntryWithInstructions([
            {'name': '发票', 'content': '提取发票号码和金额'},
          ]),
        ]);
        await container.read(ocrInstructionsProvider.notifier).load();
        expect(container.read(ocrInstructionsProvider), const [
          OcrInstruction(name: '发票', content: '提取发票号码和金额'),
        ]);
        container.dispose();
      },
    );

    test(
      'waits for provider entries before migrating legacy instructions',
      () async {
        final legacyInstructions = [
          {'name': '发票', 'content': '提取发票号码和金额'},
        ];
        SharedPreferences.setMockInitialValues({
          'provider_entries': jsonEncode([
            _ocrEntryWithInstructions(legacyInstructions).toMap(),
          ]),
        });
        final container = ProviderContainer();
        addTearDown(container.dispose);

        final instructionsNotifier = container.read(
          ocrInstructionsProvider.notifier,
        );
        final entriesState = container.read(providerEntriesProvider);
        expect(entriesState.isLoaded, isFalse);
        expect(entriesState.entries, isEmpty);
        await instructionsNotifier.load();

        const migrated = [OcrInstruction(name: '发票', content: '提取发票号码和金额')];
        expect(container.read(ocrInstructionsProvider), migrated);
        expect(container.read(providerEntriesProvider).isLoaded, isTrue);

        final prefs = await SharedPreferences.getInstance();
        expect(
          prefs.getString('ocr_instructions'),
          jsonEncode([
            {'name': '发票', 'content': '提取发票号码和金额'},
          ]),
        );
      },
    );

    test(
      'preserves a user add while provider entries load for migration',
      () async {
        await SharedPreferences.getInstance();
        final providerEntriesNotifier = _DelayedProviderEntriesNotifier();
        final container = ProviderContainer(
          overrides: [
            providerEntriesProvider.overrideWith((ref) {
              return providerEntriesNotifier;
            }),
          ],
        );
        addTearDown(container.dispose);

        final notifier = container.read(ocrInstructionsProvider.notifier);
        await Future<void>.delayed(Duration.zero);
        final added = OcrInstruction(name: '新建', content: '新指令');
        await notifier.add(added.name, added.content);
        providerEntriesNotifier.completeWithEntries([
          _ocrEntryWithInstructions([
            {'name': '已迁移', 'content': '旧版指令'},
          ]),
        ]);
        await notifier.load();

        const migrated = OcrInstruction(name: '已迁移', content: '旧版指令');
        expect(container.read(ocrInstructionsProvider), [migrated, added]);
        final prefs = await SharedPreferences.getInstance();
        expect(
          prefs.getString('ocr_instructions'),
          jsonEncode([migrated.toMap(), added.toMap()]),
        );
      },
    );

    test(
      'does not duplicate a matching add while provider entries load',
      () async {
        await SharedPreferences.getInstance();
        final providerEntriesNotifier = _DelayedProviderEntriesNotifier();
        final container = ProviderContainer(
          overrides: [
            providerEntriesProvider.overrideWith((ref) {
              return providerEntriesNotifier;
            }),
          ],
        );
        addTearDown(container.dispose);

        final notifier = container.read(ocrInstructionsProvider.notifier);
        await Future<void>.delayed(Duration.zero);
        const matching = OcrInstruction(name: '已迁移', content: '旧版指令');
        await notifier.add(matching.name, matching.content);
        providerEntriesNotifier.completeWithEntries([
          _ocrEntryWithInstructions([
            {'name': matching.name, 'content': matching.content},
          ]),
        ]);
        await notifier.load();

        expect(container.read(ocrInstructionsProvider), [matching]);
        final prefs = await SharedPreferences.getInstance();
        expect(
          prefs.getString('ocr_instructions'),
          jsonEncode([matching.toMap()]),
        );
      },
    );

    test('does not duplicate a matching add while provider entries load',
        () async {
      await SharedPreferences.getInstance();
      final providerEntriesNotifier = _DelayedProviderEntriesNotifier();
      final container = ProviderContainer(
        overrides: [
          providerEntriesProvider.overrideWith((ref) {
            return providerEntriesNotifier;
          }),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(ocrInstructionsProvider.notifier);
      await Future<void>.delayed(Duration.zero);
      const matching = OcrInstruction(name: '已迁移', content: '旧版指令');
      await notifier.add(matching.name, matching.content);
      providerEntriesNotifier.completeWithEntries([
        _ocrEntryWithInstructions([
          {'name': matching.name, 'content': matching.content},
        ]),
      ]);
      await notifier.load();

      expect(container.read(ocrInstructionsProvider), [matching]);
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString('ocr_instructions'),
        jsonEncode([matching.toMap()]),
      );
    });

    test('does not re-migrate once the store has been written', () async {
      final container = _containerWithEntries([
        _ocrEntryWithInstructions([
          {'name': '发票', 'content': '提取发票号码和金额'},
        ]),
      ]);
      final notifier = container.read(ocrInstructionsProvider.notifier);
      await notifier.load();
      // User edits the list — now the store is non-empty.
      await notifier.remove(0);
      container.dispose();

      // Even though the legacy model instructions still exist, a fresh
      // load reads the (now empty) store and must NOT resurrect them.
      final container2 = _containerWithEntries([
        _ocrEntryWithInstructions([
          {'name': '发票', 'content': '提取发票号码和金额'},
        ]),
      ]);
      await container2.read(ocrInstructionsProvider.notifier).load();
      expect(container2.read(ocrInstructionsProvider), isEmpty);
      container2.dispose();
    });
  });
}
