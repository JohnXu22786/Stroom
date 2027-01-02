import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:stroom/widgets/science/science_renderer.dart';
import 'package:stroom/widgets/science/science_worker_native.dart' as worker;

int? _scienceChild() {
  for (final entity in Directory('/proc').listSync()) {
    final childPid = int.tryParse(entity.path.split('/').last);
    if (childPid == null) continue;
    try {
      final status = File('${entity.path}/status').readAsStringSync();
      if (!status.contains('PPid:\t$pid\n')) continue;
      final executable = Link('${entity.path}/exe').targetSync();
      if (executable.endsWith('/lib/stroom_science')) return childPid;
    } on FileSystemException {
      // Processes may exit while /proc is being enumerated.
    }
  }
  return null;
}

Future<void> _waitForWorker(bool present) async {
  final deadline = DateTime.now().add(const Duration(seconds: 20));
  while ((_scienceChild() != null) != present) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Science worker did not become ${present ? 'present' : 'absent'}');
    }
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Linux science worker lifecycle recovers and releases when idle',
      (
    tester,
  ) async {
    if (!Platform.isLinux) return;
    addTearDown(worker.reset);

    // A cold chat does not pay for the renderer until it needs a diagram.
    expect(_scienceChild(), isNull);
    final renderer = ScienceRenderer(
      (job) => worker.render(job.language, job.source, job.dark),
      reset: worker.reset,
      warmup: worker.prepare,
      timeout: const Duration(seconds: 5),
    );
    await renderer.prepare('latex');
    final blockedPid = _scienceChild();
    expect(blockedPid, isNotNull);
    expect(Process.killPid(blockedPid!, ProcessSignal.sigstop), isTrue);

    const job = (language: 'latex', source: r'$$x^2+1$$', dark: false);
    await expectLater(renderer.render(job), throwsA(isA<TimeoutException>()));
    await _waitForWorker(false);

    // The timed out process is discarded; the same request can start a fresh
    // worker and subsequent cached reads do not start another process.
    final recovered = await renderer.render(job);
    expect(recovered.png, isNotEmpty);
    expect(_scienceChild(), isNotNull);
    final cached = await renderer.render(job);
    expect(identical(cached.png, recovered.png), isTrue);
    expect(_scienceChild(), isNotNull);

    // Worker release is timer driven. Wait on the process condition rather than
    // assuming the 15 second timer fired at an exact wall clock instant.
    await _waitForWorker(false);
    final afterIdle = await renderer.render(job);
    expect(identical(afterIdle.png, recovered.png), isTrue);
    expect(_scienceChild(), isNull);
  });
}
