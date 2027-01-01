import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:uuid/uuid.dart' show Uuid;

import '../models/llm_account.dart';
import 'llm_connector_service.dart';
import 'personal_oauth_exchange.dart';
import 'personal_sse.dart';

class PersonalAntigravity extends PersonalCodeAssist {
  PersonalAntigravity(String id, Dio http, String secret)
      : super(id, http,
            desktopClientSecret: secret,
            personalTierIds: const {},
            fallbackProject: '');

  @override
  String get provider => 'antigravity-personal';
  @override
  Uri get authorizationEndpoint =>
      Uri.https('accounts.google.com', '/o/oauth2/v2/auth');
  @override
  String get scope => 'openid https://www.googleapis.com/auth/cloud-platform '
      'https://www.googleapis.com/auth/userinfo.email https://www.googleapis.com/auth/userinfo.profile '
      'https://www.googleapis.com/auth/cclog https://www.googleapis.com/auth/experimentsandconfigs';
}

class PersonalCodeAssist extends PersonalOAuthExchange
    implements PersonalProjectGrant, PersonalLoginInspection {
  @override
  Future<PersonalAccess> inspectLogin(
          String credential, bool Function() current) async =>
      (await _load(credential, loginActive: current)).access;

  PersonalCodeAssist(
    super.clientId,
    super.http, {
    required this.personalTierIds,
    this.desktopClientSecret = '',
    this.fallbackProject = const String.fromEnvironment(
      'STROOM_GEMINI_PERSONAL_PROJECT',
    ),
  });
  @override
  final String desktopClientSecret;
  final Set<String> personalTierIds;
  final String fallbackProject;
  static final _validProject = RegExp(r'^[a-z][a-z0-9-]{4,28}[a-z0-9]$');

  @override
  String withProject(String credential, String project) {
    if (!_validProject.hasMatch(project))
      throw const LlmAccountConnectorException();
    final grant = jsonDecode(credential) as Map<String, dynamic>;
    return jsonEncode({...grant, 'fallback_project': project});
  }

  @override
  Future<String> renewIfExpired(String credential) async {
    final renewed = await super.renewIfExpired(credential);
    final project = jsonDecode(credential)['fallback_project'];
    return project == null || renewed == credential
        ? renewed
        : withProject(renewed, project);
  }

  @override
  String get provider => 'gemini';
  static const _host = 'cloudcode-pa.googleapis.com';
  bool get _antigravity => provider == 'antigravity-personal';

  Map<String, String> _headers(String token) => {
        'Authorization': 'Bearer $token',
        if (_antigravity) 'User-Agent': kLlmAntigravityRequestUserAgent,
      };

  Future<({PersonalAccess access, String project, String token, String host})>
      _load(
    String credential, {
    bool Function()? loginActive,
  }) async {
    final grant = jsonDecode(credential);
    if (grant is! Map ||
        grant['client_id'] != clientId ||
        grant['provider'] != provider) {
      throw const LlmAccountConnectorException();
    }
    final expires = DateTime.parse(grant['expires_at']);
    final String token = grant['access_token'];
    if (!expires.isAfter(DateTime.now())) {
      throw const LlmAccountConnectorException();
    }
    final options = Options(
      headers: _headers(token),
      followRedirects: false,
    );
    final identity = await inspectResponse(http.getUri<Map>(
      Uri.https('openidconnect.googleapis.com', '/v1/userinfo'),
      options: options,
    ));
    final subject = identity.data?['sub'];
    if (identity.statusCode != 200 || subject is! String || subject.isEmpty) {
      throw const LlmAccountConnectorException();
    }
    var host = _host;
    Future<Map> post(String operation, Map data) async {
      final hosts = {
        host,
        if (_antigravity) ...[_host, 'daily-cloudcode-pa.googleapis.com']
      };
      for (final candidate in hosts) {
        if (loginActive != null && !loginActive())
          throw const LlmAccountConnectorException();
        try {
          final res = await inspectResponse(http.postUri<Map>(
            Uri.https(candidate, '/v1internal:$operation'),
            data: data,
            options: options,
          ));
          if (res.statusCode != 200 ||
              res.data == null ||
              res.data!['error'] != null) {
            throw const LlmAccountConnectorException();
          }
          host = candidate;
          return res.data!;
        } on DioException catch (error) {
          final retry =
              const {404, 502, 503, 504}.contains(error.response?.statusCode) ||
                  error.type == DioExceptionType.connectionTimeout ||
                  error.type == DioExceptionType.connectionError;
          if (!retry || candidate == hosts.last) rethrow;
        }
      }
      throw const LlmAccountConnectorException();
    }

    if (_antigravity) {
      const metadata = {'ideType': 'ANTIGRAVITY'};
      Future<Map> load() => post('loadCodeAssist', {'metadata': metadata});
      Object? projectId(Map profile) {
        final assigned = profile['cloudaicompanionProject'];
        return assigned is Map ? assigned['id'] : assigned;
      }

      final profile = await load();
      var project = projectId(profile);
      if ((project == null || project == '') && loginActive != null) {
        final allowed = profile['allowedTiers'];
        final tiers = [
          profile['paidTier'],
          if (profile['ineligibleTiers'] == null ||
              (profile['ineligibleTiers'] is List &&
                  profile['ineligibleTiers'].isEmpty))
            profile['currentTier'],
          if (allowed is List)
            ...allowed
                .whereType<Map>()
                .where((tier) => tier['isDefault'] == true),
        ];
        for (final tier in tiers.whereType<Map>()) {
          final id = tier['id'];
          if (id is! String || id.trim().isEmpty) continue;
          for (var attempt = 0; attempt < 5; attempt++) {
            if (attempt > 0)
              await Future<void>.delayed(const Duration(seconds: 3));
            if (!loginActive()) throw const LlmAccountConnectorException();
            final result = await post(
                'onboardUser', {'tier_id': id, 'metadata': metadata});
            if (result['done'] == true) break;
          }
          if (!loginActive()) throw const LlmAccountConnectorException();
          project = projectId(await load());
          break;
        }
      }
      if (project is! String || project.trim().isEmpty) {
        throw const PersonalProjectRequired();
      }
      final result = await post('fetchAvailableModels', {'project': project});
      final models = result['models'];
      final deprecated = result['deprecatedModelIds'];
      if (models is! Map) throw const LlmAccountConnectorException();
      final access = PersonalAccess(
        subject: subject,
        personalInference: true,
        expiresAt: expires,
        models: [
          for (final id in models.keys.whereType<String>())
            if (models[id] is Map &&
                !(deprecated is Map && deprecated.containsKey(id)) &&
                RegExp(r'^[a-zA-Z0-9._-]+$').hasMatch(id) &&
                !RegExp(r'(^|-)(image|embedding|tts|native-audio|live|video)(-|$)',
                        caseSensitive: false)
                    .hasMatch(id))
              LlmUpstreamModel(
                id: id,
                upstreamModelId: id,
                displayName: id,
                capabilities: const {'chat': true, 'streaming': true},
              ),
        ],
      );
      access.validate();
      return (access: access, project: project, token: token, host: host);
    }
    final fallback = grant['fallback_project'] ?? fallbackProject;
    final requested = fallback is String && _validProject.hasMatch(fallback)
        ? fallback
        : null;
    Future<Map> loadGemini() => post('loadCodeAssist', {
          if (requested != null) 'cloudaicompanionProject': requested,
          'metadata': {
            'ideType': 'IDE_UNSPECIFIED',
            'pluginType': 'GEMINI',
            if (requested != null) 'duetProject': requested,
          },
        });
    var profile = await loadGemini();
    Object? assignedProject(Map response) {
      final value = response['cloudaicompanionProject'];
      return value is Map ? value['id'] : value;
    }

    var assigned = assignedProject(profile);
    if (loginActive != null &&
        requested == null &&
        (assigned == null || assigned == '') &&
        profile['currentTier'] == null &&
        profile['paidTier'] == null &&
        (profile['ineligibleTiers'] == null ||
            (profile['ineligibleTiers'] is List &&
                profile['ineligibleTiers'].isEmpty))) {
      final allowed = profile['allowedTiers'];
      if (allowed is List) {
        for (final tier in allowed.whereType<Map>()) {
          final id = tier['id'];
          if (tier['isDefault'] != true ||
              tier['userDefinedCloudaicompanionProject'] == true ||
              id is! String ||
              id.isEmpty) continue;
          for (var i = 0; i < 5; i++) {
            if (i > 0) await Future<void>.delayed(const Duration(seconds: 2));
            if (!loginActive()) throw const LlmAccountConnectorException();
            final result = await post('onboardUser', {
              'tierId': id,
              'metadata': {
                'ideType': 'IDE_UNSPECIFIED',
                'pluginType': 'GEMINI'
              },
            });
            if (result['done'] == true) {
              final response = result['response'];
              if (response is Map) assigned = assignedProject(response);
              break;
            }
          }
          if (!loginActive()) throw const LlmAccountConnectorException();
          profile = await loadGemini();
          final refreshed = assignedProject(profile);
          if (refreshed is String && refreshed.isNotEmpty) assigned = refreshed;
          break;
        }
      }
    }
    final project = assigned == null || assigned == '' ? requested : assigned;
    // Google One credits identify the product even if the balance is zero.
    // A configured tier allowlist still applies below.
    final current = profile['currentTier'];
    final credits = current is Map ? current['availableCredits'] : null;
    final googleOne = credits is List &&
        credits.whereType<Map>().any(
              (entry) => entry['creditType'] == 'GOOGLE_ONE_AI',
            );
    final paid = profile['paidTier'] ??
        (personalTierIds.isNotEmpty || googleOne ? current : null);
    if (paid is! Map ||
        paid['id'] is! String ||
        (paid['id'] as String).trim().isEmpty ||
        (personalTierIds.isNotEmpty && !personalTierIds.contains(paid['id'])) ||
        const {
          'free-tier',
          'legacy-tier',
          'standard-tier',
        }.contains(paid['id']) ||
        paid['userDefinedCloudaicompanionProject'] == true) {
      throw const LlmAccountConnectorException();
    }
    if (project == null) throw const PersonalProjectRequired();
    if (project is! String || project.trim().isEmpty) {
      throw const LlmAccountConnectorException();
    }
    final quota = await post('retrieveUserQuota', {'project': project});
    final buckets = quota['buckets'];
    if (buckets is! List) throw const LlmAccountConnectorException();
    // Quota buckets can include models requiring a different transport.
    final incompatible = RegExp(
      r'-(embedding|tts|native-audio|live)(-|$)',
      caseSensitive: false,
    );
    final ids = buckets
        .whereType<Map>()
        .map((b) => b['modelId'])
        .whereType<String>()
        .where((id) => RegExp(r'^gemini-[a-zA-Z0-9._-]+$').hasMatch(id))
        .where((id) => !incompatible.hasMatch(id))
        .toSet();
    final access = PersonalAccess(
      subject: subject,
      personalInference: true,
      expiresAt: expires,
      models: [
        for (final id in ids)
          LlmUpstreamModel(
            id: id,
            upstreamModelId: id,
            displayName: id,
            capabilities: const {'chat': true, 'streaming': true},
          ),
      ],
    );
    access.validate();
    return (access: access, project: project, token: token, host: host);
  }

  @override
  Future<PersonalAccess> inspect(String credential) async =>
      (await _load(credential)).access;

  @override
  Future<Object> submit(
    String credential,
    String model,
    Object? body, {
    required bool stream,
    required CancelToken? cancelToken,
  }) async {
    if (!stream || body is! Map<String, dynamic>) {
      throw const LlmAccountConnectorException();
    }
    final session = await _load(credential);
    if (!session.access.models.any((m) => m.upstreamModelId == model)) {
      throw const LlmAccountConnectorException();
    }
    final bytes = personalSse(
      endpoint: Uri.https(session.host, '/v1internal:streamGenerateContent', {
        'alt': 'sse',
      }),
      openClient: () => openTurn(_headers(session.token)),
      body: {
        'project': session.project,
        if (_antigravity) ...{
          'requestType': 'agent',
          'userAgent': 'antigravity',
          'requestId': 'agent-${const Uuid().v4()}',
        },
        'model': model,
        'request': {...body}..remove('model'),
      },
      cancelToken: cancelToken,
    );
    return _unwrap(bytes);
  }

  Stream<List<int>> _unwrap(Stream<List<int>> bytes) async* {
    await for (final line
        in bytes.transform(utf8.decoder).transform(const LineSplitter())) {
      if (!line.startsWith('data:')) {
        yield utf8.encode('$line\n');
        continue;
      }
      final raw = line.substring(5).trim();
      if (raw == '[DONE]') {
        yield utf8.encode('$line\n');
        continue;
      }
      final frame = jsonDecode(raw);
      if (frame is! Map ||
          (frame['error'] == null && frame['response'] is! Map)) {
        throw const LlmAccountConnectorException();
      }
      yield utf8.encode(
        'data: ${jsonEncode(frame['error'] == null ? frame['response'] : frame)}\n',
      );
    }
  }
}
