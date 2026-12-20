import 'dart:async';

import 'package:dio/dio.dart';

/// Cancel a pending read even when the transport emits no further chunks.
Stream<T> cancellableResponse<T>(Stream<T> source, CancelToken? token) async* {
  if (token == null) {
    yield* source;
    return;
  }
  final chunks = StreamIterator(source);
  final cancellation = token.whenCancel.asStream().listen((_) {
    // Preserve cancellation if the transport also fails during close.
    unawaited(chunks.cancel().catchError((Object _) {}));
  });
  try {
    while (await chunks.moveNext()) {
      if (token.isCancelled) throw token.cancelError!;
      yield chunks.current;
    }
    if (token.isCancelled) throw token.cancelError!;
  } finally {
    await cancellation.cancel();
    await chunks.cancel();
  }
}

class LlmConnectorRequestCancelled implements Exception {
  const LlmConnectorRequestCancelled();

  @override
  String toString() => 'LLM connector request was cancelled.';
}
