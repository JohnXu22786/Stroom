import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as paths;

@visibleForTesting
typedef MobileNodeLauncher = Future<void> Function({
  required String scriptPath,
  required String host,
  required int port,
  required String token,
});

/// Lazy bridge to the pinned Node Mobile runtime on Android and iOS.
///
/// Release builds include the native runtime by default. Debug builds leave it
/// out unless enabled with `--dart-define=STROOM_NODE_MOBILE=true`. Any mobile
/// build can opt out with `--dart-define=STROOM_NODE_MOBILE=false`.
class MobileNodeRuntime {
  static final MobileNodeRuntime shared = MobileNodeRuntime._();

  factory MobileNodeRuntime({
    MethodChannel? channel,
    bool? supportedOverride,
    MobileNodeLauncher? launcher,
    Future<File> Function()? brokerFileProvider,
    Duration startupTimeout = const Duration(seconds: 60),
    Duration requestTimeout = const Duration(seconds: 15),
  }) {
    if (channel == null &&
        supportedOverride == null &&
        launcher == null &&
        brokerFileProvider == null &&
        startupTimeout == const Duration(seconds: 60) &&
        requestTimeout == const Duration(seconds: 15)) {
      return shared;
    }
    return MobileNodeRuntime._(
      channel: channel,
      supportedOverride: supportedOverride,
      launcher: launcher,
      brokerFileProvider: brokerFileProvider,
      startupTimeout: startupTimeout,
      requestTimeout: requestTimeout,
    );
  }

  MobileNodeRuntime._({
    MethodChannel? channel,
    bool? supportedOverride,
    MobileNodeLauncher? launcher,
    Future<File> Function()? brokerFileProvider,
    Duration startupTimeout = const Duration(seconds: 60),
    Duration requestTimeout = const Duration(seconds: 15),
  })  : _channel = channel ?? const MethodChannel(_channelName),
        _supportedOverride = supportedOverride,
        _launcher = launcher,
        _brokerFileProvider = brokerFileProvider,
        _startupTimeout = startupTimeout,
        _requestTimeout = requestTimeout;

  static const _channelName = 'com.johntsui.stroom/node_runtime';
  static const _enabled = bool.fromEnvironment(
    'STROOM_NODE_MOBILE',
    defaultValue: kReleaseMode,
  );
  static const _maxFrameBytes = 1024 * 1024;
  static const _maxInFlightRequests = 64;
  static const _handshakeTimeout = Duration(seconds: 3);
  static const _maxPendingHandshakes = 8;
  final MethodChannel _channel;
  final bool? _supportedOverride;
  final MobileNodeLauncher? _launcher;
  final Future<File> Function()? _brokerFileProvider;
  final Duration _startupTimeout;
  final Duration _requestTimeout;
  ServerSocket? _server;
  Socket? _socket;
  StreamSubscription<List<int>>? _socketSubscription;
  final Map<String, Completer<Map<String, dynamic>>> _pending = {};
  final Set<String> _mcpServerIds = {};
  Future<void> _mcpStopQueue = Future<void>.value();
  final StreamController<MobileNodeEvent> _events =
      StreamController<MobileNodeEvent>.broadcast();
  final Set<Socket> _handshaking = {};
  Completer<void>? _connectionReady;
  Future<void>? _starting;
  Future<void>? _stopping;
  Future<void>? _shuttingDown;
  String? _token;
  int _nextId = 0;
  bool _connected = false;
  bool _started = false;
  bool _startPending = false;
  bool _stopPending = false;
  bool _terminated = false;
  bool _shutdownRequested = false;
  String? _brokerPath;

  bool get isSupported =>
      _supportedOverride ??
      (_enabled &&
          !kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS));
  bool get isRunning => _started && _connected;
  Stream<MobileNodeEvent> get events => _events.stream;

  @visibleForTesting
  Future<int> residentMemoryBytes() async =>
      await _channel.invokeMethod<int>('memoryBytes') ?? 0;

  /// Stable app-private root used by the mobile MCP package installer.
  Future<Directory> get packageRoot async {
    final support = await getApplicationSupportDirectory();
    final root = Directory(paths.join(support.path, 'mcp-packages'));
    await root.create(recursive: true);
    return root;
  }

  Future<String> startMcpServerAt({
    required String command,
    required List<String> args,
    required Map<String, String> env,
    required String packageRoot,
  }) async {
    await start();
    final serverId = 'mcp-${_newNonce()}';
    _mcpServerIds.add(serverId);
    try {
      final result = await request('mcp.start', {
        'serverId': serverId,
        'command': command,
        'args': args,
        'env': env,
        'packageRoot': packageRoot,
      });
      if (result['serverId'] != serverId) {
        throw const FormatException(
            'Node broker returned an invalid MCP server id.');
      }
      final compatibility = result['compatibility'];
      if (compatibility is String &&
          RegExp(r'^MCP_WORKER_COMPAT_[A-Z0-9_]{1,128}$')
              .hasMatch(compatibility)) {
        debugPrintSynchronously(compatibility);
      }
      return serverId;
    } catch (_) {
      try {
        await stopMcpServer(serverId);
      } catch (_) {}
      rethrow;
    }
  }

  Future<void> writeMcpServer(String serverId, String line) async {
    await request('mcp.write', {'serverId': serverId, 'line': line});
  }

  Future<void> stopMcpServer(String serverId) async {
    final stopping = _mcpStopQueue.then((_) async {
      if (!isRunning) {
        _mcpServerIds.remove(serverId);
        return;
      }
      try {
        await request('mcp.stop', {'serverId': serverId});
      } catch (_) {
        if (!isRunning) {
          _mcpServerIds.remove(serverId);
          return;
        }
        await request('mcp.stop', {'serverId': serverId});
      }
      _mcpServerIds.remove(serverId);
    });
    _mcpStopQueue = stopping.catchError((_) {});
    return stopping;
  }

  /// Starts the embedded Node broker once and waits for its authenticated
  /// loopback handshake. Repeated calls while healthy are harmless.
  Future<void> start() {
    if (!isSupported) {
      return Future.error(
        UnsupportedError('Node Mobile is disabled in this app build.'),
      );
    }
    if (_terminated || _shutdownRequested) {
      return Future.error(StateError('Node Mobile runtime was shut down.'));
    }
    final stopping = _stopping;
    if (stopping != null) return stopping.then((_) => start());
    final inFlight = _starting;
    if (inFlight != null) return inFlight;
    if (isRunning) return Future.value();
    final future = _startInternal().whenComplete(() => _starting = null);
    _starting = future;
    return future;
  }

  Future<void> _startInternal() async {
    if (_server != null) {
      if (!_connected) {
        final ready = Completer<void>();
        _connectionReady = ready;
        try {
          await ready.future.timeout(_startupTimeout);
        } catch (_) {
          await _signalTerminalShutdown();
          await _closeTransport();
          rethrow;
        }
      }
      _startPending = true;
      await _sendRequest('runtime.start');
      _started = true;
      _startPending = false;
      _stopPending = false;
      return;
    }

    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    _token = _newNonce();
    final ready = Completer<void>();
    _connectionReady = ready;
    server.listen(_acceptBroker);
    final startupClock = Stopwatch()..start();
    Duration remaining() => _startupTimeout - startupClock.elapsed;
    try {
      final brokerFile = await _writeBroker().timeout(remaining());
      _brokerPath = brokerFile.path;
      final shutdownFlag = File('${brokerFile.path}.$_token.shutdown');
      if (await shutdownFlag.exists()) await shutdownFlag.delete();
      final launch = _launcher;
      if (launch != null) {
        await launch(
          scriptPath: brokerFile.path,
          host: InternetAddress.loopbackIPv4.address,
          port: server.port,
          token: _token!,
        ).timeout(remaining());
      } else {
        await _channel.invokeMethod<void>('start', {
          'scriptPath': brokerFile.path,
          'host': InternetAddress.loopbackIPv4.address,
          'port': server.port,
          'token': _token,
        }).timeout(remaining());
      }
    } on TimeoutException {
      await _signalTerminalShutdown();
      await _closeTransport();
      rethrow;
    } catch (_) {
      await _deleteBrokerArtifacts(_brokerPath, deleteMarker: true);
      await _closeTransport();
      rethrow;
    }
    try {
      await ready.future.timeout(remaining());
      _started = true;
      _startPending = false;
      _stopPending = false;
      await _deleteBrokerArtifacts(_brokerPath);
    } catch (_) {
      await _signalTerminalShutdown();
      await _closeTransport();
      rethrow;
    }
  }

  void _acceptBroker(Socket socket) {
    if (!socket.remoteAddress.isLoopback ||
        _handshaking.length >= _maxPendingHandshakes) {
      socket.destroy();
      return;
    }
    _handshaking.add(socket);
    var authenticated = false;
    var handshakeStage = 0;
    var challenge = _newNonce();
    final decoder = MobileNodeFrameDecoder(maxFrameBytes: _maxFrameBytes);
    late final StreamSubscription<List<int>> subscription;
    final timer = Timer(_handshakeTimeout, () {
      if (authenticated) return;
      _handshaking.remove(socket);
      unawaited(subscription.cancel());
      socket.destroy();
    });
    subscription = socket.listen(
      (bytes) {
        try {
          for (final frame in decoder.add(bytes)) {
            if (!authenticated) {
              if (handshakeStage == 0 &&
                  frame['type'] == 'hello' &&
                  _isValidProof(frame['proof'], challenge)) {
                handshakeStage = 1;
                challenge = _newNonce();
                socket.write(
                  '${jsonEncode({
                        'type': 'ready',
                        'version': 'v26.15.1',
                        'challenge': challenge
                      })}\n',
                );
                continue;
              }
              if (handshakeStage == 1 &&
                  frame['type'] == 'ready-proof' &&
                  _isValidProof(frame['proof'], challenge)) {
                handshakeStage = 2;
                continue;
              }
              if (handshakeStage == 2 &&
                  frame['type'] == 'verify-host' &&
                  frame['challenge'] is String) {
                challenge = frame['challenge'] as String;
                socket.write(
                  '${jsonEncode({
                        'type': 'host-proof',
                        'proof': _proofFor(challenge)
                      })}\n',
                );
                handshakeStage = 3;
                continue;
              }
              if (handshakeStage == 3 && frame['type'] == 'accepted') {
                timer.cancel();
                _handshaking.remove(socket);
                if (_socket != null) {
                  unawaited(subscription.cancel());
                  socket.destroy();
                  return;
                }
                authenticated = true;
                _socket = socket;
                _socketSubscription = subscription;
                _connected = true;
                final ready = _connectionReady;
                if (ready != null && !ready.isCompleted) ready.complete();
                continue;
              }
              timer.cancel();
              _handshaking.remove(socket);
              unawaited(subscription.cancel());
              socket.destroy();
              return;
            }
            _handleResponse(frame);
          }
        } catch (error) {
          if (!authenticated) {
            timer.cancel();
            _handshaking.remove(socket);
            unawaited(subscription.cancel());
            socket.destroy();
          } else {
            _disconnect(socket, error);
          }
        }
      },
      onError: (Object error, StackTrace stack) {
        timer.cancel();
        _handshaking.remove(socket);
        if (authenticated) {
          _disconnect(socket, error);
        } else {
          socket.destroy();
        }
      },
      onDone: () {
        timer.cancel();
        _handshaking.remove(socket);
        if (authenticated) {
          _disconnect(socket, StateError('Node broker connection closed.'));
        } else {
          socket.destroy();
        }
      },
      cancelOnError: true,
    );
    socket.write(
      '${jsonEncode({'type': 'challenge', 'challenge': challenge})}\n',
    );
  }

  bool _isValidProof(Object? received, String challenge) {
    final token = _token;
    if (received is! String || token == null) return false;
    final expected = _proofFor(challenge);
    final actualBytes = utf8.encode(received);
    final expectedBytes = utf8.encode(expected);
    if (actualBytes.length != expectedBytes.length) return false;
    var difference = 0;
    for (var index = 0; index < expectedBytes.length; index++) {
      difference |= actualBytes[index] ^ expectedBytes[index];
    }
    return difference == 0;
  }

  String _proofFor(String challenge) => Hmac(
        sha256,
        utf8.encode(_token!),
      ).convert(utf8.encode(challenge)).toString();

  void _disconnect(Socket socket, Object error) {
    if (!identical(_socket, socket)) return;
    _socket = null;
    _connected = false;
    _socketSubscription = null;
    final ready = _connectionReady;
    if (ready != null && !ready.isCompleted) ready.completeError(error);
    _connectionReady = null;
    for (final id in _mcpServerIds.toList()) {
      _events.add(MobileNodeEvent(serverId: id, kind: 'exit'));
    }
    _mcpServerIds.clear();
    _failPending(error);
    socket.destroy();
  }

  /// Sends one JSON-compatible request to the Node broker.
  ///
  /// The stable `{method, params}` envelope lets a follow-on worker add
  /// broker methods without changing the platform channel contract.
  Future<Map<String, dynamic>> request(
    String method, [
    Map<String, dynamic> params = const {},
  ]) async {
    if (const {
      'runtime.start',
      'runtime.stop',
      'runtime.shutdown',
    }.contains(method)) {
      throw ArgumentError.value(
        method,
        'method',
        'Use the runtime lifecycle API.',
      );
    }
    if (!isRunning) throw StateError('Node Mobile runtime is not running.');
    return _sendRequest(method, params);
  }

  Future<Map<String, dynamic>> _sendRequest(
    String method, [
    Map<String, dynamic> params = const {},
  ]) async {
    if (!_connected || _socket == null) {
      throw StateError('Node Mobile broker is disconnected.');
    }
    final reservedSlots = switch (method) {
      'mcp.stop' || 'runtime.start' => 1,
      'runtime.stop' || 'runtime.shutdown' => 2,
      _ => 0,
    };
    if (_pending.length >= _maxInFlightRequests + reservedSlots) {
      throw StateError('Too many in-flight Node Mobile requests.');
    }
    final socket = _socket!;
    final id = '${++_nextId}';
    final message = jsonEncode({'id': id, 'method': method, 'params': params});
    if (utf8.encode(message).length > _maxFrameBytes) {
      throw const FormatException('Node request exceeds the 1 MiB limit.');
    }
    final completer = Completer<Map<String, dynamic>>();
    _pending[id] = completer;
    try {
      socket.write('$message\n');
    } catch (_) {
      _pending.remove(id);
      rethrow;
    }
    try {
      // Registry downloads can outlast ordinary control requests. Keep their
      // responses attached to this broker rather than starting another host.
      final downloading = method == 'package.manage' &&
          const {'install', 'update'}.contains(params['action']);
      return await completer.future.timeout(
        downloading ? const Duration(minutes: 5) : _requestTimeout,
      );
    } finally {
      _pending.remove(id);
    }
  }

  Future<Map<String, dynamic>> health() => request('runtime.health');

  Future<Map<String, dynamic>> echo(String value) =>
      request('runtime.echo', {'value': value});

  Future<void> stop() {
    if (_terminated) return Future.value();
    final stopping = _stopping;
    if (stopping != null) return stopping;
    final future = _stopInternal();
    _stopping = future.whenComplete(() => _stopping = null);
    return _stopping!;
  }

  Future<void> _stopInternal() async {
    final starting = _starting;
    if (starting != null) {
      try {
        await starting;
      } catch (_) {
        if (!_startPending) rethrow;
      }
    }
    if (!_started && !_startPending && !_stopPending) return;
    if (!_connected) {
      final ready = _connectionReady;
      if (ready == null || ready.isCompleted) {
        _connectionReady = Completer<void>();
      }
      await _connectionReady!.future.timeout(_startupTimeout);
    }
    _started = false;
    _startPending = false;
    _stopPending = true;
    await _sendRequest('runtime.stop');
    _startPending = false;
    _stopPending = false;
  }

  /// Permanently ends the single Node engine for this app process.
  ///
  /// Unlike [stop], shutdown is terminal because Node Mobile initializes its
  /// process-wide engine once. The app process must be restarted to launch it
  /// again after shutdown.
  Future<void> shutdown() {
    final shuttingDown = _shuttingDown;
    if (shuttingDown != null) return shuttingDown;
    if (_terminated) return Future.value();
    _shutdownRequested = true;
    final future = _shutdownInternal().whenComplete(() => _shuttingDown = null);
    _shuttingDown = future;
    return future;
  }

  Future<void> _shutdownInternal() async {
    try {
      await stop();
      final starting = _starting;
      if (starting != null) await starting;
      if (_server == null) return;
      if (!_connected) {
        final ready = Completer<void>();
        _connectionReady = ready;
        await ready.future.timeout(const Duration(seconds: 5));
      }
      await _sendRequest(
        'runtime.shutdown',
      ).timeout(const Duration(seconds: 5));
    } catch (_) {
      await _signalTerminalShutdown();
      rethrow;
    } finally {
      _started = false;
      _startPending = false;
      _terminated = true;
      await _closeTransport();
    }
  }

  Future<File> _writeBroker() async {
    final brokerFileProvider = _brokerFileProvider;
    if (brokerFileProvider != null) return brokerFileProvider();
    final directory = await getApplicationSupportDirectory();
    await cleanupStaleBrokerArtifacts(directory);
    final target = File('${directory.path}/mobile-node-broker-$_token.cjs');
    await target.parent.create(recursive: true);
    await _stageAsset('packages.bundle.cjs',
        File(paths.join(directory.path, 'packages.bundle.cjs')));
    await _stageAsset('broker.cjs', target);
    await _stageAsset('worker_compat.cjs',
        File(paths.join(directory.path, 'worker_compat.cjs')));
    return target;
  }

  Future<void> _stageAsset(String name, File target) async {
    final content = await rootBundle.loadString('assets/mobile-node/$name');
    final staged = File('${target.path}.${_newNonce()}.tmp');
    try {
      await staged.writeAsString(content, flush: true);
      await staged.rename(target.path);
    } catch (_) {
      if (await staged.exists()) await staged.delete();
      rethrow;
    }
  }

  void _handleResponse(Map<String, dynamic> frame) {
    if (frame['event'] == 'mcp.server' || frame['event'] == 'mcp.exit') {
      final id = frame['id'];
      if (id is String) {
        final event = MobileNodeEvent.fromFrame(id, frame);
        if (event.kind == 'exit' || event.kind == 'error') {
          _mcpServerIds.remove(id);
        }
        _events.add(event);
      }
      return;
    }
    if (frame['type'] == 'ready') return;
    final id = frame['id']?.toString();
    final completer = id == null ? null : _pending[id];
    if (completer == null || completer.isCompleted) return;
    if (frame['error'] != null) {
      completer.completeError(
        PlatformException(
          code: 'NODE_BROKER_ERROR',
          message: frame['error'].toString(),
        ),
      );
    } else {
      completer.complete(
        Map<String, dynamic>.from(frame['result'] as Map? ?? {}),
      );
    }
  }

  void _failPending(Object error) {
    for (final completer in _pending.values) {
      if (!completer.isCompleted) completer.completeError(error);
    }
    _pending.clear();
  }

  Future<void> _closeTransport() async {
    _failPending(StateError('Node Mobile transport was closed.'));
    for (final socket in _handshaking.toList()) {
      socket.destroy();
    }
    _handshaking.clear();
    await _socketSubscription?.cancel();
    _socketSubscription = null;
    _socket?.destroy();
    _socket = null;
    _connected = false;
    await _server?.close();
    _server = null;
    _started = false;
    _startPending = false;
    _stopPending = false;
    _connectionReady = null;
  }

  Future<void> _signalTerminalShutdown() async {
    _terminated = true;
    final path = _brokerPath;
    final token = _token;
    if (path != null) {
      try {
        await File(
          '$path.$token.shutdown',
        ).writeAsString('shutdown', flush: true);
      } catch (_) {}
    }
  }

  Future<void> _deleteBrokerArtifacts(
    String? path, {
    bool deleteMarker = false,
  }) async {
    final token = _token;
    if (path == null) return;
    try {
      await File(path).delete();
    } catch (_) {}
    if (deleteMarker && token != null) {
      try {
        await File('$path.$token.shutdown').delete();
      } catch (_) {}
    }
  }

  static Future<void> cleanupStaleBrokerArtifacts(
    Directory directory, {
    DateTime? now,
  }) async {
    final currentTime = now ?? DateTime.now();
    final artifactPattern = RegExp(
      r'^mobile-node-broker-[0-9a-f]{64}\.cjs(?:\.shutdown|\.[0-9a-f]{64}\.shutdown|\.[0-9a-f]{64}\.tmp|\.[0-9a-f]{64}\.worker\.cjs)?$',
    );
    try {
      await for (final entity in directory.list(followLinks: false)) {
        if (entity is! File ||
            !artifactPattern.hasMatch(entity.uri.pathSegments.last)) {
          continue;
        }
        try {
          final stat = await entity.stat();
          if (currentTime.difference(stat.modified) >
              const Duration(hours: 24)) {
            await entity.delete();
          }
        } catch (_) {}
      }
    } catch (_) {}
  }

  static String _newNonce() {
    final random = Random.secure();
    return List<int>.generate(
      32,
      (_) => random.nextInt(256),
    ).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  }
}

/// A line or lifecycle event from a mobile MCP worker thread.
class MobileNodeEvent {
  const MobileNodeEvent({
    required this.serverId,
    required this.kind,
    this.value,
    this.exitCode,
  });

  final String serverId;
  final String kind;
  final String? value;
  final int? exitCode;

  factory MobileNodeEvent.fromFrame(String id, Map<String, dynamic> frame) =>
      MobileNodeEvent(
        serverId: id,
        kind: frame['event'] == 'mcp.exit'
            ? 'exit'
            : frame['type'] as String? ?? 'error',
        value: frame['value'] as String?,
        exitCode: frame['code'] as int?,
      );
}

/// Decodes UTF-8 JSON-line frames while enforcing a byte limit before parsing.
@visibleForTesting
class MobileNodeFrameDecoder {
  MobileNodeFrameDecoder({this.maxFrameBytes = 1024 * 1024});

  final int maxFrameBytes;
  final List<int> _buffer = [];

  List<Map<String, dynamic>> add(List<int> bytes) {
    final frames = <Map<String, dynamic>>[];
    for (final byte in bytes) {
      if (byte == 10) {
        final line = utf8.decode(_buffer, allowMalformed: false).trim();
        _buffer.clear();
        if (line.isEmpty) continue;
        final decoded = jsonDecode(line);
        if (decoded is! Map) {
          throw const FormatException('Expected JSON object.');
        }
        frames.add(Map<String, dynamic>.from(decoded));
      } else {
        _buffer.add(byte);
        if (_buffer.length > maxFrameBytes) {
          _buffer.clear();
          throw const FormatException('Node broker frame exceeds size limit.');
        }
      }
    }
    return frames;
  }
}
