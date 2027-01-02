// Tests for the temporary conversation feature:
//   - toggleTemporary enable/disable semantics
//   - retention transitions, streaming holds, and persisted expiry recovery
//   - serialization round-trip
//   - automatic deletion when the 1h window elapses
//   - the per-second UI ticker lifecycle
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/providers/chat_stream_provider.dart';
import 'package:stroom/services/storage_service.dart';
import 'package:stroom/widgets/science/science_renderer.dart';
import 'package:stroom/widgets/science/science_cache_native.dart';
import 'package:stroom/widgets/science/science_cache.dart';

class _GatedDocumentsPathProvider extends PathProviderPlatform {
  _GatedDocumentsPathProvider(this.path);

  final Future<String?> path;

  @override
  Future<String?> getApplicationDocumentsPath() => path;
}

/// Helper: create a ProviderContainer with a ConversationsNotifier that has
/// state pre-set (bypassing async _load from SharedPreferences).
ProviderContainer _createContainer({List<Conversation>? initialState}) {
  SharedPreferences.setMockInitialValues({});
  return ProviderContainer(
    overrides: [
      conversationsProvider.overrideWith((ref) {
        final notifier = ConversationsNotifier(ref);
        notifier.state = initialState ?? [];
        return notifier;
      }),
    ],
  );
}

Conversation _conv(String id, {bool isTemporary = false, DateTime? expiresAt}) {
  return Conversation(
    id: id,
    title: 'conv-$id',
    isTemporary: isTemporary,
    temporaryExpiresAt: expiresAt,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('science cache follows conversation privacy and deletion', () async {
    final root = await Directory.systemTemp.createTemp('science-privacy-');
    ScienceRenderer.testRenderer = ScienceRenderer(
        (_) async => fail('unexpected engine startup'),
        disk:
            ScienceCache(store: ScienceStore('${root.path}/science-results')));
    final previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance =
        _GatedDocumentsPathProvider(Future.value(root.path));
    AppStorage.resetCache();
    addTearDown(() async {
      ScienceRenderer.testRenderer = null;
      PathProviderPlatform.instance = previous;
      AppStorage.resetCache();
      await root.delete(recursive: true);
    });
    final container =
        _createContainer(initialState: [_conv('a'), _conv('b'), _conv('c')]);
    addTearDown(container.dispose);
    final notifier = container.read(conversationsProvider.notifier);
    final disk = ScienceRenderer.shared.disk!;
    String key(String id) => disk.key(id, 'smiles', 'CO', false);
    for (final id in ['a', 'b', 'c']) {
      await disk.put(key(id), '<svg/>', null);
      expect(await disk.read(key(id)), isNotNull);
    }
    await notifier.toggleTemporary('a');
    expect(await disk.read(key('a')), isNull);
    expect(await disk.read(key('b')), isNotNull);
    expect(await notifier.deleteConversation('b'), isTrue);
    expect(await disk.read(key('b')), isNull);
    expect(await disk.read(key('c')), isNotNull);
    expect(await notifier.batchDelete(['c']), isTrue);
    expect(await disk.read(key('c')), isNull);
  });

  group('toggleTemporary', () {
    test('enabling from a list starts the configured retention window',
        () async {
      final container = _createContainer(initialState: [_conv('c1')]);
      addTearDown(container.dispose);
      SharedPreferences.setMockInitialValues({
        'temporary_conversation_duration_minutes': 15,
      });
      final notifier = container.read(conversationsProvider.notifier);

      await notifier.toggleTemporary('c1');

      final conv = container.read(conversationsProvider).single;
      expect(conv.isTemporary, isTrue);
      expect(conv.temporaryExpiresAt, isNotNull);
      final remaining = conv.temporaryExpiresAt!.difference(DateTime.now());
      expect(
        remaining.inMinutes,
        greaterThanOrEqualTo(14),
      );
      expect(remaining.inMinutes, lessThanOrEqualTo(15));
    });

    test('enabling in the visible conversation arms without a deadline',
        () async {
      final container = _createContainer(initialState: [_conv('visible')]);
      addTearDown(container.dispose);
      final notifier = container.read(conversationsProvider.notifier);

      await notifier.toggleTemporary('visible', conversationVisible: true);

      final conversation = container.read(conversationsProvider).single;
      expect(conversation.isTemporary, isTrue);
      expect(conversation.temporaryExpiresAt, isNull);
    });

    test('departure during enable preference load starts the deadline',
        () async {
      final container = _createContainer(initialState: [_conv('visible')]);
      addTearDown(container.dispose);
      final notifier = container.read(conversationsProvider.notifier);

      final enabling = notifier.toggleTemporary(
        'visible',
        conversationVisible: true,
      );
      final leaving =
          notifier.setTemporaryConversationVisible('visible', false);
      await Future.wait([enabling, leaving]);

      final conversation = container.read(conversationsProvider).single;
      expect(conversation.isTemporary, isTrue);
      expect(conversation.temporaryExpiresAt, isNotNull);
    });

    test('leaving starts one deadline and returning before expiry cancels it',
        () async {
      final container = _createContainer(
        initialState: [_conv('visible', isTemporary: true)],
      );
      addTearDown(container.dispose);
      final notifier = container.read(conversationsProvider.notifier);

      await notifier.setTemporaryConversationVisible('visible', false);
      final deadline =
          container.read(conversationsProvider).single.temporaryExpiresAt;
      expect(deadline, isNotNull);
      await notifier.setTemporaryConversationVisible('visible', false);
      expect(container.read(conversationsProvider).single.temporaryExpiresAt,
          deadline);

      await notifier.setTemporaryConversationVisible('visible', true);
      expect(container.read(conversationsProvider).single.temporaryExpiresAt,
          isNull);
    });

    test('departure and return deadlines are persisted immediately', () async {
      SharedPreferences.setMockInitialValues({
        'conversations': jsonEncode([_conv('persisted').toMap()]),
      });
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(conversationsProvider.notifier);
      await notifier.ready;

      await notifier.toggleTemporary('persisted', conversationVisible: true);
      await notifier.setTemporaryConversationVisible('persisted', false);
      var saved = jsonDecode(
        (await SharedPreferences.getInstance()).getString('conversations')!,
      ) as List;
      expect(saved.single['temporaryExpiresAt'], isA<String>());

      await notifier.setTemporaryConversationVisible('persisted', true);
      saved = jsonDecode(
        (await SharedPreferences.getInstance()).getString('conversations')!,
      ) as List;
      expect(saved.single, isNot(contains('temporaryExpiresAt')));
    });

    test('visibility changes do not update unrelated conversations', () async {
      final container = _createContainer(initialState: [_conv('ordinary')]);
      addTearDown(container.dispose);
      var notifications = 0;
      final subscription = container.listen(conversationsProvider, (_, _) {
        notifications++;
      });
      addTearDown(subscription.close);
      final original = container.read(conversationsProvider);

      await container
          .read(conversationsProvider.notifier)
          .setTemporaryConversationVisible('ordinary', false);

      expect(container.read(conversationsProvider), same(original));
      expect(notifications, 0);
    });

    test('disabling clears isTemporary and the expiry', () async {
      final container = _createContainer(
        initialState: [
          _conv('c1', isTemporary: true, expiresAt: DateTime.now()),
        ],
      );
      addTearDown(container.dispose);
      final notifier = container.read(conversationsProvider.notifier);

      await notifier.toggleTemporary('c1');

      final conv = container.read(conversationsProvider).single;
      expect(conv.isTemporary, isFalse);
      expect(conv.temporaryExpiresAt, isNull);
    });

    test('re-enabling after disabling starts a fresh 1h window', () async {
      final container = _createContainer(initialState: [_conv('c1')]);
      addTearDown(container.dispose);
      final notifier = container.read(conversationsProvider.notifier);

      await notifier.toggleTemporary('c1');
      await notifier.toggleTemporary('c1');
      await notifier.toggleTemporary('c1');

      final conv = container.read(conversationsProvider).single;
      expect(conv.isTemporary, isTrue);
      final remaining = conv.temporaryExpiresAt!.difference(DateTime.now());
      expect(
        remaining.inMinutes,
        greaterThanOrEqualTo(kTemporaryConversationDuration.inMinutes - 1),
      );
    });
  });

  group('streaming retention', () {
    test('expired temporary conversation is retained only while streaming',
        () async {
      final container = _createContainer(
        initialState: [
          _conv(
            'c1',
            isTemporary: true,
            expiresAt: DateTime.now().subtract(const Duration(seconds: 2)),
          ),
        ],
      );
      addTearDown(container.dispose);
      final notifier = container.read(conversationsProvider.notifier);
      container.read(streamingConversationsProvider.notifier).state = {'c1'};

      await notifier.pauseTemporaryCountdown('c1');
      final conv = container.read(conversationsProvider).single;
      expect(conv.temporaryPausedRemainingMilliseconds, isNull);
      await notifier.checkTemporaryExpiryNow();
      expect(container.read(conversationsProvider), hasLength(1));
      container.read(streamingConversationsProvider.notifier).state = {};
      await notifier.finishTemporaryCountdown('c1', successful: true);
      expect(container.read(conversationsProvider), isEmpty);
    });

    test(
      'reply success and failure never extend the departure deadline',
      () async {
        final expiresAt = DateTime.now().add(const Duration(minutes: 17));
        final container = _createContainer(
          initialState: [_conv('c1', isTemporary: true, expiresAt: expiresAt)],
        );
        addTearDown(container.dispose);
        final notifier = container.read(conversationsProvider.notifier);

        await notifier.pauseTemporaryCountdown('c1');
        await notifier.finishTemporaryCountdown('c1', successful: false);
        final conv = container.read(conversationsProvider).single;
        expect(conv.temporaryExpiresAt, expiresAt);

        await notifier.pauseTemporaryCountdown('c1');
        await notifier.finishTemporaryCountdown('c1', successful: true);
        expect(container.read(conversationsProvider).single.temporaryExpiresAt,
            expiresAt);
        expect(conv.temporaryPausedRemainingMilliseconds, isNull);
      },
    );

    test(
      'restart resumes a persisted pause from the remaining interval',
      () async {
        final expiresAt = DateTime.now().add(const Duration(minutes: 9));
        final container = _createContainer(
          initialState: [
            Conversation.fromMap({
              ..._conv('c1', isTemporary: true, expiresAt: expiresAt).toMap(),
              'temporaryPausedRemainingMilliseconds': 9 * 60 * 1000,
            }),
          ],
        );
        addTearDown(container.dispose);
        await container
            .read(conversationsProvider.notifier)
            .resumePausedTemporaryCountdownsAfterRestart();

        final conv = container.read(conversationsProvider).single;
        expect(conv.temporaryPausedRemainingMilliseconds, isNull);
        final remaining = conv.temporaryExpiresAt!.difference(DateTime.now());
        expect(remaining.inMinutes, greaterThanOrEqualTo(8));
        expect(remaining.inMinutes, lessThanOrEqualTo(9));
        expect(
          Conversation.fromMap(conv.toMap())
              .temporaryPausedRemainingMilliseconds,
          isNull,
        );
      },
    );

    test(
      'updateMessages without the flag does NOT reset the countdown',
      () async {
        // 非产生事件（切换对话前的存档保存、编辑截断、删除消息等）
        // 不得重置倒计时。
        final expiresAt = DateTime.now().add(const Duration(hours: 3));
        final container = _createContainer(
          initialState: [_conv('c1', isTemporary: true, expiresAt: expiresAt)],
        );
        addTearDown(container.dispose);
        final notifier = container.read(conversationsProvider.notifier);

        await notifier.updateMessages('c1', [
          ChatMessage(id: 'm1', role: 'user', content: 'hi'),
        ]);

        final conv = container.read(conversationsProvider).single;
        expect(conv.isTemporary, isTrue);
        expect(conv.temporaryExpiresAt, expiresAt);
      },
    );

    test('updateMessages does not touch non-temporary conversations', () async {
      final container = _createContainer(initialState: [_conv('c1')]);
      addTearDown(container.dispose);
      final notifier = container.read(conversationsProvider.notifier);

      await notifier.updateMessages('c1', [
        ChatMessage(id: 'm1', role: 'user', content: 'hi'),
      ]);

      final conv = container.read(conversationsProvider).single;
      expect(conv.isTemporary, isFalse);
      expect(conv.temporaryExpiresAt, isNull);
    });
  });

  group('serialization', () {
    test('toMap/fromMap round-trips temporary state', () {
      final expiresAt = DateTime.now().add(kTemporaryConversationDuration);
      final conv = _conv('c1', isTemporary: true, expiresAt: expiresAt);

      final restored = Conversation.fromMap(conv.toMap());

      expect(restored.isTemporary, isTrue);
      expect(restored.temporaryExpiresAt, expiresAt);
      expect(restored.id, 'c1');
    });

    test('non-temporary conversations serialize without temp fields', () {
      final restored = Conversation.fromMap(_conv('c1').toMap());
      expect(restored.isTemporary, isFalse);
      expect(restored.temporaryExpiresAt, isNull);
    });

    test('isTemporary without an expiry remains armed but not counting down',
        () {
      // A visible temporary conversation has no deadline until it is left.
      final restored = Conversation.fromMap({
        'id': 'c1',
        'title': 't',
        'messages': <Map<String, dynamic>>[],
        'isTemporary': true,
      });
      expect(restored.isTemporary, isTrue);
      expect(restored.temporaryExpiresAt, isNull);
    });
  });

  group('expiry auto-deletion', () {
    test(
      'journal failure after disposal does not restore state or timer',
      () async {
        final root = await Directory.systemTemp.createTemp('temp-expiry-');
        addTearDown(() => root.delete(recursive: true));
        final journalPath =
            '${root.path}/conversation_stream_checkpoints.jsonl';
        await Directory(journalPath).create();

        final previousPathProvider = PathProviderPlatform.instance;
        final documentsPath = Completer<String?>();
        final pathRequested = Completer<void>();
        PathProviderPlatform.instance = _GatedDocumentsPathProvider(() {
          pathRequested.complete();
          return documentsPath.future;
        }());
        AppStorage.resetCache();
        addTearDown(() {
          PathProviderPlatform.instance = previousPathProvider;
          AppStorage.resetCache();
        });

        final container = _createContainer(
          initialState: [
            _conv(
              'expired',
              isTemporary: true,
              expiresAt: DateTime.now().subtract(const Duration(minutes: 1)),
            ),
          ],
        );
        final notifier = container.read(conversationsProvider.notifier);

        final expiryCheck = notifier.checkTemporaryExpiryNow();
        await pathRequested.future;
        expect(notifier.currentConversations, isEmpty);

        container.dispose();
        documentsPath.complete(root.path);
        await expiryCheck;

        expect(notifier.hasTemporaryTimerForTesting, isFalse);
      },
    );

    test('an expired temporary conversation is deleted', () async {
      final container = _createContainer(
        initialState: [
          _conv(
            'expired',
            isTemporary: true,
            expiresAt: DateTime.now().subtract(const Duration(minutes: 1)),
          ),
          _conv('alive'),
        ],
      );
      addTearDown(container.dispose);
      final notifier = container.read(conversationsProvider.notifier);

      await notifier.checkTemporaryExpiryNow();

      final ids = container.read(conversationsProvider).map((c) => c.id);
      expect(ids, isNot(contains('expired')));
      expect(ids, contains('alive'));
    });

    test('multiple expired conversations are swept in one pass', () async {
      final container = _createContainer(
        initialState: [
          _conv(
            'e1',
            isTemporary: true,
            expiresAt: DateTime.now().subtract(const Duration(minutes: 1)),
          ),
          _conv(
            'e2',
            isTemporary: true,
            expiresAt: DateTime.now().subtract(const Duration(seconds: 5)),
          ),
          _conv('alive'),
        ],
      );
      addTearDown(container.dispose);
      final notifier = container.read(conversationsProvider.notifier);

      await notifier.checkTemporaryExpiryNow();

      final ids = container.read(conversationsProvider).map((c) => c.id);
      expect(ids, isNot(contains('e1')));
      expect(ids, isNot(contains('e2')));
      expect(ids, contains('alive'));
    });

    test('expired active conversation clears the active selection', () async {
      final container = _createContainer(
        initialState: [
          _conv(
            'active-expired',
            isTemporary: true,
            expiresAt: DateTime.now().subtract(const Duration(minutes: 1)),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.read(activeConversationIdProvider.notifier).state =
          'active-expired';
      final notifier = container.read(conversationsProvider.notifier);

      await notifier.checkTemporaryExpiryNow();

      expect(container.read(activeConversationIdProvider), isNull);
      expect(container.read(conversationsProvider), isEmpty);
    });

    test(
      'unexpired temporary conversations survive the expiry check',
      () async {
        final container = _createContainer(
          initialState: [
            _conv(
              'soon',
              isTemporary: true,
              expiresAt: DateTime.now().add(const Duration(minutes: 5)),
            ),
          ],
        );
        addTearDown(container.dispose);
        final notifier = container.read(conversationsProvider.notifier);

        await notifier.checkTemporaryExpiryNow();

        expect(container.read(conversationsProvider), hasLength(1));
      },
    );

    test(
        'an expired temporary conversation is removed right after async '
        'load', () async {
      // 生产路径：provider 真实的 _load 从 SharedPreferences 读入后，
      // 立即清理已到期临时对话（不等首轮 tick）。
      SharedPreferences.setMockInitialValues({
        'conversations': jsonEncode([
          _conv(
            'exp-old',
            isTemporary: true,
            expiresAt: DateTime.now().subtract(const Duration(minutes: 1)),
          ).toMap(),
          _conv('alive-load').toMap(),
        ]),
      });
      final container = ProviderContainer();
      addTearDown(container.dispose);
      // 必须持有一个强引用的 ProviderSubscription（Riverpod 3 的
      // unlinked container 会回收订阅被丢弃的 provider）。
      final sub = container.listen<List<Conversation>?>(
        conversationsProvider,
        (_, __) {},
      );
      // 触发真实 factory（notifier._load()）。
      container.read(conversationsProvider.notifier);

      // 固定等待 _load + finally 中的到期清理完成（600ms，远大于该
      // 流程的微秒级耗时；不能用"按条件轮询"——首次检查若发生在
      // _load 完成前会立刻退出循环）。
      for (var i = 0; i < 30; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }

      final ids = container.read(conversationsProvider).map((c) => c.id);
      expect(ids, isNot(contains('exp-old')));
      expect(ids, contains('alive-load'));
      sub.close();
    });

    test(
        'the per-second ticker bumps the UI tick while temp conversations '
        'exist and stops after they are all disabled', () {
      fakeAsync((async) {
        final container = _createContainer(initialState: [_conv('c1')]);
        addTearDown(container.dispose);
        final notifier = container.read(conversationsProvider.notifier);

        notifier.toggleTemporary('c1');
        async.elapse(const Duration(seconds: 3));
        expect(container.read(temporaryCountdownTickProvider), 3);

        // 移除最后一个临时对话：下一轮 tick 之前计时器即停止，
        // tick 值不再增长。
        notifier.toggleTemporary('c1');
        async.elapse(const Duration(seconds: 2));
        expect(container.read(temporaryCountdownTickProvider), 3);
      });
    });

    test(
        'the ticker stops when the last temporary conversation is deleted '
        'via deleteConversation', () {
      fakeAsync((async) {
        final container = _createContainer(
          initialState: [
            _conv(
              'only-temp',
              isTemporary: true,
              expiresAt: DateTime.now().add(const Duration(hours: 24)),
            ),
          ],
        );
        addTearDown(container.dispose);
        final notifier = container.read(conversationsProvider.notifier);

        // 用一次"无到期"的到期检查触发计时器启动（生产中由 _load /
        // toggleTemporary 启动；删除后的自愈路径与之相同）。
        unawaited(notifier.checkTemporaryExpiryNow());
        async.elapse(const Duration(seconds: 2));
        expect(container.read(temporaryCountdownTickProvider), 2);

        notifier.deleteConversation('only-temp');
        async.elapse(const Duration(seconds: 1));
        final tickAfterDelete = container.read(temporaryCountdownTickProvider);

        // 最后一个临时对话已删除：计时器停止，tick 不再增长。
        async.elapse(const Duration(seconds: 2));
        expect(container.read(temporaryCountdownTickProvider), tickAfterDelete);
      });
    });
  });

  group('one-hour migration', () {
    test(
      'load resumes paused countdowns after replaying persisted conversations',
      () async {
        final pausedConversation = _conv(
          'paused-on-restart',
          isTemporary: true,
          expiresAt: DateTime.now().subtract(const Duration(minutes: 2)),
        ).toMap()
          ..['temporaryPausedRemainingMilliseconds'] = 28 * 1000;
        final pausedUpdatedAt = DateTime.parse(
          pausedConversation['updatedAt'] as String,
        );
        SharedPreferences.setMockInitialValues({
          'conversations': jsonEncode([pausedConversation]),
        });
        final container = ProviderContainer();
        addTearDown(container.dispose);
        final notifier = container.read(conversationsProvider.notifier);
        await notifier.ready;

        final restored = container.read(conversationsProvider).single;
        expect(restored.temporaryPausedRemainingMilliseconds, isNull);
        expect(restored.updatedAt.isAfter(pausedUpdatedAt), isTrue);
        final remaining = restored.temporaryExpiresAt!.difference(
          DateTime.now(),
        );
        expect(remaining.inSeconds, greaterThanOrEqualTo(27));
        expect(remaining.inSeconds, lessThanOrEqualTo(28));
        final stored = jsonDecode(
          (await SharedPreferences.getInstance()).getString('conversations')!,
        ) as List;
        expect(stored.single['temporaryPausedRemainingMilliseconds'], isNull);
      },
    );

    test('persisted 24h expiries are shortened once when loaded', () async {
      final originalExpiry = DateTime.now().add(const Duration(hours: 24));
      final legacyTemporaryConversation = _conv(
        'legacy-temp',
        isTemporary: true,
        expiresAt: originalExpiry,
      ).toMap()
        ..remove('temporaryExpiryVersion');
      SharedPreferences.setMockInitialValues({
        'conversations': jsonEncode([
          legacyTemporaryConversation,
          'malformed-entry',
        ]),
      });

      Future<(ProviderContainer, ProviderSubscription<List<Conversation>?>)>
          loadContainer() async {
        final container = ProviderContainer();
        final subscription = container.listen<List<Conversation>?>(
          conversationsProvider,
          (_, __) {},
        );
        container.read(conversationsProvider.notifier);
        for (var i = 0; i < 30; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        return (container, subscription);
      }

      final (firstContainer, firstSubscription) = await loadContainer();
      final migratedExpiry =
          firstContainer.read(conversationsProvider).single.temporaryExpiresAt!;
      final remaining = migratedExpiry.difference(DateTime.now());
      expect(remaining.inMinutes, greaterThanOrEqualTo(59));
      expect(remaining.inMinutes, lessThanOrEqualTo(60));
      expect(
        firstContainer
            .read(conversationsProvider)
            .single
            .temporaryExpiryVersion,
        kTemporaryConversationDurationVersion,
      );
      final migratedJson = (await SharedPreferences.getInstance()).getString(
        'conversations',
      )!;
      expect(jsonDecode(migratedJson), contains('malformed-entry'));
      firstSubscription.close();
      firstContainer.dispose();

      final (secondContainer, secondSubscription) = await loadContainer();
      expect(
        secondContainer.read(conversationsProvider).single.temporaryExpiresAt,
        migratedExpiry,
      );
      secondSubscription.close();
      secondContainer.dispose();
    });

    test(
      'expiry cleanup preserves malformed entries after migration',
      () async {
        final legacyTemporaryConversation = _conv(
          'expired-legacy-temp',
          isTemporary: true,
          expiresAt: DateTime.now().add(const Duration(hours: 22)),
        ).toMap()
          ..remove('temporaryExpiryVersion');
        SharedPreferences.setMockInitialValues({
          'conversations': jsonEncode([
            legacyTemporaryConversation,
            'malformed-entry',
          ]),
        });

        final container = ProviderContainer();
        addTearDown(container.dispose);
        final subscription = container.listen<List<Conversation>?>(
          conversationsProvider,
          (_, __) {},
        );
        addTearDown(subscription.close);
        container.read(conversationsProvider.notifier);
        for (var i = 0; i < 30; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }

        expect(container.read(conversationsProvider), isEmpty);
        final storedJson = (await SharedPreferences.getInstance()).getString(
          'conversations',
        )!;
        expect(jsonDecode(storedJson), ['malformed-entry']);
      },
    );
  });
}
