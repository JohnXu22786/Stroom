import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/mobile_node_runtime.dart';

void main() {
  group('MobileNodeFrameDecoder', () {
    test('decodes multiple bounded JSON lines across socket chunks', () {
      final decoder = MobileNodeFrameDecoder();
      expect(decoder.add(utf8.encode('{"id":"1"}\n{"id":')), [
        {'id': '1'},
      ]);
      expect(decoder.add(utf8.encode('"2"}\n')), [
        {'id': '2'},
      ]);
    });

    test('rejects oversized and malformed frames', () {
      final decoder = MobileNodeFrameDecoder(maxFrameBytes: 16);
      expect(() => decoder.add(utf8.encode('x' * 17)), throwsFormatException);
      expect(() => decoder.add(utf8.encode('{bad}\n')), throwsFormatException);
    });
  });

  group('MobileNodeRuntime lifecycle', () {
    test(
      'coalesces overlapping start calls and restarts a stopped session',
      () async {
        final directory = await _newBrokerTestDirectory();
        final broker = _FakeMobileNode();
        final runtime = MobileNodeRuntime(
          supportedOverride: true,
          launcher: broker.start,
          brokerFileProvider: () async => File('${directory.path}/broker.cjs'),
        );
        await Future.wait([runtime.start(), runtime.start()]);
        expect(broker.launchCount, 1);
        await expectLater(runtime.request('runtime.stop'), throwsArgumentError);
        expect(runtime.isRunning, isTrue);
        expect((await runtime.health())['version'], 'v26.15.1');
        expect((await runtime.echo('学习 🙂'))['value'], '学习 🙂');
        await expectLater(
          runtime.request('runtime.echo', {'bad': Object()}),
          throwsA(isA<JsonUnsupportedObjectError>()),
        );

        await runtime.stop();
        expect(runtime.isRunning, isFalse);
        await runtime.start();
        expect(runtime.isRunning, isTrue);
        expect(broker.launchCount, 1);
        broker.disconnect();
        await Future<void>.delayed(const Duration(milliseconds: 40));
        await runtime.start();
        expect((await runtime.health())['version'], 'v26.15.1');
        expect(broker.launchCount, 1);
        await runtime.shutdown();
      },
    );

    test('package downloads may outlast the regular request timeout', () async {
      final directory = await _newBrokerTestDirectory();
      final broker = _FakeMobileNode();
      final runtime = MobileNodeRuntime(
        supportedOverride: true,
        launcher: broker.start,
        requestTimeout: const Duration(milliseconds: 50),
        brokerFileProvider: () async => File('${directory.path}/broker.cjs'),
      );
      await runtime.start();
      addTearDown(runtime.shutdown);
      final result =
          await runtime.request('package.manage', {'action': 'install'});
      expect(result['version'], '1.2.3');
    });

    test('cleans a failed native launch and can bind again', () async {
      final directory = await _newBrokerTestDirectory();
      final broker = _FakeMobileNode();
      var launchCount = 0;
      final runtime = MobileNodeRuntime(
        supportedOverride: true,
        brokerFileProvider: () async => File('${directory.path}/broker.cjs'),
        launcher: ({
          required scriptPath,
          required host,
          required port,
          required token,
        }) async {
          launchCount++;
          if (launchCount == 1) throw StateError('test launch failure');
          await broker.start(
            scriptPath: scriptPath,
            host: host,
            port: port,
            token: token,
          );
        },
      );

      await expectLater(runtime.start(), throwsStateError);
      await runtime.start();
      expect(launchCount, 2);
      expect((await runtime.health())['version'], 'v26.15.1');
      await runtime.shutdown();
    });
  });

  test('ignores a silent unauthenticated loopback peer', () async {
    final directory = await _newBrokerTestDirectory();
    final broker = _FakeMobileNode();
    Socket? silent;
    final runtime = MobileNodeRuntime(
      supportedOverride: true,
      brokerFileProvider: () async => File('${directory.path}/broker.cjs'),
      launcher: ({
        required scriptPath,
        required host,
        required port,
        required token,
      }) async {
        silent = await Socket.connect(host, port);
        silent!.listen((_) {}, onError: (Object _) {});
        await broker.start(
          scriptPath: scriptPath,
          host: host,
          port: port,
          token: token,
        );
      },
    );
    await runtime.start().timeout(const Duration(seconds: 2));
    expect((await runtime.health())['version'], 'v26.15.1');
    silent?.destroy();
    await runtime.shutdown();
  });

  test(
    'closes an unauthenticated socket that half-closes before hello',
    () async {
      final directory = await _newBrokerTestDirectory();
      final broker = _FakeMobileNode();
      final peerClosed = Completer<void>();
      RawSocket? halfClosed;
      final runtime = MobileNodeRuntime(
        supportedOverride: true,
        brokerFileProvider: () async => File('${directory.path}/broker.cjs'),
        launcher: ({
          required scriptPath,
          required host,
          required port,
          required token,
        }) async {
          halfClosed = await RawSocket.connect(host, port);
          halfClosed!.listen(
            (event) {
              if (event == RawSocketEvent.read) {
                try {
                  while (halfClosed!.read() != null) {}
                } catch (_) {
                  if (!peerClosed.isCompleted) peerClosed.complete();
                }
              }
              if (event == RawSocketEvent.readClosed ||
                  event == RawSocketEvent.closed) {
                if (!peerClosed.isCompleted) peerClosed.complete();
              }
            },
            onError: (Object _) {
              if (!peerClosed.isCompleted) peerClosed.complete();
            },
          );
          halfClosed!.shutdown(SocketDirection.send);
          await broker.start(
            scriptPath: scriptPath,
            host: host,
            port: port,
            token: token,
          );
        },
      );
      await runtime.start();
      await peerClosed.future.timeout(const Duration(seconds: 1));
      await runtime.shutdown();
    },
  );

  test('simulates background disconnect and foreground recovery', () async {
    final directory = await _newBrokerTestDirectory();
    final broker = _FakeMobileNode();
    final runtime = MobileNodeRuntime(
      supportedOverride: true,
      launcher: broker.start,
      brokerFileProvider: () async => File('${directory.path}/broker.cjs'),
    );
    await runtime.start();
    expect((await runtime.echo('foreground-before-background'))['value'],
        'foreground-before-background');

    // Simulate background suspension long enough for the loopback transport to
    // close, then let the fake native broker reconnect as the app resumes.
    broker.disconnect();
    for (var attempt = 0; attempt < 50 && runtime.isRunning; attempt++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(runtime.isRunning, isFalse);
    await runtime.start();
    expect(runtime.isRunning, isTrue);
    expect((await runtime.echo('foreground-after-background'))['value'],
        'foreground-after-background');
    await runtime.shutdown();
  });

  test('coalesces shutdown while the broker is reconnecting', () async {
    final directory = await _newBrokerTestDirectory();
    final broker = _FakeMobileNode();
    final runtime = MobileNodeRuntime(
      supportedOverride: true,
      launcher: broker.start,
      brokerFileProvider: () async => File('${directory.path}/broker.cjs'),
    );
    await runtime.start();
    broker.disconnect();
    for (var attempt = 0; attempt < 50 && runtime.isRunning; attempt++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(runtime.isRunning, isFalse);
    final first = runtime.shutdown();
    await expectLater(runtime.start(), throwsStateError);
    final second = runtime.shutdown();
    await Future.wait([first, second]).timeout(const Duration(seconds: 2));
  });

  test('stop waits for an active broker to reconnect before deactivating it',
      () async {
    final directory = await _newBrokerTestDirectory();
    final broker = _FakeMobileNode();
    final runtime = MobileNodeRuntime(
      supportedOverride: true,
      launcher: broker.start,
      brokerFileProvider: () async => File('${directory.path}/broker.cjs'),
    );
    await runtime.start();
    broker.disconnect();
    for (var attempt = 0; attempt < 50 && runtime.isRunning; attempt++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(runtime.isRunning, isFalse);
    await runtime.stop();
    expect(broker.active, isFalse);
    expect(runtime.isRunning, isFalse);
    await runtime.start();
    expect(broker.active, isTrue);
    expect((await runtime.echo('after-stop'))['value'], 'after-stop');
    await runtime.shutdown();
  });

  test('retries stop after the first stop disconnects before acknowledgement',
      () async {
    final directory = await _newBrokerTestDirectory();
    final broker = _FakeMobileNode()..disconnectBeforeStop = true;
    final runtime = MobileNodeRuntime(
      supportedOverride: true,
      launcher: broker.start,
      brokerFileProvider: () async => File('${directory.path}/broker.cjs'),
    );
    await runtime.start();
    await expectLater(runtime.stop(), throwsStateError);
    expect(broker.active, isTrue);
    await runtime.stop();
    expect(broker.active, isFalse);
    await runtime.start();
    expect(broker.active, isTrue);
    await runtime.shutdown();
  });

  test('stop completes after terminal shutdown cleanup', () async {
    final directory = await _newBrokerTestDirectory();
    final broker = _FakeMobileNode()..disconnectBeforeStop = true;
    final runtime = MobileNodeRuntime(
      supportedOverride: true,
      launcher: broker.start,
      brokerFileProvider: () async => File('${directory.path}/broker.cjs'),
    );
    await runtime.start();
    await expectLater(runtime.shutdown(), throwsStateError);
    broker._shutdown = true;
    await expectLater(
      runtime.stop().timeout(const Duration(milliseconds: 100)),
      completes,
    );
  });

  test('stop deactivates a broker after its restart acknowledgement is lost',
      () async {
    final directory = await _newBrokerTestDirectory();
    final broker = _FakeMobileNode()..disconnectAfterStartBeforeAck = true;
    final runtime = MobileNodeRuntime(
      supportedOverride: true,
      launcher: broker.start,
      brokerFileProvider: () async => File('${directory.path}/broker.cjs'),
    );
    await runtime.start();
    await runtime.stop();
    expect(broker.active, isFalse);
    await expectLater(runtime.start(), throwsStateError);
    expect(broker.active, isTrue);
    await runtime.stop();
    expect(broker.active, isFalse);
    await runtime.shutdown();
  });

  test('concurrent restart waits for activation and retries after disconnect',
      () async {
    final directory = await _newBrokerTestDirectory();
    final broker = _FakeMobileNode()..disconnectBeforeStart = true;
    final runtime = MobileNodeRuntime(
      supportedOverride: true,
      launcher: broker.start,
      brokerFileProvider: () async => File('${directory.path}/broker.cjs'),
    );
    await runtime.start();
    await runtime.stop();

    final firstStart = runtime.start();
    final secondStart = runtime.start();
    await Future.wait([
      expectLater(firstStart, throwsStateError),
      expectLater(secondStart, throwsStateError),
    ]);
    expect(broker.active, isFalse);
    expect(runtime.isRunning, isFalse);

    await runtime.start();
    expect(broker.active, isTrue);
    expect((await runtime.echo('after-retry'))['value'], 'after-retry');
    await runtime.shutdown();
  });

  test(
    'a delayed launch marker cannot stop a later runtime instance',
    () async {
      final launchGate = Completer<void>();
      var delayedToken = '';
      final directory = await _newBrokerTestDirectory();
      final brokerPath = '${directory.path}/broker.cjs';
      final delayedRuntime = MobileNodeRuntime(
        supportedOverride: true,
        startupTimeout: const Duration(milliseconds: 30),
        brokerFileProvider: () async => File(brokerPath),
        launcher: ({
          required scriptPath,
          required host,
          required port,
          required token,
        }) async {
          delayedToken = token;
          await launchGate.future;
        },
      );
      await expectLater(
        delayedRuntime.start(),
        throwsA(isA<TimeoutException>()),
      );
      final staleMarker = File('$brokerPath.$delayedToken.shutdown');
      expect(await staleMarker.exists(), isTrue);

      final broker = _FakeMobileNode();
      final nextRuntime = MobileNodeRuntime(
        supportedOverride: true,
        launcher: broker.start,
        brokerFileProvider: () async => File(brokerPath),
      );
      await nextRuntime.start();
      expect(await staleMarker.exists(), isTrue);
      expect((await nextRuntime.health())['version'], 'v26.15.1');
      await nextRuntime.shutdown();
      await staleMarker.delete();
    },
  );

  test('worker and runtime stops both retain control slots beside 64 requests',
      () async {
    final directory = await _newBrokerTestDirectory();
    final broker = _FakeMobileNode()
      ..holdEchoRequests = true
      ..holdMcpStopAcknowledgement = true;
    final runtime = MobileNodeRuntime(
      supportedOverride: true,
      launcher: broker.start,
      brokerFileProvider: () async => File('${directory.path}/broker.cjs'),
    );
    await runtime.start();
    final requests = List.generate(64, (_) => runtime.echo('waiting'));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final mobileStop = runtime.request('mcp.stop', {'serverId': 'mcp-test'});
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await runtime.stop();
    expect(runtime.isRunning, isFalse);
    broker.releaseMcpStopAcknowledgement();
    expect((await mobileStop)['stopped'], isTrue);
    broker.releaseHeldEchoes();
    await Future.wait(requests);
    await runtime.shutdown();
  });

  test(
    'a late stop acknowledgement does not suppress runtime resynchronization',
    () async {
      final directory = await _newBrokerTestDirectory();
      final broker = _FakeMobileNode()..holdStopAcknowledgement = true;
      final runtime = MobileNodeRuntime(
        supportedOverride: true,
        requestTimeout: const Duration(milliseconds: 25),
        launcher: broker.start,
        brokerFileProvider: () async => File('${directory.path}/broker.cjs'),
      );
      await runtime.start();
      await expectLater(runtime.stop(), throwsA(isA<TimeoutException>()));
      expect(runtime.isRunning, isFalse);
      broker.releaseStopAcknowledgement();
      await runtime.start();
      expect(runtime.isRunning, isTrue);
      expect((await runtime.echo('restored'))['value'], 'restored');
      await runtime.shutdown();
    },
  );

  test(
      'stale cleanup recognizes token-qualified shutdown markers and worker shims',
      () async {
    final directory = await Directory.systemTemp.createTemp(
      'stroom-node-cleanup-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final scriptToken = List.filled(64, 'a').join();
    final launchToken = List.filled(64, 'b').join();
    final expired = File(
      '${directory.path}/mobile-node-broker-$scriptToken.cjs.$launchToken.shutdown',
    );
    final workerShim = File(
      '${directory.path}/mobile-node-broker-$scriptToken.cjs.$launchToken.worker.cjs',
    );
    await expired.writeAsString('shutdown');
    await workerShim.writeAsString('shim');
    final now = DateTime.now();
    await expired.setLastModified(now.subtract(const Duration(hours: 25)));
    await workerShim.setLastModified(now.subtract(const Duration(hours: 25)));
    await MobileNodeRuntime.cleanupStaleBrokerArtifacts(directory, now: now);
    expect(await expired.exists(), isFalse);
    expect(await workerShim.exists(), isFalse);
  });

  test(
    'terminal shutdown promptly fails requests waiting on the transport',
    () async {
      final directory = await _newBrokerTestDirectory();
      final broker = _FakeMobileNode()..holdEchoRequests = true;
      final runtime = MobileNodeRuntime(
        supportedOverride: true,
        launcher: broker.start,
        brokerFileProvider: () async => File('${directory.path}/broker.cjs'),
      );
      await runtime.start();
      final pending = runtime.echo('held');
      final pendingExpectation = expectLater(pending, throwsStateError);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await runtime.shutdown();
      await pendingExpectation;
    },
  );
}

Future<Directory> _newBrokerTestDirectory() async {
  final directory = await Directory.systemTemp.createTemp(
    'stroom-mobile-runtime-test-',
  );
  addTearDown(() => directory.delete(recursive: true));
  return directory;
}

class _FakeMobileNode {
  int launchCount = 0;
  bool active = true;
  bool disconnectBeforeStop = false;
  bool disconnectBeforeStart = false;
  bool disconnectAfterStartBeforeAck = false;
  bool holdEchoRequests = false;
  bool holdMcpStopAcknowledgement = false;
  bool holdStopAcknowledgement = false;
  bool _shutdown = false;
  String? _host;
  int? _port;
  String? _token;
  String? _hostChallenge;
  Socket? _socket;
  final List<(Socket, String, String)> _heldEchoRequests = [];
  (Socket, String)? _heldStop;
  (Socket, String)? _heldMcpStop;

  Future<void> start({
    required String scriptPath,
    required String host,
    required int port,
    required String token,
  }) async {
    launchCount++;
    _host = host;
    _port = port;
    _token = token;
    await _connect();
  }

  void disconnect() => _socket?.close();

  void releaseHeldEchoes() {
    for (final (socket, id, value) in _heldEchoRequests) {
      socket.write(
        '${jsonEncode({
              'id': id,
              'result': {'value': value},
            })}\n',
      );
    }
    _heldEchoRequests.clear();
  }

  void releaseStopAcknowledgement() {
    holdStopAcknowledgement = false;
    final held = _heldStop;
    if (held != null) {
      held.$1.write(
        '${jsonEncode({
              'id': held.$2,
              'result': {'stopped': true},
            })}\n',
      );
      _heldStop = null;
    }
  }

  void releaseMcpStopAcknowledgement() {
    final held = _heldMcpStop;
    if (held == null) return;
    held.$1.write(
      '${jsonEncode({
            'id': held.$2,
            'result': {'stopped': true},
          })}\n',
    );
    _heldMcpStop = null;
  }

  Future<void> _connect() async {
    if (_shutdown) return;
    final socket = await Socket.connect(_host!, _port!);
    _socket = socket;
    socket
        .cast<List<int>>()
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
      (line) {
        final frame = jsonDecode(line) as Map<String, dynamic>;
        if (frame['type'] == 'challenge') {
          socket.write(
            '${jsonEncode({
                  'type': 'hello',
                  'proof': _proof(frame['challenge'] as String)
                })}\n',
          );
          return;
        }
        if (frame['type'] == 'ready') {
          _hostChallenge =
              DateTime.now().microsecondsSinceEpoch.toRadixString(16);
          socket.write(
            '${jsonEncode({
                  'type': 'ready-proof',
                  'proof': _proof(frame['challenge'] as String)
                })}\n'
            '${jsonEncode({
                  'type': 'verify-host',
                  'challenge': _hostChallenge
                })}\n',
          );
          return;
        }
        if (frame['type'] == 'host-proof') {
          if (frame['proof'] != _proof(_hostChallenge!)) {
            socket.destroy();
            return;
          }
          socket.write('{"type":"accepted"}\n');
          return;
        }
        if (frame['type'] == 'accepted') return;
        final method = frame['method'] as String;
        Map<String, dynamic> result;
        switch (method) {
          case 'package.manage':
            Future<void>.delayed(const Duration(milliseconds: 120), () {
              socket.write('${jsonEncode({
                    'id': frame['id'],
                    'result': {'version': '1.2.3'}
                  })}\n');
            });
            return;
          case 'runtime.health':
            result = {'version': 'v26.15.1'};
            break;
          case 'runtime.echo':
            if (holdEchoRequests) {
              _heldEchoRequests.add((
                socket,
                frame['id'] as String,
                frame['params']['value'] as String,
              ));
              return;
            }
            if (!active) {
              socket.write(
                '${jsonEncode({'id': frame['id'], 'error': 'stopped'})}\n',
              );
              return;
            }
            result = {'value': frame['params']['value']};
            break;
          case 'runtime.start':
            if (disconnectBeforeStart) {
              disconnectBeforeStart = false;
              socket.destroy();
              return;
            }
            active = true;
            if (disconnectAfterStartBeforeAck) {
              disconnectAfterStartBeforeAck = false;
              socket.destroy();
              return;
            }
            result = {'started': true};
            break;
          case 'runtime.stop':
            if (disconnectBeforeStop) {
              disconnectBeforeStop = false;
              socket.destroy();
              return;
            }
            active = false;
            if (holdStopAcknowledgement) {
              _heldStop = (socket, frame['id'] as String);
              return;
            }
            result = {'stopped': true};
            break;
          case 'mcp.stop':
            if (holdMcpStopAcknowledgement) {
              _heldMcpStop = (socket, frame['id'] as String);
              return;
            }
            result = {'stopped': true};
            break;
          case 'runtime.shutdown':
            _shutdown = true;
            result = {'shutdown': true};
            socket.write(
              '${jsonEncode({'id': frame['id'], 'result': result})}\n',
            );
            unawaited(socket.flush().then((_) => socket.destroy()));
            return;
          default:
            result = {};
        }
        socket.write(
          '${jsonEncode({'id': frame['id'], 'result': result})}\n',
        );
      },
      onDone: () {
        if (!_shutdown) {
          Timer(const Duration(milliseconds: 50), _connect);
        }
      },
      onError: (Object _) {},
    );
  }

  String _proof(String challenge) => Hmac(
        sha256,
        utf8.encode(_token!),
      ).convert(utf8.encode(challenge)).toString();
}
