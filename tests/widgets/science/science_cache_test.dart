@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/widgets/science/science_cache.dart';
import 'package:stroom/widgets/science/science_cache_native.dart';
import 'package:stroom/widgets/science/science_renderer.dart';

const job = (language: 'tikz', source: 'secret user text', dark: false);
const picture = {'svg': '<svg viewBox="0 0 2 2"><circle r="1"/></svg>'};

class _DelayedStore extends ScienceStore {
  _DelayedStore(super.directory);
  final gate = Completer<void>();
  var attempts = 0;
  var writes = 0;
  @override
  Future<void> write(String key, Uint8List bytes, int maxBytes) async {
    await gate.future;
    writes++;
    await super.write(key, bytes, maxBytes);
  }

  @override
  Future<void> remove(bool Function(String key) matches) {
    if (++attempts == 1) throw FileSystemException('transient');
    return super.remove(matches);
  }
}

void main() {
  late Directory folder;
  var calls = 0;
  Future<Object?> draw(ScienceRequest _) async {
    calls++;
    return picture;
  }

  setUp(() async {
    calls = 0;
    folder = await Directory.systemTemp.createTemp('stroom-science-');
  });
  tearDown(() => folder.delete(recursive: true));
  ScienceRenderer restart({String revision = '1'}) => ScienceRenderer(draw,
      disk: ScienceCache(store: ScienceStore(folder.path), revision: revision));
  test('default cache revision matches the platform renderer', () {
    final cache = ScienceCache(store: ScienceStore(folder.path));
    expect(cache.revision,
        Platform.isLinux ? 'science-linux-aot-v1-1600' : 'science-v1-1600');
  });
  test('warmup coalesces TeX families, recovers and cannot poison rendering',
      () async {
    final started = <String>[];
    final gate = Completer<void>();
    final renderer = ScienceRenderer(draw, warmup: (kind) async {
      started.add(kind);
      await gate.future;
      if (kind == 'tex') throw StateError('cold start failed');
    });
    final warm = renderer.prepare('tikz');
    for (final name in [
      'latex',
      'chemfig',
      'pgfplots',
      'smiles',
      'smiles',
      'html'
    ]) {
      unawaited(renderer.prepare(name));
    }
    await Future<void>.delayed(Duration.zero);
    expect(started, ['tex']);
    expect(calls, 0);
    final result = renderer.render(job);
    gate.complete();
    await warm;
    expect((await result).svg, picture['svg']);
    expect(started, ['tex', 'smiles']);
    expect(calls, 1);
  });
  test(
      'restart reads before dispatch with exact identity and no raw source keys',
      () async {
    await restart().render(job, conversation: 'a/../one');
    final files =
        await folder.list(recursive: true).where((e) => e is File).toList();
    expect(files, hasLength(1));
    expect(files.single.path, isNot(contains('one')));
    expect(await (files.single as File).readAsString(),
        isNot(contains(job.source)));
    final next = restart();
    expect(
        (await next.render(job, conversation: 'a/../one')).svg, picture['svg']);
    expect(calls, 1);
    await next.render(job, conversation: 'two');
    await next.render((language: 'tikz', source: job.source, dark: true),
        conversation: 'two');
    await next.render((language: 'latex', source: job.source, dark: true),
        conversation: 'two');
    await next.render((language: 'latex', source: 'other', dark: true),
        conversation: 'two');
    await restart(revision: '2').render(job, conversation: 'two');
    expect(calls, 6);
    await next.forget({'two'});
    await next.render(job, conversation: 'two');
    await restart().render(job, conversation: 'a/../one');
    expect(calls, 7);
  });
  test('Linux ignores WebKit images and reuses newly rendered images',
      () async {
    await restart(revision: 'science-v1-1600').render(job, conversation: 'one');
    ScienceRenderer current() => ScienceRenderer(draw,
        disk: ScienceCache(store: ScienceStore(folder.path)));
    await current().render(job, conversation: 'one');
    await current().render(job, conversation: 'one');
    expect(calls, Platform.isLinux ? 2 : 1);
  });

  test('memory cap evicts a large entry before the 32 entry limit', () async {
    final heavy = '<svg>' + (' ' * (2 * 1024 * 1024 - 20)) + '</svg>';
    final renderer = ScienceRenderer((_) async {
      calls++;
      return {'svg': heavy};
    });
    for (final id in ['a', 'b', 'c', 'd', 'a', 'e', 'a', 'b']) {
      await renderer.render(job, conversation: id);
    }
    expect(calls, 6);
  });

  test('disk byte limit promotes a hit before removing the oldest result',
      () async {
    await restart().render(job, conversation: 'a');
    final file = (await folder
        .list(recursive: true)
        .firstWhere((e) => e is File)) as File;
    final size = await file.length();
    final r = ScienceRenderer(draw,
        capacity: 0,
        disk: ScienceCache(
            store: ScienceStore(folder.path),
            maxBytes: size * 2,
            revision: '1'));
    for (final id in ['b', 'a', 'c', 'a', 'b']) {
      await Future<void>.delayed(const Duration(milliseconds: 15));
      await r.render(job, conversation: id);
    }
    expect(calls, 4);
    final files =
        await folder.list(recursive: true).where((e) => e is File).toList();
    expect(files, hasLength(2));
  });
  test('bad cache data and unavailable storage cannot block rendering',
      () async {
    await restart().render(job, conversation: 'a');
    final file = (await folder
        .list(recursive: true)
        .firstWhere((e) => e is File)) as File;
    await file.writeAsString('{"svg":"<svg><script/></svg>"}');
    final repaired = restart();
    expect((await repaired.render(job, conversation: 'a')).svg, picture['svg']);
    final broken = ScienceRenderer(draw,
        disk: ScienceCache(store: ScienceStore(file.path)));
    expect((await broken.render(job, conversation: 'a')).svg, picture['svg']);
    expect(calls, 3);
  });
  test('temporary chats and deletions never retain a pending result', () async {
    final gate = Completer<void>();
    final started = Completer<void>();
    final r = ScienceRenderer((request) async {
      if (!started.isCompleted) started.complete();
      await gate.future;
      return draw(request);
    }, disk: ScienceCache(store: ScienceStore(folder.path)));
    final pending = r.render(job, conversation: 'a');
    await started.future;
    await r.forget({'a'});
    gate.complete();
    await pending;
    await r.render(job, conversation: 'a', temporary: true);
    await r.render(job, conversation: 'a', temporary: true);
    expect(calls, 3);
    expect(await folder.list(recursive: true).where((e) => e is File).isEmpty,
        isTrue);
    await r.render(job, conversation: 'a');
    expect(calls, 4);
    await r.forget();
    expect(await folder.list(recursive: true).where((e) => e is File).isEmpty,
        isTrue);
  });
  test('disk hits bypass a warmup and unrelated deletion', () async {
    await restart().render(job, conversation: 'a');
    final gate = Completer<void>();
    final renderer = ScienceRenderer((_) async => throw StateError('no engine'),
        warmup: (_) => gate.future,
        disk: ScienceCache(store: ScienceStore(folder.path), revision: '1'));
    unawaited(renderer.prepare('smiles'));
    final hit = renderer.render(job, conversation: 'a');
    await renderer.forget({'b'});
    try {
      expect(
          (await hit.timeout(const Duration(seconds: 1))).svg, picture['svg']);
    } finally {
      gate.complete();
    }
  });
  test('forget waits for earlier writes and retries transient removal failures',
      () async {
    final store = _DelayedStore(folder.path);
    final cache = ScienceCache(store: store);
    final key = cache.key('a', job.language, job.source, job.dark);
    unawaited(cache.put(key, picture['svg']!, null));
    var done = false;
    final purge = cache.forget({'a'}).then((_) => done = true);
    await Future<void>.delayed(const Duration(milliseconds: 2100));
    for (var i = 0; i < 32; i++) {
      unawaited(cache.put(key, picture['svg']!, null));
    }
    store.gate.complete();
    expect(done, isFalse);
    await purge;
    expect(store.attempts, 2);
    expect(await cache.read(key), isNull);
    expect(store.writes, 1);
  });
}
