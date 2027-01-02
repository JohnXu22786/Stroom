import 'package:dio/dio.dart';
import 'package:http/http.dart' as http;

const huggingChatBase = 'https://huggingface.co/chat';

/// Adapt http multipart requests to the account transport, without redirects.
class HuggingChatClient extends http.BaseClient {
  HuggingChatClient(this.dio, this.token, this.headers, {this.onUnauthorized});
  final void Function()? onUnauthorized;
  final Dio dio;
  final CancelToken token;
  final Future<Map<String, String>> Function() headers;

  Future<void> cleanup(String thread) async {
    if (!RegExp(r'^[0-9a-fA-F]{24}$').hasMatch(thread)) return;
    final cleanupToken = CancelToken();
    try {
      await _delete(thread, cleanupToken).timeout(const Duration(seconds: 5));
    } finally {
      cleanupToken.cancel();
    }
  }

  Future<void> _delete(String thread, CancelToken cleanupToken) async {
    final current = await headers();
    if (cleanupToken.isCancelled) return;
    await dio.delete<void>(
      '$huggingChatBase/api/v2/conversations/$thread',
      options: Options(headers: current, followRedirects: false),
      cancelToken: cleanupToken,
    );
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (!request.url.toString().startsWith('$huggingChatBase/')) {
      throw const FormatException('Invalid HuggingChat destination');
    }
    final bytes = await request.finalize().toBytes();
    try {
      final response = await dio.requestUri<ResponseBody>(
        request.url,
        data: bytes.isEmpty ? null : bytes,
        cancelToken: token,
        options: Options(
          method: request.method,
          followRedirects: false,
          responseType: ResponseType.stream,
          headers: {...request.headers, ...await headers()},
          validateStatus: (status) =>
              status != null && status >= 200 && status < 300,
        ),
      );
      // An interceptor can resolve a response without running validateStatus.
      final status = response.statusCode;
      if (status == null || status < 200 || status >= 300) {
        await response.data?.stream.listen(null).cancel();
        throw DioException(
            requestOptions: response.requestOptions, response: response);
      }
      return http.StreamedResponse(response.data!.stream, status);
    } on DioException catch (error) {
      if (error.response?.statusCode == 401) onUnauthorized?.call();
      rethrow;
    }
  }
}
