import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'assistant_catalog_transport.dart';
import '../models/assistant.dart';
import '../models/remote_assistant_catalog.dart';

const String kOfficialAssistantCatalogUrl =
    'https://raw.githubusercontent.com/JohnXu22786/stroom-prompts/main/official_assistants/catalog.json';
const String kDefaultAssistantCatalogUrl = String.fromEnvironment(
  'STROOM_ASSISTANT_CATALOG_URL',
  defaultValue: kOfficialAssistantCatalogUrl,
);
const int _maxCatalogBytes = 1024 * 1024;
const Duration _defaultCatalogRequestTimeout = Duration(seconds: 15);
const String _catalogCachePrefix = 'assistant_catalog_cache_';

class DownloadedRemoteAssistant {
  final RemoteAssistantCatalogEntry? catalogEntry;
  final RemoteAssistantDefinition definition;
  final String fileUrl;
  final String sha256;
  final String format;

  const DownloadedRemoteAssistant({
    required this.catalogEntry,
    required this.definition,
    required this.fileUrl,
    required this.sha256,
    required this.format,
  });
}

/// Catalog entries are scoped to their catalog URL; direct imports are scoped
/// to the actual file URL so unrelated sources may safely reuse an ID.
bool isSameRemoteAssistantSource(
  Assistant assistant, {
  required String assistantId,
  required String? catalogUrl,
  String? fileUrl,
}) {
  if (assistant.remoteAssistantId != assistantId) return false;
  if (catalogUrl != null) return assistant.remoteCatalogUrl == catalogUrl;
  return assistant.remoteCatalogUrl == null &&
      assistant.remoteFileUrl == fileUrl;
}

/// Fetches Stroom catalogs and assistant definitions. It intentionally accepts
/// only HTTPS and keeps catalog entries on the catalog's origin.
class AssistantCatalogService {
  static final Map<String, Future<RemoteAssistantCatalog>> _catalogRequests =
      {};

  AssistantCatalogService()
      : _addressLookup = null,
        _requestTimeout = _defaultCatalogRequestTimeout,
        _enforceOfficialWebSource = kIsWeb,
        _client = createAssistantCatalogClient(
          lookup: lookupAssistantCatalogAddresses,
          isBlockedAddress: _isLocalHost,
        );

  /// Creates a service with test transports; production callers should use the
  /// guarded default constructor.
  AssistantCatalogService.testing({
    required http.Client client,
    required AssistantCatalogAddressLookup addressLookup,
    Duration requestTimeout = _defaultCatalogRequestTimeout,
    bool enforceOfficialWebSource = false,
  })  : _client = client,
        _addressLookup = addressLookup,
        _requestTimeout = requestTimeout,
        _enforceOfficialWebSource = enforceOfficialWebSource;

  final http.Client _client;
  final AssistantCatalogAddressLookup? _addressLookup;
  final Duration _requestTimeout;
  final bool _enforceOfficialWebSource;

  void close() => _client.close();

  Future<RemoteAssistantCatalog> fetchCatalog(String catalogUrl) {
    final key = catalogUrl.trim();
    if (_enforceOfficialWebSource && !_isOfficialCatalogUrl(key)) {
      return Future.error(const FormatException(
        'Web catalog refresh is limited to the official catalog.',
      ));
    }
    final existing = _catalogRequests[key];
    if (existing != null) return existing;
    final request = _fetchCatalog(key).then((fetched) async {
      try {
        final preferences = await SharedPreferences.getInstance();
        await preferences.setString(_catalogCacheKey(key), fetched.source);
      } catch (_) {
        // A valid network response remains usable when local storage is full.
      }
      return fetched.catalog;
    });
    _catalogRequests[key] = request;
    unawaited(
      request.then<void>(
        (_) {
          _catalogRequests.remove(key);
        },
        onError: (Object _, StackTrace _) {
          _catalogRequests.remove(key);
        },
      ),
    );
    return request;
  }

  Future<RemoteAssistantCatalog?> loadCachedCatalog(String catalogUrl) async {
    if (_enforceOfficialWebSource &&
        !_isOfficialCatalogUrl(catalogUrl.trim())) {
      return null;
    }
    try {
      final preferences = await SharedPreferences.getInstance();
      final source = preferences.getString(_catalogCacheKey(catalogUrl.trim()));
      return source == null ? null : RemoteAssistantCatalog.parse(source);
    } catch (_) {
      return null;
    }
  }

  Future<({RemoteAssistantCatalog catalog, String source})> _fetchCatalog(
    String catalogUrl,
  ) async {
    final uri = _validateHttpsUri(catalogUrl);
    final bytes = await _getBytes(
      uri,
      expectedOrigin: uri,
      timeoutMessage:
          'Catalog request timed out. Check the connection and retry.',
    );
    final source = utf8.decode(bytes, allowMalformed: false);
    final catalog = RemoteAssistantCatalog.parse(source);
    return (catalog: catalog, source: source);
  }

  static String _catalogCacheKey(String source) =>
      '$_catalogCachePrefix${sha256.convert(utf8.encode(source))}';

  static bool _isOfficialCatalogUrl(String value) =>
      Uri.tryParse(value.trim()) == Uri.parse(kOfficialAssistantCatalogUrl);

  Future<DownloadedRemoteAssistant> fetchCatalogEntry({
    required String catalogUrl,
    required RemoteAssistantCatalogEntry entry,
  }) async {
    if (_enforceOfficialWebSource && !_isOfficialCatalogUrl(catalogUrl)) {
      throw const FormatException(
        'Web downloads are limited to the official catalog.',
      );
    }
    final catalogUri = _validateHttpsUri(catalogUrl);
    final fileReference = Uri.parse(entry.file);
    if (fileReference.hasScheme ||
        fileReference.hasAuthority ||
        entry.file.startsWith('/')) {
      throw const FormatException('Catalog file must be a relative path.');
    }
    final fileUri = catalogUri.resolveUri(fileReference);
    if (!_sameOrigin(catalogUri, fileUri)) {
      throw const FormatException('Catalog files must use the catalog origin.');
    }
    final bytes = await _getBytes(fileUri, expectedOrigin: catalogUri);
    final actualHash = sha256.convert(bytes).toString();
    final source = utf8.decode(bytes, allowMalformed: false);
    final definition = RemoteAssistantDefinition.parse(
      source,
      format: entry.format,
      sourceKey: catalogUri.toString(),
    );
    _validateCatalogMatch(entry, definition);
    return DownloadedRemoteAssistant(
      catalogEntry: entry,
      definition: definition,
      fileUrl: fileUri.toString(),
      sha256: actualHash,
      format: entry.format,
    );
  }

  Future<DownloadedRemoteAssistant> fetchDirectAssistant(String url) async {
    if (_enforceOfficialWebSource) {
      throw const FormatException(
        'Direct assistant imports are unavailable in the web release.',
      );
    }
    final uri = _validateHttpsUri(url);
    final bytes = await _getBytes(uri, expectedOrigin: uri);
    final source = utf8.decode(bytes, allowMalformed: false);
    final format = _formatForUri(uri, source);
    final definition = RemoteAssistantDefinition.parse(
      source,
      format: format,
      sourceKey: uri.toString(),
    );
    return DownloadedRemoteAssistant(
      catalogEntry: null,
      definition: definition,
      fileUrl: uri.toString(),
      sha256: sha256.convert(bytes).toString(),
      format: format,
    );
  }

  Future<List<int>> _getBytes(
    Uri uri, {
    Uri? expectedOrigin,
    String timeoutMessage =
        'Assistant download timed out. Check the connection and retry.',
  }) {
    final abortTrigger = Completer<void>();
    return _getBytesRequest(
      uri,
      expectedOrigin: expectedOrigin,
      abortTrigger: abortTrigger.future,
    ).timeout(
      _requestTimeout,
      onTimeout: () {
        abortTrigger.complete();
        throw TimeoutException(timeoutMessage, _requestTimeout);
      },
    );
  }

  Future<List<int>> _getBytesRequest(
    Uri uri, {
    Uri? expectedOrigin,
    required Future<void> abortTrigger,
  }) async {
    var requestUri = uri;
    for (var redirectCount = 0;; redirectCount++) {
      final lookup = _addressLookup;
      if (lookup != null) {
        final addresses = await lookup(requestUri.host);
        if (addresses.isEmpty || addresses.any(_isLocalHost)) {
          throw const FormatException(
            'Assistant host resolved to a blocked network address.',
          );
        }
      }
      final request = http.AbortableRequest(
        'GET',
        requestUri,
        abortTrigger: abortTrigger,
      )
        ..followRedirects = false
        ..headers.addAll(const {
          'Accept':
              'application/json, application/yaml, text/markdown, text/plain',
        });
      final response = await _client.send(request);
      if (_isRedirect(response.statusCode)) {
        await _cancelBody(response.stream);
        if (_enforceOfficialWebSource) {
          throw const FormatException(
            'Web assistant downloads do not follow redirects.',
          );
        }
        if (redirectCount >= 5) {
          throw const FormatException('Too many assistant download redirects.');
        }
        final location = response.headers['location'];
        if (location == null || location.trim().isEmpty) {
          throw const FormatException(
            'Assistant download redirect is missing its location.',
          );
        }
        final redirectUri = requestUri.resolve(location);
        _validateHttpsUri(redirectUri.toString());
        if (expectedOrigin != null &&
            !_sameOrigin(expectedOrigin, redirectUri)) {
          throw const FormatException(
            'HTTPS redirects must stay on the same origin.',
          );
        }
        requestUri = redirectUri;
        continue;
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await _cancelBody(response.stream);
        throw FormatException(
          'Download failed with HTTP ${response.statusCode}.',
        );
      }
      return _readBoundedBody(response.stream);
    }
  }

  Future<List<int>> _readBoundedBody(Stream<List<int>> stream) async {
    final iterator = StreamIterator<List<int>>(stream);
    final bytes = BytesBuilder(copy: false);
    var length = 0;
    var streamCompleted = false;
    try {
      while (await iterator.moveNext()) {
        final chunk = iterator.current;
        if (chunk.length > _maxCatalogBytes - length) {
          throw const FormatException(
            'Remote assistant files may not exceed 1 MiB.',
          );
        }
        bytes.add(chunk);
        length += chunk.length;
      }
      streamCompleted = true;
      return bytes.takeBytes();
    } finally {
      if (!streamCompleted) await iterator.cancel();
    }
  }

  Future<void> _cancelBody(Stream<List<int>> stream) async {
    await stream.listen((_) {}, onError: (_) {}).cancel();
  }

  static bool _isRedirect(int statusCode) =>
      statusCode == 301 ||
      statusCode == 302 ||
      statusCode == 303 ||
      statusCode == 307 ||
      statusCode == 308;

  static Uri _validateHttpsUri(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        _isLocalHost(uri.host)) {
      throw const FormatException(
        'Assistant URLs must be absolute HTTPS URLs.',
      );
    }
    return uri;
  }

  static bool _isLocalHost(String rawHost) {
    var host = rawHost.toLowerCase().replaceAll('[', '').replaceAll(']', '');
    if (host.endsWith('.')) {
      host = host.substring(0, host.length - 1);
    }
    if (host == 'localhost' ||
        host.endsWith('.localhost') ||
        host.endsWith('.local') ||
        host.endsWith('.internal') ||
        host.endsWith('.test')) {
      return true;
    }
    final bytes = _parseIpAddress(host);
    if (bytes == null) {
      // Reject malformed numeric and IPv6-looking literals rather than
      // letting alternate parser spellings reach the HTTP client.
      return host.contains(':') ||
          RegExp(
            r'^(?:0x[0-9a-f]+|[0-9]+)(?:\.(?:0x[0-9a-f]+|[0-9]+))*$',
            caseSensitive: false,
          ).hasMatch(host);
    }
    if (bytes.length == 4) return _isPrivateIpv4(bytes);
    if (bytes.length != 16) return true;

    // IPv4-mapped IPv6 addresses use the same private-range policy as IPv4.
    final isIpv4Mapped = bytes.take(10).every((byte) => byte == 0) &&
        bytes[10] == 0xff &&
        bytes[11] == 0xff;
    if (isIpv4Mapped) return _isPrivateIpv4(bytes.sublist(12));

    final isIpv4Compatible = bytes.take(12).every((byte) => byte == 0);
    if (isIpv4Compatible) return true;

    final isNat64LocalUse = bytes[0] == 0x00 &&
        bytes[1] == 0x64 &&
        bytes[2] == 0xff &&
        bytes[3] == 0x9b &&
        bytes[4] == 0x00 &&
        bytes[5] == 0x01;
    if (isNat64LocalUse) return true;

    final isNat64WellKnown = bytes[0] == 0x00 &&
        bytes[1] == 0x64 &&
        bytes[2] == 0xff &&
        bytes[3] == 0x9b &&
        bytes.skip(4).take(8).every((byte) => byte == 0);
    if (isNat64WellKnown) return _isPrivateIpv4(bytes.sublist(12));

    // Teredo and 6to4 route through transition relays.
    final isTeredo =
        bytes[0] == 0x20 && bytes[1] == 0x01 && bytes[2] == 0 && bytes[3] == 0;
    final isSixToFour = bytes[0] == 0x20 && bytes[1] == 0x02;
    if (isTeredo || isSixToFour) return true;

    // ISATAP interface identifiers carry IPv4 in their final 32 bits.
    final isIsatap =
        (bytes[8] == 0 && bytes[9] == 0 || bytes[8] == 0x02 && bytes[9] == 0) &&
            bytes[10] == 0x5e &&
            bytes[11] == 0xfe;
    if (isIsatap && _isPrivateIpv4(bytes.sublist(12))) return true;

    final isUnspecified = bytes.every((byte) => byte == 0);
    final isLoopback =
        bytes.take(15).every((byte) => byte == 0) && bytes[15] == 1;
    final isUniqueLocal = bytes[0] & 0xfe == 0xfc;
    final isLinkLocal = bytes[0] == 0xfe && bytes[1] & 0xc0 == 0x80;
    final isSiteLocal = bytes[0] == 0xfe && bytes[1] & 0xc0 == 0xc0;
    final isMulticast = bytes[0] == 0xff;
    final isNonGlobalUnicast = (bytes[0] & 0xe0) != 0x20;
    final isDiscardOnly = bytes[0] == 0x01 &&
        bytes[1] == 0x00 &&
        bytes.skip(2).take(6).every((byte) => byte == 0);
    final isIetfProtocolAssignment =
        bytes[0] == 0x20 && bytes[1] == 0x01 && bytes[2] & 0xfe == 0;
    final isDocumentation = bytes[0] == 0x20 &&
        bytes[1] == 0x01 &&
        bytes[2] == 0x0d &&
        bytes[3] == 0xb8;
    final isDocumentation3fff =
        bytes[0] == 0x3f && bytes[1] == 0xff && bytes[2] & 0xf0 == 0;
    final isSegmentRouting = bytes[0] == 0x5f && bytes[1] == 0x00;
    return isNonGlobalUnicast ||
        isUnspecified ||
        isLoopback ||
        isUniqueLocal ||
        isLinkLocal ||
        isSiteLocal ||
        isMulticast ||
        isDiscardOnly ||
        isIetfProtocolAssignment ||
        isDocumentation ||
        isDocumentation3fff ||
        isSegmentRouting;
  }

  static bool _isPrivateIpv4(List<int> octets) =>
      octets[0] == 0 ||
      octets[0] == 10 ||
      octets[0] == 127 ||
      octets[0] >= 224 ||
      (octets[0] == 169 && octets[1] == 254) ||
      (octets[0] == 172 && octets[1] >= 16 && octets[1] <= 31) ||
      (octets[0] == 192 && octets[1] == 168) ||
      (octets[0] == 100 && octets[1] >= 64 && octets[1] <= 127) ||
      (octets[0] == 192 && octets[1] == 0 && octets[2] == 0) ||
      (octets[0] == 192 && octets[1] == 0 && octets[2] == 2) ||
      (octets[0] == 192 && octets[1] == 88 && octets[2] == 99) ||
      (octets[0] == 198 && (octets[1] == 18 || octets[1] == 19)) ||
      (octets[0] == 198 && octets[1] == 51 && octets[2] == 100) ||
      (octets[0] == 203 && octets[1] == 0 && octets[2] == 113);

  static List<int>? _parseIpAddress(String host) {
    if (!host.contains(':')) return _parseIpv4(host);

    final compressionIndex = host.indexOf('::');
    if (compressionIndex >= 0 &&
        host.indexOf('::', compressionIndex + 2) >= 0) {
      return null;
    }
    final leftText =
        compressionIndex < 0 ? host : host.substring(0, compressionIndex);
    final rightText =
        compressionIndex < 0 ? '' : host.substring(compressionIndex + 2);
    final left = _parseIpv6Groups(leftText);
    final right = _parseIpv6Groups(rightText);
    if (left == null || right == null) return null;
    final groupCount = left.length + right.length;
    if ((compressionIndex < 0 && groupCount != 8) ||
        (compressionIndex >= 0 && groupCount >= 8)) {
      return null;
    }
    final groups = [
      ...left,
      if (compressionIndex >= 0) ...List<int>.filled(8 - groupCount, 0),
      ...right,
    ];
    return [
      for (final group in groups) ...[group >> 8, group & 0xff],
    ];
  }

  static List<int>? _parseIpv6Groups(String section) {
    if (section.isEmpty) return const [];
    final parts = section.split(':');
    final groups = <int>[];
    for (var index = 0; index < parts.length; index++) {
      final part = parts[index];
      if (part.isEmpty) return null;
      if (part.contains('.')) {
        if (index != parts.length - 1) return null;
        final ipv4 = _parseIpv4(part);
        if (ipv4 == null) return null;
        groups
          ..add((ipv4[0] << 8) | ipv4[1])
          ..add((ipv4[2] << 8) | ipv4[3]);
        continue;
      }
      if (part.length > 4 || !RegExp(r'^[0-9a-fA-F]+$').hasMatch(part)) {
        return null;
      }
      groups.add(int.parse(part, radix: 16));
    }
    return groups;
  }

  static List<int>? _parseIpv4(String host) {
    final parts = host.split('.');
    if (parts.length != 4) return null;
    final octets = <int>[];
    for (final part in parts) {
      if (part.isEmpty ||
          (part.length > 1 && part.startsWith('0')) ||
          !RegExp(r'^\d+$').hasMatch(part)) {
        return null;
      }
      final octet = int.tryParse(part);
      if (octet == null || octet > 255) return null;
      octets.add(octet);
    }
    return octets;
  }

  static bool _sameOrigin(Uri a, Uri b) =>
      a.scheme == b.scheme &&
      a.host.toLowerCase() == b.host.toLowerCase() &&
      a.port == b.port;

  static String _formatForUri(Uri uri, String source) {
    final path = uri.path.toLowerCase();
    if (path.endsWith('.json')) return 'stroom-json-v1';
    if (path.endsWith('.yaml') || path.endsWith('.yml'))
      return 'stroom-yaml-v1';
    if (path.endsWith('.md') || path.endsWith('.markdown')) {
      return kRemoteAssistantMarkdownFormat;
    }
    final trimmed = source.trimLeft();
    if (trimmed.startsWith('{')) return 'stroom-json-v1';
    if (RegExp(r'^---\r?\n[\s\S]*?\r?\n---\r?\n').hasMatch(trimmed)) {
      return kRemoteAssistantMarkdownFormat;
    }
    return 'stroom-yaml-v1';
  }

  static void _validateCatalogMatch(
    RemoteAssistantCatalogEntry entry,
    RemoteAssistantDefinition definition,
  ) {
    if (entry.id != definition.id ||
        entry.name != definition.name ||
        entry.version != definition.version ||
        entry.description != definition.description ||
        entry.emoji != definition.emoji) {
      throw const FormatException(
        'Catalog metadata does not match assistant file.',
      );
    }
  }
}
