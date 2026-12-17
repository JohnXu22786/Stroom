import 'package:dio/dio.dart';
import 'package:http/http.dart' as http;

const huggingChatBase = 'https://huggingface.co/chat';

/// Adapt http multipart requests to the account transport, without redirects.
class HuggingChatClient extends http.BaseClient {
  HuggingChatClient(this.dio, this.token, this.headers);
  final Dio dio;
  final CancelToken token;
  final Future<Map<String, String>> Function() headers;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (!request.url.toString().startsWith('$huggingChatBase/')) {
      throw const FormatException('Invalid HuggingChat destination');
    }
    final bytes = await request.finalize().toBytes();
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
    return http.StreamedResponse(response.data!.stream, response.statusCode!);
  }
}
