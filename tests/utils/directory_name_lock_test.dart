// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/utils/directory_name_lock.dart';

void main() {
  test('same-path saves serialize while nested acquisition is reentrant',
      () async {
    final locks = DirectoryNameLock();
    final entries = <int>[];
    final firstEntered = Completer<void>();
    final releaseFirst = Completer<void>();

    final first = locks.withLock('shared-path', () async {
      entries.add(1);
      firstEntered.complete();
      await releaseFirst.future;
      await locks.withLock('shared-path', () async {
        entries.add(2);
      });
    });
    await firstEntered.future;

    final second = locks.withLock('shared-path', () async {
      entries.add(3);
    });
    await Future<void>.delayed(Duration.zero);
    expect(entries, [1]);

    releaseFirst.complete();
    await Future.wait([first, second]);

    expect(entries, [1, 2, 3]);
  });

}
