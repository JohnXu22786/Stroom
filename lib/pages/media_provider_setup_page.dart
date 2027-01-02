import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:stroom/feedback/stroom_feedback.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/widgets/provider_surfaces/provider_surfaces.dart';

import '../providers/provider_config.dart';
import '../services/connectivity_test_service.dart';
import 'provider_settings_panel.dart';

@immutable
class MediaProviderPreset {
  const MediaProviderPreset({
    required this.id,
    required this.name,
    required this.host,
    required this.endpointType,
    required this.credentialConnector,
  });

  final String id;
  final String name;
  final String host;
  final String endpointType;
  final String credentialConnector;
}

/// Paths shared with the production OCR, ASR, and TTS request builders.
String mediaModuleEndpointPath(String providerType) => switch (providerType) {
      'ocr' => '/v1/chat/completions',
      'asr' => '/v1/audio/transcriptions',
      'tts' => '/v1/audio/speech',
      _ => throw ArgumentError.value(providerType, 'providerType'),
    };

Future<MediaProviderPreset?> showMediaProviderSetup({
  required BuildContext context,
  required String providerType,
}) {
  mediaModuleEndpointPath(providerType);
  return Navigator.push<MediaProviderPreset>(
    context,
    MaterialPageRoute(
      builder: (_) => _MediaProviderDirectory(providerType: providerType),
    ),
  );
}

Future<ProviderConfigItem?> showMediaProviderConfigEditor({
  required BuildContext context,
  required String entryId,
  required String providerType,
  String? configId,
  MediaProviderPreset? preset,
}) =>
    Navigator.push<ProviderConfigItem>(
      context,
      MaterialPageRoute(
        builder: (_) => MediaProviderConfigEditorPage(
          entryId: entryId,
          providerType: providerType,
          configId: configId,
          preset: preset,
        ),
      ),
    );

class _MediaProviderDirectory extends StatefulWidget {
  const _MediaProviderDirectory({required this.providerType});

  final String providerType;

  @override
  State<_MediaProviderDirectory> createState() =>
      _MediaProviderDirectoryState();
}

class _MediaProviderDirectoryState extends State<_MediaProviderDirectory> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final path = mediaModuleEndpointPath(widget.providerType);
    final openAi = MediaProviderPreset(
      id: 'openai-api',
      name: 'OpenAI',
      host: 'https://api.openai.com$path',
      endpointType: 'openai',
      credentialConnector: 'openai-api',
    );
    final compatible = MediaProviderPreset(
      id: 'openai-compatibility',
      name: l10n.llmAccountUiCustomOpenAI,
      host: '',
      endpointType: 'openai',
      credentialConnector: 'openai-compatibility',
    );
    return Scaffold(
      appBar: AppBar(title: Text(l10n.providerSetupTitle), centerTitle: true),
      body: ProviderBrandDirectory(
        searchController: _search,
        options: [
          ProviderBrandOption(
            id: openAi.id,
            name: openAi.name,
            logo: SvgPicture.asset(
              'assets/images/providers/openai.svg',
              width: 24,
              height: 24,
              semanticsLabel: 'OpenAI',
            ),
          ),
          ProviderBrandOption(
            id: compatible.id,
            name: compatible.name,
            logo: const Icon(Icons.dns_outlined),
          ),
        ],
        onSelected: (option) => Navigator.pop(
          context,
          option.id == openAi.id ? openAi : compatible,
        ),
        customOption: ListTile(
          leading: const Icon(Icons.tune),
          title: Text(l10n.providerSetupCustomEndpoint),
          trailing: const Icon(Icons.chevron_right),
        ),
        onCustom: () => Navigator.pop(
          context,
          MediaProviderPreset(
            id: 'custom',
            name: l10n.providerSetupCustomEndpoint,
            host: '',
            endpointType: 'openai',
            credentialConnector: 'openai-compatibility',
          ),
        ),
      ),
    );
  }
}

class MediaProviderConfigEditorPage extends ConsumerStatefulWidget {
  const MediaProviderConfigEditorPage({
    super.key,
    required this.entryId,
    required this.providerType,
    this.configId,
    this.preset,
  });

  final String entryId;
  final String providerType;
  final String? configId;
  final MediaProviderPreset? preset;

  @override
  ConsumerState<MediaProviderConfigEditorPage> createState() =>
      _MediaProviderConfigEditorPageState();
}

class _MediaProviderConfigEditorPageState
    extends ConsumerState<MediaProviderConfigEditorPage> {
  late final TextEditingController _nameController;
  late final TextEditingController _hostController;
  late final TextEditingController _keyController;
  late ProviderConfigItem _initialConfig;
  ProviderConfigItem? _advancedConfig;
  ProviderEntry? _initialEntry;
  List<ProviderCredentialCandidate> _reusableCredentials = const [];
  ProviderCredentialCandidate? _selectedCredential;
  String _credentialConnector = 'openai-compatibility';
  String _endpointType = 'openai';
  String? _approvedOrigin;
  String? _loadError;
  String _manualKeyDraft = '';
  String _manualNameDraft = '';
  String _manualHostDraft = '';
  bool _manualHostEdited = false;
  bool _replaceCredential = false;
  bool _hostWasEdited = false;
  bool _settingHostProgrammatically = false;
  bool _loadingCandidates = false;
  bool _saving = false;
  bool _testing = false;

  bool get _isEditing => widget.configId != null;
  bool get _hasExistingCredential =>
      _initialConfig.credentialRef != null || _initialConfig.key.isNotEmpty;

  @override
  void initState() {
    super.initState();
    final state = ref.read(providerEntriesProvider);
    _initialEntry =
        state.entries.where((entry) => entry.id == widget.entryId).firstOrNull;
    final current = _initialEntry?.configs
        .where((config) => config.id == widget.configId)
        .firstOrNull;
    if (_initialEntry == null) {
      _loadError = 'entry-missing';
    } else if (_isEditing && current == null) {
      _loadError = 'config-missing';
    } else if (!_isEditing && widget.preset == null) {
      _loadError = 'preset-missing';
    }

    _initialConfig = current?.copy() ??
        ProviderConfigItem(
          providerName: widget.preset?.name ?? '',
          host: widget.preset?.host ?? '',
          endpointType: widget.preset?.endpointType ?? 'openai',
        );
    _credentialConnector = _storedConnector(_initialConfig);
    _endpointType = widget.providerType == 'ocr'
        ? _initialOcrProtocol
        : _initialConfig.endpointType;
    _nameController = TextEditingController(text: _initialConfig.providerName);
    _hostController = TextEditingController(text: _initialConfig.host);
    _keyController = TextEditingController();
    _hostController.addListener(_handleHostChanged);
    _keyController.addListener(_captureManualKeyDraft);

    final savedOrigin = _origin(_initialConfig.host);
    final storedApproval =
        _initialConfig.typeConfig['credentialOrigin'] as String?;
    if (savedOrigin != null && savedOrigin == storedApproval) {
      _approvedOrigin = savedOrigin;
    } else if (widget.preset?.id == 'openai-api' &&
        _isTrustedOpenAiHost(_initialConfig.host)) {
      _approvedOrigin = savedOrigin;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadReusableCredentials();
    });
  }

  String get _initialOcrProtocol => switch (_initialConfig.apiProtocol) {
        'openai.responses' => 'responses',
        'openai.chat_completions' => 'openai',
        null || '' => _initialConfig.endpointType,
        final protocol => protocol,
      };

  List<String> get _availableProtocols => widget.providerType == 'ocr'
      ? [
          'openai',
          'responses',
          if (_initialOcrProtocol != 'openai' &&
              _initialOcrProtocol != 'responses')
            _initialOcrProtocol,
        ]
      : [_initialConfig.endpointType];

  String _storedConnector(ProviderConfigItem config) {
    final saved = config.typeConfig['credentialConnector'] as String? ??
        config.typeConfig['credentialConnectorType'] as String? ??
        config.typeConfig['providerConnectorType'] as String?;
    if (saved == 'openai' || saved == 'openai-compatibility') {
      return 'openai-compatibility';
    }
    if (saved != null && saved.isNotEmpty) return saved;
    final host = config.host.trim();
    return _isTrustedOpenAiHost(host) ? 'openai-api' : 'openai-compatibility';
  }

  void _captureManualKeyDraft() {
    if (_selectedCredential == null) _manualKeyDraft = _keyController.text;
  }

  void _handleHostChanged() {
    if (!_settingHostProgrammatically) _hostWasEdited = true;
    final origin = _origin(_hostController.text);
    if (_approvedOrigin != null && origin != _approvedOrigin) {
      _approvedOrigin = null;
    }
    if (mounted) setState(() {});
  }

  Future<void> _loadReusableCredentials() async {
    final entry = _currentEntry;
    if (_isEditing || entry == null || _credentialConnector.isEmpty) {
      return;
    }
    setState(() => _loadingCandidates = true);
    try {
      final target = _draftConfig();
      if (_origin(target.host) == null) {
        target.host =
            'https://api.openai.com${mediaModuleEndpointPath(widget.providerType)}';
      }
      final candidates = await ref
          .read(providerEntriesProvider.notifier)
          .eligibleServiceCredentialCandidates(
            entryId: widget.entryId,
            target: target,
            targetConnectorType: _credentialConnector,
          );
      if (!mounted) return;
      setState(() => _reusableCredentials = candidates);
    } catch (_) {
      if (mounted) setState(() => _reusableCredentials = const []);
    } finally {
      if (mounted) setState(() => _loadingCandidates = false);
    }
  }

  ProviderEntry? get _currentEntry => ref
      .read(providerEntriesProvider)
      .entries
      .where((entry) => entry.id == widget.entryId)
      .firstOrNull;

  ProviderConfigItem? get _currentConfig => _currentEntry?.configs
      .where((config) => config.id == widget.configId)
      .firstOrNull;

  String get _configFingerprint => jsonEncode(
        _initialConfig.toMap(includeKey: true, redactCredentialFields: false),
      );

  void _openPicker() async {
    final l10n = AppLocalizations.of(context)!;
    final selected = await showProviderAccountPicker(
      context: context,
      accounts: [
        for (final candidate in _reusableCredentials)
          ProviderReusableAccount(
            id: candidate.reference,
            name: candidate.displayName,
            authSummary: l10n.providerSurfacesApiKey,
          ),
      ],
    );
    if (!mounted || selected == null) return;
    final candidate = _reusableCredentials
        .where((item) => item.reference == selected.id)
        .firstOrNull;
    if (candidate == null) return;
    if (_selectedCredential == null) {
      _manualKeyDraft = _keyController.text;
      _manualNameDraft = _nameController.text;
      _manualHostDraft = _hostController.text;
      _manualHostEdited = _hostWasEdited;
    }
    setState(() {
      _selectedCredential = candidate;
      _approvedOrigin = null;
      _nameController.text = candidate.displayName;
      _credentialConnector = candidate.connectorType;
      _replaceCredential = false;
      _settingHostProgrammatically = true;
      if (!_hostWasEdited && widget.preset?.host.isEmpty == true) {
        _hostController.text =
            '${candidate.origin}${_endpointPathFor(_endpointType)}';
      }
      _settingHostProgrammatically = false;
      if (_origin(_hostController.text) == candidate.origin) {
        _approvedOrigin = candidate.origin;
      }
      _keyController.clear();
    });
  }

  void _switchToNewCredential() {
    setState(() {
      _selectedCredential = null;
      _credentialConnector = _storedConnector(_initialConfig);
      _nameController.text = _manualNameDraft;
      _hostController.text = _manualHostDraft;
      _hostWasEdited = _manualHostEdited;
      _approvedOrigin = null;
      _replaceCredential = _hasExistingCredential;
      _keyController.text = _manualKeyDraft;
    });
  }

  void _replaceSavedCredential() {
    setState(() {
      _replaceCredential = true;
      _keyController.text = _manualKeyDraft;
    });
  }

  String _protocolLabel(AppLocalizations l10n, String protocol) =>
      switch ((widget.providerType, protocol)) {
        ('ocr', 'responses') => l10n.providerSetupFilterResponses,
        ('ocr', 'openai') => l10n.mediaProviderProtocolOcr,
        ('asr', _) => l10n.mediaProviderProtocolAsr,
        ('tts', _) => l10n.mediaProviderProtocolTts,
        _ => protocol,
      };

  void _handleProtocolChanged(String? value) {
    if (value == null) return;
    final previousPath = _endpointPathFor(_endpointType);
    final nextPath = _endpointPathFor(value);
    setState(() {
      _endpointType = value;
      if (previousPath != nextPath &&
          _hostController.text.trim().endsWith(previousPath)) {
        _settingHostProgrammatically = true;
        _hostController.text = _hostController.text.trim().replaceFirst(
              RegExp(RegExp.escape(previousPath) + r'$'),
              nextPath,
            );
        _settingHostProgrammatically = false;
      }
    });
  }

  String _endpointPathFor(String endpointType) =>
      widget.providerType == 'ocr' && endpointType == 'responses'
          ? '/v1/responses'
          : mediaModuleEndpointPath(widget.providerType);

  ProviderConfigItem _draftConfig() {
    final template = (_advancedConfig ?? _initialConfig).copy();
    template.providerName = _nameController.text.trim();
    template.host = _hostController.text.trim();
    template.key = '';
    if (widget.providerType == 'ocr' &&
        (!_isEditing || _endpointType != _initialOcrProtocol)) {
      template.endpointType = _endpointType;
      template.apiProtocol = _endpointType == 'responses'
          ? 'openai.responses'
          : 'openai.chat_completions';
    }
    final approvedOrigin = _approvedOrigin;
    final typeConfig = {
      // Keep the original snapshot intact for concurrent edit detection.
      if (widget.providerType == 'asr') ...{
        'chunking': 'silence',
        'compression': 'auto',
        'fallbackMethod': 'all',
      },
      ...template.typeConfig,
      'providerConnectorType': _credentialConnector,
    };
    if (approvedOrigin != null && approvedOrigin == _origin(template.host)) {
      typeConfig['credentialOrigin'] = approvedOrigin;
    } else {
      typeConfig.remove('credentialOrigin');
    }
    template.typeConfig = {...typeConfig};
    return template;
  }

  Future<bool> _ensureDestinationApproved() async {
    final host = _hostController.text.trim();
    final origin = _origin(host);
    if (origin == null) {
      _showMessage(
        AppLocalizations.of(context)!.mediaProviderRequiredFields,
        kind: IslandFeedbackKind.warning,
      );
      return false;
    }
    if (_approvedOrigin == origin) return true;
    if (_selectedCredential?.origin == origin) {
      _approvedOrigin = origin;
      return true;
    }
    if (_initialConfig.credentialRef != null &&
        _origin(_initialConfig.host) == origin &&
        _initialConfig.typeConfig['credentialOrigin'] == origin) {
      _approvedOrigin = origin;
      return true;
    }
    if (_selectedCredential == null &&
        widget.preset?.id == 'openai-api' &&
        _isTrustedOpenAiHost(host)) {
      _approvedOrigin = origin;
      return true;
    }

    final l10n = AppLocalizations.of(context)!;
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.mediaProviderConfirmDestinationTitle),
        content: Text(l10n.mediaProviderConfirmDestinationMessage(origin)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(l10n.batchDlgCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(l10n.mediaProviderConfirmButton),
          ),
        ],
      ),
    );
    if (!mounted || _origin(_hostController.text) != origin) return false;
    if (approved == true) _approvedOrigin = origin;
    return approved == true;
  }

  Future<String?> _credentialForCurrentTarget() async {
    final notifier = ref.read(providerEntriesProvider.notifier);
    final target = _draftConfig();
    final selectedCredential = _selectedCredential;
    if (selectedCredential != null) {
      return notifier.resolveServiceCredentialCandidate(
        entryId: widget.entryId,
        target: target,
        candidate: selectedCredential,
        targetConnectorType: _credentialConnector,
        allowDifferentOrigin:
            _origin(target.host) == selectedCredential.origin ||
                _approvedOrigin == _origin(target.host),
      );
    }
    if (_replaceCredential) return _keyController.text.trim();
    if (widget.configId != null && _initialConfig.credentialRef != null) {
      return (await notifier.resolveServiceCredential(
        widget.entryId,
        widget.configId!,
      ))
          .key;
    }
    if (_initialConfig.credentialRef == null &&
        _initialConfig.key.trim().isNotEmpty) {
      return _initialConfig.key;
    }
    final typed = _keyController.text.trim();
    return typed.isEmpty ? null : typed;
  }

  Future<String?> _revealCredential() async {
    try {
      if (!await _ensureDestinationApproved()) return null;
      final secret = await _credentialForCurrentTarget();
      return secret?.isEmpty == true ? null : secret;
    } catch (_) {
      if (mounted) {
        _showMessage(
          AppLocalizations.of(context)!.providerSurfacesRevealUnavailable,
        );
      }
      return null;
    }
  }

  Future<void> _testConnection() async {
    if (_testing || _saving) return;
    if (_nameController.text.trim().isEmpty ||
        _hostController.text.trim().isEmpty) {
      _showMessage(
        AppLocalizations.of(context)!.mediaProviderRequiredFields,
        kind: IslandFeedbackKind.warning,
      );
      return;
    }
    if (!await _ensureDestinationApproved() || !mounted) return;
    setState(() => _testing = true);
    try {
      final draft = _draftConfig();
      final candidate = _selectedCredential;
      final secret = await _credentialForCurrentTarget() ?? '';
      if (!mounted ||
          _hostController.text.trim() != draft.host ||
          _approvedOrigin != _origin(draft.host) ||
          candidate != _selectedCredential) {
        return;
      }
      final result = await ConnectivityTestService.runMediaProviderTest(
        config: draft,
        apiKey: secret,
        testContent: '{"method":"GET","path":"/models"}',
        localizations: AppLocalizations.of(context)!,
      );
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(
            result.succeeded
                ? l10n.mediaProviderTestSucceeded
                : l10n.mediaProviderTestFailed,
          ),
          content: Text(result.details),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(l10n.providerSurfacesClose),
            ),
          ],
        ),
      );
    } catch (_) {
      if (mounted) {
        _showMessage(AppLocalizations.of(context)!.mediaProviderTestFailed);
      }
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _openAdvancedSettings() async {
    final result = await showProviderAdvancedSettingsPanel(
      context: context,
      config: _draftConfig(),
      providerType: widget.providerType,
    );
    if (result == null || !mounted) return;
    setState(() {
      // The panel returns only the options it edits. Keep protocol, identity,
      // credential metadata and vendor settings owned by the account editor.
      final options = {..._initialConfig.typeConfig}
        ..removeWhere((key, _) => const {
              'temperature',
              'topP',
              'frequencyPenalty',
              'presencePenalty',
              'maxTokens',
              'seed',
              'requestSizeBudgetBytes',
            }.contains(key))
        ..addAll(result.typeConfig);
      _advancedConfig = _initialConfig.copy()
        ..typeConfig = options
        ..customParams = result.customParams
        ..reasoningParams = result.reasoningParams
        ..key = '';
    });
  }

  Future<void> _save() async {
    if (_saving || _testing) return;
    if (_nameController.text.trim().isEmpty ||
        _hostController.text.trim().isEmpty) {
      _showMessage(
        AppLocalizations.of(context)!.mediaProviderRequiredFields,
        kind: IslandFeedbackKind.warning,
      );
      return;
    }
    if (!await _ensureDestinationApproved() || !mounted) return;
    final currentEntry = _currentEntry;
    if (currentEntry == null) {
      _showMessage(AppLocalizations.of(context)!.mediaProviderSaveFailed);
      return;
    }
    final currentConfig = _isEditing ? _currentConfig : null;
    if (_isEditing &&
        (currentConfig == null ||
            jsonEncode(
                  currentConfig.toMap(
                    includeKey: true,
                    redactCredentialFields: false,
                  ),
                ) !=
                _configFingerprint)) {
      _showMessage(AppLocalizations.of(context)!.mediaProviderSaveFailed);
      return;
    }

    setState(() => _saving = true);
    try {
      final notifier = ref.read(providerEntriesProvider.notifier);
      final draft = _draftConfig();
      final targetOrigin = _origin(draft.host)!;
      final selectedCredential = _selectedCredential;
      final manuallyEnteredSecret = _keyController.text.trim();
      ProviderConfigItem saved;

      if (selectedCredential != null) {
        saved = await notifier.linkServiceCredentialCandidate(
          entryId: currentEntry.id,
          config: draft,
          credentialReference: selectedCredential.reference,
          targetConnectorType: _credentialConnector,
          allowDifferentOrigin: selectedCredential.origin != targetOrigin,
          createIfMissing: currentConfig == null,
        );
      } else if (currentConfig == null) {
        if (manuallyEnteredSecret.isNotEmpty) {
          saved = await notifier.addServiceCredential(
            entryId: currentEntry.id,
            config: draft,
            connectorType: _credentialConnector,
            secret: manuallyEnteredSecret,
            allowUntrustedDestination: true,
          );
        } else {
          final updatedEntry = _copyEntryWithConfig(
            currentEntry,
            draft,
            configId: null,
          );
          await notifier.update(
            currentEntry.id,
            updatedEntry,
            requirePersistence: true,
          );
          saved = draft;
        }
      } else if (manuallyEnteredSecret.isNotEmpty &&
          currentConfig.credentialRef != null) {
        final confirmed = await _confirmCredentialRotation(
          currentEntry,
          currentConfig,
        );
        if (!confirmed || !mounted) return;
        final beforeRotation = _currentEntry;
        final beforeRotationConfig = beforeRotation?.configs
            .where((config) => config.id == currentConfig.id)
            .firstOrNull;
        if (beforeRotation == null ||
            beforeRotationConfig == null ||
            jsonEncode(
                  beforeRotationConfig.toMap(
                    includeKey: true,
                    redactCredentialFields: false,
                  ),
                ) !=
                jsonEncode(
                  currentConfig.toMap(
                    includeKey: true,
                    redactCredentialFields: false,
                  ),
                )) {
          _showMessage(AppLocalizations.of(context)!.mediaProviderSaveFailed);
          return;
        }
        await notifier.rotateServiceCredential(
          entryId: beforeRotation.id,
          configId: currentConfig.id,
          secret: manuallyEnteredSecret,
          confirmSharedRotation: true,
        );
        if (!mounted) return;
        final afterRotation = _currentEntry;
        final afterRotationConfig = afterRotation?.configs
            .where((config) => config.id == currentConfig.id)
            .firstOrNull;
        if (afterRotation == null ||
            afterRotationConfig == null ||
            afterRotationConfig.credentialRef != currentConfig.credentialRef) {
          _showMessage(AppLocalizations.of(context)!.mediaProviderSaveFailed);
          return;
        }
        final rotatedDraft = afterRotationConfig.copy()
          ..providerName = draft.providerName
          ..host = draft.host
          ..endpointType = draft.endpointType
          ..apiProtocol = draft.apiProtocol
          ..typeConfig = {
            ...afterRotationConfig.typeConfig,
            ...draft.typeConfig,
          }
          ..customParams = draft.customParams
          ..reasoningParams = draft.reasoningParams
          ..key = '';
        await notifier.update(
          afterRotation.id,
          _copyEntryWithConfig(
            afterRotation,
            rotatedDraft,
            configId: currentConfig.id,
          ),
          requirePersistence: true,
        );
        saved = rotatedDraft;
      } else if (currentConfig.credentialRef == null &&
          (manuallyEnteredSecret.isNotEmpty ||
              currentConfig.key.trim().isNotEmpty)) {
        saved = await notifier.saveServiceCredential(
          entryId: currentEntry.id,
          config: draft,
          secret: manuallyEnteredSecret.isNotEmpty
              ? manuallyEnteredSecret
              : currentConfig.key,
          connectorType: _credentialConnector,
          allowUntrustedDestination: true,
        );
      } else if (currentConfig.credentialRef != null &&
          _origin(currentConfig.host) != targetOrigin) {
        saved = await notifier.linkServiceCredentialCandidate(
          entryId: currentEntry.id,
          config: draft,
          credentialReference: currentConfig.credentialRef!,
          targetConnectorType: _credentialConnector,
          allowDifferentOrigin: true,
        );
      } else {
        draft.credentialRef = currentConfig.credentialRef;
        await notifier.update(
          currentEntry.id,
          _copyEntryWithConfig(currentEntry, draft, configId: currentConfig.id),
          requirePersistence: true,
        );
        saved = draft;
      }

      if (!mounted) return;
      final persisted = _currentEntry?.configs
          .where((config) => config.id == saved.id)
          .firstOrNull;
      Navigator.pop(context, persisted ?? saved);
    } catch (_) {
      if (mounted) {
        _showMessage(AppLocalizations.of(context)!.mediaProviderSaveFailed);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  ProviderEntry _copyEntryWithConfig(
    ProviderEntry entry,
    ProviderConfigItem config, {
    required String? configId,
  }) =>
      ProviderEntry(
        id: entry.id,
        type: entry.type,
        name: entry.name,
        enabled: entry.enabled,
        legacyFields: entry.legacyFields,
        configs: configId == null
            ? [...entry.configs, config]
            : [
                for (final current in entry.configs)
                  if (current.id == configId) config else current,
              ],
      );

  Future<bool> _confirmCredentialRotation(
    ProviderEntry entry,
    ProviderConfigItem config,
  ) async {
    final impact = ref
        .read(providerEntriesProvider.notifier)
        .credentialImpact(config.credentialRef!)
        .where((item) => item.entryId != entry.id || item.configId != config.id)
        .toList();
    final names = [
      '${entry.type.toUpperCase()} · ${config.providerName}',
      for (final item in impact)
        '${item.entryType.toUpperCase()} · ${item.name}',
    ].join(', ');
    final l10n = AppLocalizations.of(context)!;
    return await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(l10n.mediaProviderRotateCredentialTitle),
            content: Text(
              l10n.mediaProviderRotateCredentialMessage(
                impact.length + 1,
                names,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(l10n.batchDlgCancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(l10n.mediaProviderConfirmButton),
              ),
            ],
          ),
        ) ??
        false;
  }

  void _showMessage(
    String message, {
    IslandFeedbackKind kind = IslandFeedbackKind.error,
  }) {
    if (!mounted) return;
    StroomFeedback.showText(context, message, kind: kind);
  }

  String? _origin(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        !uri.hasAuthority ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return null;
    }
    final normalizedPort = uri.hasPort &&
        !((uri.scheme == 'https' && uri.port == 443) ||
            (uri.scheme == 'http' && uri.port == 80));
    return '${uri.scheme.toLowerCase()}://${uri.host.toLowerCase()}'
        '${normalizedPort ? ':${uri.port}' : ''}';
  }

  bool _isTrustedOpenAiHost(String value) {
    final uri = Uri.tryParse(value.trim());
    return uri != null &&
        _origin(value) == 'https://api.openai.com' &&
        (uri.path == mediaModuleEndpointPath(widget.providerType) ||
            widget.providerType == 'ocr' && uri.path == '/v1/responses') &&
        uri.query.isEmpty &&
        uri.fragment.isEmpty;
  }

  @override
  void dispose() {
    _hostController.removeListener(_handleHostChanged);
    _keyController.removeListener(_captureManualKeyDraft);
    _nameController.dispose();
    _hostController.dispose();
    _keyController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final entry = _initialEntry;
    final moduleName = entry?.name ?? widget.providerType.toUpperCase();
    final brandName = widget.preset?.name ??
        (_credentialConnector == 'openai-api'
            ? 'OpenAI'
            : _credentialConnector == 'openai-compatibility'
                ? l10n.llmAccountUiCustomOpenAI
                : _initialConfig.providerName);
    final editingTitle = _isEditing
        ? l10n.mediaProviderEditAccount(brandName)
        : l10n.mediaProviderAddAccount(brandName);
    if (_loadError != null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(child: Text(l10n.mediaProviderSaveFailed)),
      );
    }

    final credentialReadOnly = _selectedCredential != null ||
        (_initialConfig.credentialRef != null && !_replaceCredential) ||
        (_initialConfig.credentialRef == null &&
            _initialConfig.key.trim().isNotEmpty &&
            !_replaceCredential);
    final protocols = _availableProtocols;
    final supportedProtocol =
        protocols.contains(_endpointType) ? _endpointType : protocols.first;
    final targetWidth = MediaQuery.sizeOf(context).width;

    return Scaffold(
      appBar: AppBar(title: Text(editingTitle), centerTitle: true),
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) => Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: SizedBox(
                height: constraints.maxHeight,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  children: [
                    if (_reusableCredentials.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: ProviderAccountReuseEntry(
                          accountCount: _reusableCredentials.length,
                          subtitle: _selectedCredential?.displayName,
                          onPressed: _openPicker,
                        ),
                      )
                    else if (_loadingCandidates)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 12),
                        child: LinearProgressIndicator(),
                      ),
                    Padding(
                      padding: const EdgeInsetsDirectional.only(
                        start: 4,
                        bottom: 8,
                      ),
                      child: Text(
                        l10n.mediaProviderAccountService(moduleName),
                        style:
                            Theme.of(context).textTheme.titleMedium?.copyWith(
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                      ),
                    ),
                    ProviderFormSurface(
                      nameController: _nameController,
                      apiKeyController: _keyController,
                      urlController: _hostController,
                      protocol: supportedProtocol,
                      protocols: protocols,
                      protocolLabels: {
                        for (final protocol in protocols)
                          protocol: _protocolLabel(l10n, protocol),
                      },
                      nameReadOnly: _selectedCredential != null,
                      credentialIdentity: (
                        _selectedCredential?.reference ??
                            _initialConfig.credentialRef ??
                            _initialConfig.id,
                        _origin(_hostController.text),
                      ),
                      credentialReadOnly: credentialReadOnly,
                      credentialMaskSuffix: null,
                      onRevealCredential:
                          credentialReadOnly ? _revealCredential : null,
                      onProtocolChanged: _handleProtocolChanged,
                    ),
                    if (credentialReadOnly)
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: TextButton.icon(
                          key: const Key('media_provider_replace_key'),
                          onPressed: _selectedCredential != null
                              ? _switchToNewCredential
                              : _replaceSavedCredential,
                          icon: const Icon(Icons.key_outlined),
                          label: Text(l10n.mediaProviderReplaceCredential),
                        ),
                      ),
                    const SizedBox(height: 4),
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                      leading: const Icon(Icons.tune),
                      title: Text(l10n.mediaProviderAdvancedSettings),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _saving || _testing ? null : _openAdvancedSettings,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Align(
              heightFactor: 1,
              alignment: AlignmentDirectional.centerEnd,
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: targetWidth < 420
                    ? WrapAlignment.spaceBetween
                    : WrapAlignment.end,
                spacing: targetWidth < 420 ? 4 : 12,
                runSpacing: 4,
                children: [
                  TextButton.icon(
                    onPressed: _saving || _testing ? null : _testConnection,
                    icon: _testing
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.network_check),
                    label: Text(l10n.providerConnectivityTest),
                  ),
                  TextButton(
                    onPressed: _saving || _testing
                        ? null
                        : () => Navigator.maybePop(context),
                    child: Text(l10n.batchDlgCancel),
                  ),
                  FilledButton(
                    onPressed: _saving || _testing ? null : _save,
                    child: _saving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(l10n.mermaidSaveButton),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
