part of 'chat_service_tools_test.dart';

void chatServiceToolsGroup3() {
  group('MCP tool cancellation', () {
    test('chat stop cancels only its active MCP request', () async {
      final callStarted = Completer<void>();
      final notificationSent = Completer<void>();
      String? cancelledRequestId;
      final client = McpClient(
        config: McpServerConfig.sse(
          name: 'Chat test MCP',
          url: 'https://example.invalid/mcp',
        ),
        postLines: (url, headers, body,
            {cancelToken, onResponseHeaders}) async* {
          final request = jsonDecode(body) as Map<String, dynamic>;
          final method = request['method'];
          if (method == 'tools/call') {
            if (!callStarted.isCompleted) callStarted.complete();
            await cancelToken!.whenCancel;
            return;
          }
          if (method == 'notifications/cancelled') {
            cancelledRequestId = (request['params']
                as Map<String, dynamic>)['requestId'] as String?;
            if (!notificationSent.isCompleted) notificationSent.complete();
            return;
          }
          final result = switch (method) {
            'initialize' => {
                'protocolVersion': '2024-11-05',
                'serverInfo': {'name': 'Chat test MCP'},
              },
            'tools/list' => {
                'tools': [
                  {
                    'name': 'lookup',
                    'inputSchema': {'type': 'object'}
                  },
                ],
              },
            _ => <String, dynamic>{},
          };
          yield jsonEncode({
            'jsonrpc': '2.0',
            'id': request['id'],
            'result': result,
          });
        },
      );
      final manager = McpClientManager()..addClient('Chat test MCP', client);
      final previousManager = ChatService.mcpClientManager;
      ChatService.setMcpClientManager(manager);
      addTearDown(() {
        manager.disposeAll();
        ChatService.setMcpClientManager(previousManager ?? manager);
      });
      await client.connect();
      await client.discoverTools();
      manager.routeToolsToClient('Chat test MCP', ['lookup']);

      final service = ChatService(
        provider: _MockToolCallProvider([
          [
            {
              'id': 'chat_mcp_call',
              'type': 'function',
              'function': {
                'name': 'lookup',
                'arguments': '{"query":"notes"}',
              },
            },
          ],
        ]),
        modelConfig: _createMockModelConfig(),
      );
      final stream = service.sendStreamWithTools('lookup', history: []);
      final streamEnded = Completer<void>();
      final subscription = stream.listen((_) {}, onDone: () {
        if (!streamEnded.isCompleted) streamEnded.complete();
      });
      await callStarted.future.timeout(const Duration(seconds: 2));
      service.cancel();
      await notificationSent.future.timeout(const Duration(seconds: 2));
      await streamEnded.future.timeout(const Duration(seconds: 2));
      expect(cancelledRequestId, isNotEmpty);
      expect(client.isDisposed, isFalse);
      await subscription.cancel();
    });
  });

  group('Tool definition format per DeepSeek spec', () {
    test('tool definition JSON follows DeepSeek non-thinking mode spec', () {
      final toolDef = ToolDefinition(
        name: 'get_weather',
        description:
            'Get weather of a location, the user should supply a location first.',
        parameters: {
          'type': 'object',
          'properties': {
            'location': {
              'type': 'string',
              'description': 'The city and state, e.g. San Francisco, CA',
            },
          },
          'required': ['location'],
        },
      );

      final json = toolDef.toJson();

      expect(json, containsPair('type', 'function'));
      expect(json['function'], containsPair('name', 'get_weather'));
      expect(json['function'], containsPair('description', isA<String>()));
      expect(json['function'], containsPair('parameters', isA<Map>()));
    });
  });
}
