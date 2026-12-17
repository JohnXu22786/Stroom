import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/ai_gateway/realtime_channel_io.dart';

void main() {
  for (final status in [101, 301, 302, 303, 307, 308, 401]) {
    test('native handshake handles $status on the original endpoint', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final paths = <String>[];
      server.listen((request) async {
        paths.add(request.uri.path);
        expect(request.headers.value('authorization'), 'Bearer mock');
        if (status == 101) {
          final socket = await WebSocketTransformer.upgrade(request);
          socket.add('ready');
          await socket.close();
        } else if (request.uri.path == '/start' && status != 401) {
          await request.response.redirect(Uri.parse('/other'), status: status);
        } else {
          request.response.statusCode = 401;
          await request.response.close();
        }
      });
      final connection = await connectRealtimeChannel(
        Uri.parse('ws://127.0.0.1:${server.port}/start'),
        {'Authorization': 'Bearer mock'},
        const Duration(seconds: 3),
        followRedirects: false,
      );
      addTearDown(connection.abort);
      if (status == 101) {
        await connection.channel.ready;
        expect(await connection.channel.stream.first, 'ready');
      } else {
        connection.channel.stream.listen(null, onError: (Object _) {});
        await expectLater(
          connection.channel.ready,
          throwsA(
            predicate<Object>(
              (e) => connection.handshakeStatusCode(e) == status,
            ),
          ),
        );
      }
      expect(paths, ['/start']);
    });
  }
}
