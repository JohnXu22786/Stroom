import 'dart:async';

import 'package:dio/dio.dart';

import '../models/llm_account.dart';
import 'amazon_q_connector.dart';

/// Builder ID uses a fixed OIDC region. The Q profile region is independent.
final class AmazonQDeviceGrant {
  final Dio _dio;
  final String _region;
  final String _oidc;
  final bool _organization;
  final bool _social;
  static const _socialHost = 'prod.us-east-1.auth.desktop.kiro.dev';
  final Map<String, String> _client;
  final String _code;
  final int _interval;
  final String userCode;
  final Uri login;
  final DateTime expiresAt;

  AmazonQDeviceGrant._(
      this._dio,
      this._region,
      this._oidc,
      this._organization,
      this._client,
      this._code,
      this._interval,
      this.userCode,
      this.login,
      this.expiresAt,
      {bool social = false})
      : _social = social;

  static String _required(Map data, String key) {
    final value = data[key];
    if (value is! String ||
        value.trim().isEmpty ||
        value.contains(RegExp(r'[\r\n]'))) {
      throw const FormatException();
    }
    return value.trim();
  }

  static Future<Map> _request(Dio dio, String oidc, String path, Object body,
      [CancelToken? cancel]) async {
    final response = await dio.postUri<Object?>(
      Uri.https('oidc.$oidc.amazonaws.com', path),
      data: body,
      cancelToken: cancel,
      options: Options(
        contentType: Headers.jsonContentType,
        followRedirects: false,
        validateStatus: (status) =>
            status == 200 || (path == '/token' && status == 400),
      ),
    );
    final data = response.data;
    if (data is! Map || (response.statusCode != 200 && data['error'] == null)) {
      throw const FormatException();
    }
    return data;
  }

  static Future<Map> _socialRequest(
      Dio dio, String action, Map<String, String> fields,
      [CancelToken? cancel]) async {
    final response = await dio.postUri<Object?>(
      Uri.https(_socialHost, '/oauth/device/$action'),
      data: {'clientId': 'kiro-cli', ...fields},
      cancelToken: cancel,
      options: Options(
        contentType: Headers.jsonContentType,
        followRedirects: false,
        validateStatus: (status) =>
            status == 200 || (action == 'poll' && status == 400),
      ),
    );
    final data = response.data;
    if (data is! Map) throw const FormatException();
    final progress = data['error'] ?? data['status'];
    if (action == 'poll' &&
        const {'authorization_pending', 'slow_down'}.contains(progress)) {
      return {'error': progress};
    }
    if (response.statusCode != 200 || data['error'] != null)
      throw const FormatException();
    return data;
  }

  static Future<AmazonQDeviceGrant> begin(Dio dio, Object? region,
      {Object? startUrl, Object? oidcRegion, Object? socialProvider}) async {
    if (region is! String ||
        !AmazonQConnector.supportedProfileRegions.contains(region)) {
      throw const FormatException();
    }
    if (socialProvider != null) {
      if (startUrl != null ||
          oidcRegion != null ||
          !const {'google', 'github'}.contains(socialProvider)) {
        throw const FormatException();
      }
      final data = await _socialRequest(dio, 'authorization', {
        'loginProvider': socialProvider == 'google' ? 'Google' : 'Github',
      });
      final uri = Uri.parse(_required(data, 'verificationUriComplete'));
      final lifetime = data['expiresInMilliseconds'] ?? 300000;
      final delay = data['intervalInMilliseconds'] ?? 5000;
      if (uri.scheme != 'https' ||
          uri.port != 443 ||
          uri.userInfo.isNotEmpty ||
          !(uri.host == 'kiro.dev' || uri.host.endsWith('.kiro.dev')) ||
          lifetime is! int ||
          lifetime <= 0 ||
          lifetime > 3600000 ||
          delay is! int ||
          delay <= 0 ||
          delay >= lifetime) {
        throw const FormatException();
      }
      return AmazonQDeviceGrant._(
          dio,
          region,
          '',
          false,
          const {},
          _required(data, 'deviceCode'),
          (delay + 999) ~/ 1000,
          data['userCode'] == null ? '' : _required(data, 'userCode'),
          uri,
          DateTime.now().toUtc().add(Duration(milliseconds: lifetime)),
          social: true);
    }
    final organization = startUrl != null;
    if (organization &&
        (startUrl is! String ||
            !RegExp(r'^https://[a-z0-9-]+\.awsapps\.com/start/?$')
                .hasMatch(startUrl))) {
      throw const FormatException();
    }
    final oidc = AmazonQConnector.oidcRegion(organization ? oidcRegion : null);
    final registration = await _request(
        dio, oidc, '/client/register', AmazonQConnector.builderRegistration);
    final client = {
      'clientId': _required(registration, 'clientId'),
      'clientSecret': _required(registration, 'clientSecret'),
    };
    final data = await _request(dio, oidc, '/device_authorization', {
      ...client,
      'startUrl': startUrl ?? 'https://view.awsapps.com/start',
    });
    final uri = Uri.parse(_required(data, 'verificationUri'));
    final seconds = data['expiresIn'];
    final interval = data['interval'] ?? 5;
    final builder = uri.host ==
            (organization
                ? Uri.parse(startUrl as String).host
                : 'view.awsapps.com') &&
        const {'/start', '/start/'}.contains(uri.path) &&
        uri.fragment == '/device';
    final sso = uri.host == 'device.sso.$oidc.amazonaws.com' &&
        (uri.path.isEmpty || uri.path == '/') &&
        !uri.hasFragment;
    if (uri.scheme != 'https' ||
        uri.port != 443 ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        !(builder || sso) ||
        seconds is! int ||
        seconds <= 0 ||
        seconds > 3600 ||
        interval is! int ||
        interval < 1 ||
        interval > seconds) {
      throw const FormatException();
    }
    return AmazonQDeviceGrant._(
        dio,
        region,
        oidc,
        organization,
        client,
        _required(data, 'deviceCode'),
        interval,
        _required(data, 'userCode'),
        uri,
        DateTime.now().toUtc().add(Duration(seconds: seconds)));
  }

  Future<({Map<String, dynamic> bundle, List<LlmUpstreamModel> models})>
      complete(
    CancelToken cancel,
  ) async {
    var interval = _interval;
    while (!cancel.isCancelled && DateTime.now().isBefore(expiresAt)) {
      await Future.any<void>([
        Future<void>.delayed(Duration(seconds: interval)),
        cancel.whenCancel.then<void>((_) {}),
      ]);
      if (cancel.isCancelled || !DateTime.now().isBefore(expiresAt)) break;
      final data = _social
          ? await _socialRequest(_dio, 'poll', {'deviceCode': _code}, cancel)
          : await _request(
              _dio,
              _oidc,
              '/token',
              {
                ..._client,
                'deviceCode': _code,
                'grantType': 'urn:ietf:params:oauth:grant-type:device_code',
              },
              cancel);
      if (data['error'] == 'authorization_pending') continue;
      if (data['error'] == 'slow_down') {
        interval += 5;
        continue;
      }
      if (cancel.isCancelled || !DateTime.now().isBefore(expiresAt)) break;
      final ttl = data['expiresIn'] ?? (_social ? 3600 : null);
      if (data['error'] != null || ttl is! int || ttl <= 0) break;
      final token = _required(data, 'accessToken');
      final bundle = <String, dynamic>{
        ..._client,
        if (!_social) 'oidcRegion': _oidc,
        'authMethod':
            _social ? 'imported' : (_organization ? 'idc' : 'builder-id'),
        'access_token': token,
        'refresh_token': _required(data, 'refreshToken'),
        'expires_at': DateTime.now()
            .toUtc()
            .add(Duration(seconds: ttl))
            .toIso8601String(),
      };
      final profile = _social && data['profileArn'] != null
          ? _required(data, 'profileArn')
          : await _findProfile(token, cancel);
      if (cancel.isCancelled) break;
      if (profile != null) bundle['profileArn'] = profile;
      final response = await _dio.getUri<Object?>(
        AmazonQConnector.modelsUri(_region, profileArn: profile),
        options: Options(
            headers: {'Authorization': 'Bearer $token'},
            followRedirects: false),
        cancelToken: cancel,
      );
      final models = AmazonQConnector.parseModels(response.data);
      if (models.isEmpty || cancel.isCancelled) break;
      return (bundle: bundle, models: models);
    }
    throw const FormatException();
  }

  // Builder ID can also grant access without a named profile.
  Future<String?> _findProfile(String token, CancelToken cancel) async {
    try {
      final response = await _dio.postUri<Object?>(
        AmazonQConnector.chatUri(_region, kiro: true).replace(path: '/'),
        data: const {'maxResults': 10},
        options: Options(
          headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
            'x-amz-target': 'AmazonCodeWhispererService.ListAvailableProfiles',
          },
          contentType: 'application/x-amz-json-1.0',
          followRedirects: false,
          receiveTimeout: const Duration(seconds: 10),
        ),
        cancelToken: cancel,
      );
      final data = response.data;
      final profiles = data is Map ? data['profiles'] : null;
      if (profiles is! List) return null;
      String? first;
      for (final profile in profiles.whereType<Map>()) {
        final arn = profile['arn'];
        if (arn is! String) continue;
        try {
          if (AmazonQConnector.profileRegion(arn) == _region) return arn;
          first ??= arn;
        } on FormatException {
          continue;
        }
      }
      return first;
    } on DioException catch (error) {
      if (cancel.isCancelled ||
          error.response?.statusCode == 401 ||
          error.response?.statusCode == 429) rethrow;
      return null;
    }
  }
}
