import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:stroom/feedback/stroom_feedback.dart';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../widgets/island_feedback.dart';
import '../widgets/notification_ball_avoidance.dart';

import '../l10n/app_localizations.dart';

import 'package:stroom/widgets/stroom_menu_style.dart';
import 'package:stroom/widgets/modal_bottom_sheet_constraints.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';

import '../providers/provider_config.dart';
import '../utils/provider_models.dart';
import '../providers/tts_state_provider.dart';
import '../providers/background_task_provider.dart';
import '../providers/long_running_progress_provider.dart';
import '../providers/text_provider.dart';
import '../services/asr_service.dart';
import '../services/asr_retry_storage.dart';
import '../services/asr_task_scheduler.dart';
import '../utils/audio_chunker.dart';
import '../utils/asr_audio_stream.dart';
import '../utils/asr_legacy_audio.dart';
import '../utils/audio_utils.dart';
import '../utils/data_sanitizer.dart';
import '../utils/file_manifest.dart';
import '../utils/system_pick_utils.dart';
import '../utils/text_manifest.dart';
import '../widgets/app_media_picker_dialog.dart';
import '../widgets/folder_picker_dialog.dart';
import 'assistant_selection_page.dart' show rootRouteObserver;
import 'ocr/ocr_shared.dart';
import 'provider_config_page.dart';

import '../widgets/constrained_text.dart';
import '../widgets/error_detail_dialog_header.dart';
import '../widgets/save_to_folder_selector.dart';

// ============================================================================
// Helper: Pair model config with its source provider info
// ============================================================================

/// Pair of model config with its source provider info for display and
/// request building.
class _ModelOption {
  final String configId;
  final String modelId;
  final ModelConfig model;
  final String providerName;
  final String host;
  final String apiKey;
  final String? credentialRef;
  final Map<String, dynamic> providerTypeConfig;
  const _ModelOption(
    this.configId,
    this.modelId,
    this.model,
    this.providerName,
    this.host,
    this.apiKey,
    this.credentialRef,
    this.providerTypeConfig,
  );
}

/// Collect all available models with their source provider info from ALL
/// configured ASR provider configs (not just the first one).
/// Only includes configs with valid host and API key.
List<_ModelOption> _getAsrModelOptions(WidgetRef ref) {
  final state = ref.read(providerEntriesProvider);
  return [
    for (final e in flattenProviderModels(state, 'asr'))
      _ModelOption(
        e.config.id,
        e.model.id,
        e.model,
        e.config.providerName,
        e.config.host,
        e.config.key,
        e.config.credentialRef,
        Map<String, dynamic>.from(e.config.typeConfig),
      ),
  ];
}

/// Get the first ASR entry ID for navigation to its config page.
String? _getFirstAsrEntryId(WidgetRef ref) {
  final state = ref.read(providerEntriesProvider);
  for (final entry in state.entries) {
    if (entry.type == 'asr') {
      return entry.id;
    }
  }
  return null;
}

// ============================================================================
// Selected Audio Model
// ============================================================================

/// Represents a single selected audio file for ASR transcription.
class SelectedAudio {
  Uint8List bytes;
  Future<Uint8List> Function()? _loadBytes;
  Future<Uint8List> Function(CancelToken? cancelToken)?
      _loadBytesWithCancellation;
  Uint8List? _cachedLoadedBytes;
  Future<Uint8List>? _loadingBytes;
  final bool hasCustomLoader;
  int byteLength;
  String Function(Uint8List bytes)? resolveFormat;
  void Function()? _onSourceReleased;
  final String name;
  String format;
  final AsrAudioReference? audioReference;
  final List<AsrChunkResult> priorChunks;
  final bool resetChunkCheckpoint;

  SelectedAudio({
    Uint8List? bytes,
    Future<Uint8List> Function()? loadBytes,
    Future<Uint8List> Function(CancelToken? cancelToken)?
        loadBytesWithCancellation,
    int? byteLength,
    this.resolveFormat,
    void Function()? onSourceReleased,
    required this.name,
    this.format = 'wav',
    this.audioReference,
    List<AsrChunkResult> priorChunks = const [],
    this.resetChunkCheckpoint = false,
  })  : bytes = Uint8List.fromList(bytes ?? Uint8List(0)),
        _loadBytes = loadBytes,
        _loadBytesWithCancellation = loadBytesWithCancellation,
        hasCustomLoader =
            loadBytes != null || loadBytesWithCancellation != null,
        _onSourceReleased = onSourceReleased,
        byteLength = byteLength ?? bytes?.length ?? 0,
        priorChunks = List.unmodifiable(priorChunks);

  Future<Uint8List> loadBytes() => loadBytesWithCancellation(null);

  /// Validate the selected source format while keeping custom-loaded audio
  /// transient. Picker validation is sequential, so a batch does not retain
  /// every file just to preserve the existing immediate error feedback.
  Future<void> validateFormatAndReleaseLoadedBytes({
    Future<Uint8List> Function()? loadForValidation,
  }) async {
    try {
      final loadedBytes = await (loadForValidation?.call() ?? loadBytes());
      if (loadedBytes.isEmpty) {
        throw const FormatException('音频数据为空');
      }
      resolveFormat?.call(loadedBytes);
    } finally {
      if (hasCustomLoader) {
        _cachedLoadedBytes = null;
        _loadingBytes = null;
      }
    }
  }

  SelectedAudio copyForChunkCheckpointReset() => SelectedAudio(
        bytes: bytes,
        loadBytes: hasCustomLoader ? loadBytes : null,
        loadBytesWithCancellation:
            hasCustomLoader ? loadBytesWithCancellation : null,
        byteLength: byteLength,
        resolveFormat: resolveFormat,
        onSourceReleased: releaseSource,
        name: name,
        format: format,
        audioReference: audioReference,
        resetChunkCheckpoint: true,
      );

  Future<Uint8List> loadBytesWithCancellation(CancelToken? cancelToken) async {
    throwIfAsrAudioCanceled(cancelToken);
    final cachedBytes = _cachedLoadedBytes;
    if (cachedBytes != null) return cachedBytes;

    final loader = _loadBytes;
    final cancellableLoader = _loadBytesWithCancellation;
    if (loader != null || cancellableLoader != null) {
      if (cancelToken != null && cancellableLoader == null) {
        throw StateError(
          'A cancellable ASR task requires a cancellation-aware audio loader',
        );
      }
      final pendingLoad = _loadingBytes ??= Future<Uint8List>.sync(
        () => cancellableLoader?.call(cancelToken) ?? loader!(),
      );
      try {
        final loadedBytes = await pendingLoad;
        throwIfAsrAudioCanceled(cancelToken);
        if (identical(_loadingBytes, pendingLoad)) {
          _cachedLoadedBytes = loadedBytes;
          _loadingBytes = null;
        }
        return loadedBytes;
      } catch (_) {
        if (identical(_loadingBytes, pendingLoad)) _loadingBytes = null;
        rethrow;
      }
    }
    return Uint8List.fromList(bytes);
  }

  /// Release page-owned source buffers when the task scheduler has durably
  /// staged this input for retry.
  void releaseSource() {
    bytes = Uint8List(0);
    _loadBytes = null;
    _loadBytesWithCancellation = null;
    _cachedLoadedBytes = null;
    _loadingBytes = null;
    resolveFormat = null;
    final onSourceReleased = _onSourceReleased;
    _onSourceReleased = null;
    onSourceReleased?.call();
  }

  /// True when this entry is a public URL (URL upload mode). In that case
  /// [name] holds the URL and [bytes] is empty.
  bool get isUrl => format == 'url';
}

/// Applies Flutter's onReorderItem post-removal destination index to the
/// selected source list so the same order is handed to the serial scheduler.
void reorderAsrAudioItems<T>(List<T> items, int oldIndex, int newIndex) {
  if (oldIndex < 0 ||
      oldIndex >= items.length ||
      newIndex < 0 ||
      newIndex >= items.length) return;
  final item = items.removeAt(oldIndex);
  items.insert(newIndex, item);
}

// ============================================================================
// ASR Page
// ============================================================================

/// Main ASR page — allows selecting audio files from device storage or
/// in-app recordings (multi-select), then performing speech-to-text
/// transcription and saving results to text storage.
class AsrPage extends ConsumerStatefulWidget {
  const AsrPage({
    super.key,
    this.retryData,
    this.asrServiceFactory,
    this.onNavigateBack,
    this.retryAudioStore,
    this.retryTaskId,
  });

  /// Retry data to pre-populate the form (audio files, model, etc.).
  final Map<String, dynamic>? retryData;
  final AsrService Function(AsrConfig config)? asrServiceFactory;

  /// Optional navigation hook for hosts that manage this page lifecycle.
  final VoidCallback? onNavigateBack;
  final AsrRetryAudioStore? retryAudioStore;
  final String? retryTaskId;

  @override
  ConsumerState<AsrPage> createState() => _AsrPageState();
}

class _AsrPageState extends ConsumerState<AsrPage> with RouteAware {
  final CancelToken _retryLoadCancelToken = CancelToken();
  final List<SelectedAudio> _selectedAudios = [];
  bool _isProcessing = false;
  LongRunningProgressNotifier? _progressNotifier;
  final Object _progressVisibilityOwner = Object();
  final Set<String> _visibleProgressTaskIds = {};
  ModalRoute<dynamic>? _route;
  bool _routeVisible = true;
  bool _retryLoading = false;
  bool _retrySourcesIncomplete = false;
  String? _retryTaskId;
  bool _retryDataLoadStarted = false;
  String? _errorMessage;
  String? _transcriptionResult;
  Map<String, String>? _selectedModelReference;
  bool _modelSelectionRequired = false;
  AsrRetryConfigSnapshot? _retryConfigSnapshot;
  String? _taskCompressionOverride;
  late final AsrRetryAudioStore _retryAudioStore =
      widget.retryAudioStore ?? AsrRetryAudioStore();

  /// Save-to folder selection
  String _saveFolder = '';

  /// Captured raw request data from the last failed ASR call.
  Map<String, dynamic>? _lastRawRequest;

  /// Captured raw response data from the last failed ASR call.
  Map<String, dynamic>? _lastRawResponse;

  @override
  void initState() {
    super.initState();
    _retryTaskId = widget.retryTaskId;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (!identical(route, _route)) {
      if (_route != null) rootRouteObserver.unsubscribe(this);
      _route = route;
      _routeVisible = route?.isCurrent ?? true;
      if (route != null) rootRouteObserver.subscribe(this, route);
    }
    if (_retryDataLoadStarted) return;
    _retryDataLoadStarted = true;
    unawaited(_loadRetryData());
  }

  @override
  void dispose() {
    _retryLoadCancelToken.cancel('ASR page disposed');
    rootRouteObserver.unsubscribe(this);
    _releaseProgressVisibility();
    super.dispose();
  }

  @override
  void didPushNext() {
    _routeVisible = false;
    _scheduleProgressVisibility(false);
  }

  @override
  void didPopNext() {
    _routeVisible = true;
    _scheduleProgressVisibility(true);
  }

  void _scheduleProgressVisibility(bool visible) {
    final progress = _progressNotifier;
    if (progress == null) return;
    final taskIds = _visibleProgressTaskIds.toList(growable: false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final taskId in taskIds) {
        try {
          progress.setHidden(
            taskId,
            visible,
            owner: _progressVisibilityOwner,
          );
        } on StateError {
          // A completed task or disposed provider has no visible entry.
        }
      }
    });
  }

  void _releaseProgressVisibility() {
    final progress = _progressNotifier;
    if (progress == null) return;
    final taskIds = _visibleProgressTaskIds.toList(growable: false);
    _visibleProgressTaskIds.clear();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final taskId in taskIds) {
        try {
          progress.setHidden(
            taskId,
            false,
            owner: _progressVisibilityOwner,
          );
        } on StateError {
          // The root provider container may have disposed with this route.
        }
      }
    });
  }

  /// Pre-populate form from retry data if available.
  Future<void> _loadRetryData() async {
    final data = widget.retryData;
    if (data == null) return;
    _retryLoading = true;
    try {
      final saveFolder = data['saveFolder'];
      _saveFolder = saveFolder is String ? saveFolder : '';
      final compressionOverride = data['taskCompressionOverride'];
      _taskCompressionOverride =
          const {'none', 'flac', 'adpcm'}.contains(compressionOverride)
              ? compressionOverride as String
              : null;
      String? configuredApiKey;
      final reference = data['modelReference'];
      if (reference is Map &&
          reference['configId'] is String &&
          reference['modelId'] is String) {
        _selectedModelReference = {
          'configId': reference['configId'] as String,
          'modelId': reference['modelId'] as String,
        };
        final snapshot = data['configSnapshot'];
        if (snapshot is Map) {
          try {
            _retryConfigSnapshot = AsrRetryConfigSnapshot.fromMap(
              Map<String, dynamic>.from(snapshot),
            );
            final providerEntries = ref.read(providerEntriesProvider);
            if (!providerEntries.isLoaded) {
              await ref.read(providerEntriesProvider.notifier).ready;
              if (!mounted) return;
            }
            final selected = resolveProviderModel(
              ref.read(providerEntriesProvider),
              'asr',
              _selectedModelReference,
            );
            if (selected == null) {
              _modelSelectionRequired = true;
            } else {
              configuredApiKey = selected.config.key;
              _retryConfigSnapshot!.toConfig(
                apiKey: selected.config.key,
                liveHost: selected.config.host,
                liveModel: selected.model.modelId,
                credentialRef: selected.config.credentialRef,
                credentialOrigin: selected.config.typeConfig[
                    'credentialOrigin'] as String?,
                credentialConnector: selected.config.typeConfig[
                    'credentialConnector'] as String?,
                credentialOwnerType: selected.config.typeConfig[
                    'credentialOwnerType'] as String?,
              );
            }
          } catch (error) {
            _modelSelectionRequired = true;
            _errorMessage = '$error';
          }
        } else {
          _modelSelectionRequired = true;
        }
      } else {
        // Legacy modelIndex cannot prove model identity after provider edits.
        _modelSelectionRequired = true;
      }

      final audioReferenceData = data['audioReference'];
      if (audioReferenceData is Map) {
        try {
          _selectedAudios.add(
            await _loadReferencedAudio(
              Map<String, dynamic>.from(audioReferenceData),
              data['chunks'],
              configuredApiKey: configuredApiKey,
            ),
          );
        } on AsrRetryAudioUnavailableException catch (error) {
          _retrySourcesIncomplete = true;
          _errorMessage = error.toString();
        } catch (error) {
          if (!mounted) return;
          _retrySourcesIncomplete = true;
          _errorMessage = AppLocalizations.of(context)!
              .asrRetryAudioUnreadable(error.toString());
        }
      } else if (data['audioReferences'] is List) {
        try {
          final restored = <SelectedAudio>[];
          for (final value in data['audioReferences'] as List) {
            if (value is! Map || value['audioReference'] is! Map) {
              throw const FormatException('无效的 ASR 音频引用列表');
            }
            restored.add(
              await _loadReferencedAudio(
                Map<String, dynamic>.from(value['audioReference'] as Map),
                value['chunks'],
                configuredApiKey: configuredApiKey,
              ),
            );
          }
          _selectedAudios.addAll(restored);
        } on AsrRetryAudioUnavailableException catch (error) {
          _retrySourcesIncomplete = true;
          _errorMessage = error.toString();
        } catch (error) {
          if (!mounted) return;
          _retrySourcesIncomplete = true;
          _errorMessage = AppLocalizations.of(context)!
              .asrRetryAudioUnreadable(error.toString());
        }
      } else {
        final audiosData = data['audios'] as List<dynamic>?;
        for (final audioData in audiosData ?? const []) {
          if (!mounted) return;
          if (audioData is! Map) {
            _retrySourcesIncomplete = true;
            _errorMessage =
                AppLocalizations.of(context)!.asrLegacyRetryUnavailable;
            continue;
          }
          final url = audioData['url'];
          if (url is String && url.isNotEmpty) {
            _selectedAudios.add(
              SelectedAudio(bytes: Uint8List(0), name: url, format: 'url'),
            );
            continue;
          }
          final bytesStr = audioData['bytes'];
          if (bytesStr is! String) {
            _retrySourcesIncomplete = true;
            _errorMessage =
                AppLocalizations.of(context)!.asrLegacyRetryUnavailable;
            continue;
          }
          final byteLength = await validateAsrLegacyBase64AudioByteLength(
            bytesStr,
            checkCanceled: () => throwIfAsrAudioCanceled(_retryLoadCancelToken),
          );
          if (!mounted) return;
          throwIfAsrAudioCanceled(_retryLoadCancelToken);
          if (byteLength == null) {
            _retrySourcesIncomplete = true;
            _errorMessage =
                AppLocalizations.of(context)!.asrLegacyRetryUnavailable;
            continue;
          }
          _selectedAudios.add(
            SelectedAudio(
              bytes: Uint8List(0),
              byteLength: byteLength,
              loadBytesWithCancellation: (cancelToken) async {
                throwIfAsrAudioCanceled(cancelToken);
                final bytes = await decodeAsrLegacyBase64Audio(
                  bytesStr,
                  checkCanceled: () => throwIfAsrAudioCanceled(cancelToken),
                );
                throwIfAsrAudioCanceled(cancelToken);
                if (bytes.isEmpty) throw const FormatException('音频数据为空');
                return bytes;
              },
              name: audioData['name'] as String? ?? 'audio',
              format: audioData['format'] as String? ?? 'wav',
            ),
          );
        }
      }
      if (_selectedAudios.isEmpty) {
        if (!mounted) return;
        _retrySourcesIncomplete = true;
        _errorMessage ??= AppLocalizations.of(context)!.asrRetryUnavailable;
      }
    } catch (_) {
      if (!mounted) return;
      _selectedAudios.clear();
      _retrySourcesIncomplete = true;
      _errorMessage = AppLocalizations.of(context)!.asrRetryDataUnreadable;
    } finally {
      _retryLoading = false;
      if (mounted) setState(() {});
    }
  }

  List<AsrChunkResult> _readPriorChunks(dynamic rawChunks) {
    if (rawChunks == null) return const [];
    if (rawChunks is! List) {
      throw const AsrRetryChunkCheckpointUnavailableException();
    }
    final chunks = <AsrChunkResult>[];
    for (final value in rawChunks) {
      if (value is! Map ||
          !AsrChunkStatus.values.any(
            (status) => status.name == value['status'],
          )) {
        throw const AsrRetryChunkCheckpointUnavailableException();
      }
      chunks.add(AsrChunkResult.fromMap(Map<String, dynamic>.from(value)));
    }
    return chunks;
  }

  Future<SelectedAudio> _loadReferencedAudio(
    Map<String, dynamic> data,
    dynamic rawChunks, {
    String? configuredApiKey,
  }) async {
    final reference = AsrAudioReference.fromMap(
      data,
      configuredApiKey: configuredApiKey,
    );
    if (reference.requiresSourceReselection) {
      throw const AsrRetrySourceReselectionException();
    }
    if (reference.isUrl) {
      final url = reference.url;
      if (url == null || url.isEmpty) throw const FormatException();
      return SelectedAudio(
        bytes: Uint8List(0),
        name: url,
        format: 'url',
        priorChunks: _readPriorChunks(rawChunks),
        audioReference: reference,
      );
    }
    await _retryAudioStore.verifyPresent(
      reference,
      configuredApiKey: configuredApiKey,
    );
    return SelectedAudio(
      bytes: Uint8List(0),
      loadBytesWithCancellation: (cancelToken) => _retryAudioStore.load(
        reference,
        configuredApiKey: configuredApiKey,
        cancelToken: cancelToken,
      ),
      byteLength: reference.byteLength,
      name: reference.name,
      format: reference.format,
      audioReference: reference,
      priorChunks: _readPriorChunks(rawChunks),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    ref.watch(providerEntriesProvider);
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: ConstrainedText(
          l10n.asrPageTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        centerTitle: true,
        actions: [
          PopupMenuButton<String>(
            tooltip: l10n.asrCompressionTooltip,
            enabled: !_isProcessing && !_retryLoading,
            icon: Stack(clipBehavior: Clip.none, children: [
              const Icon(Icons.settings_outlined),
              if (_taskCompressionOverride != null)
                Positioned(
                    right: -2,
                    top: -2,
                    child: Icon(Icons.circle, size: 9, color: cs.primary)),
            ]),
            onSelected: (value) => setState(() =>
                _taskCompressionOverride = value == 'follow' ? null : value),
            itemBuilder: (context) => [
              CheckedPopupMenuItem(
                  value: 'follow',
                  checked: _taskCompressionOverride == null,
                  child: _compressionMenuItem(l10n.asrCompressionFollowProvider,
                      _providerCompressionLabel())),
              CheckedPopupMenuItem(
                  value: 'none',
                  checked: _taskCompressionOverride == 'none',
                  child: _compressionMenuItem(l10n.providerCompressionNone,
                      l10n.providerCompressionWavDescription)),
              CheckedPopupMenuItem(
                  value: 'flac',
                  checked: _taskCompressionOverride == 'flac',
                  child: _compressionMenuItem(l10n.providerCompressionFlac,
                      l10n.providerCompressionFlacDescription)),
              CheckedPopupMenuItem(
                  value: 'adpcm',
                  checked: _taskCompressionOverride == 'adpcm',
                  child: _compressionMenuItem(l10n.providerCompressionAdpcm,
                      l10n.providerCompressionAdpcmDescription)),
            ],
          ),
          IconButton(
              tooltip: l10n.asrClearTooltip,
              onPressed:
                  (_selectedAudios.isEmpty && !_retrySourcesIncomplete) ||
                          _isProcessing ||
                          _retryLoading
                      ? null
                      : _confirmClearAll,
              icon: const Icon(Icons.delete_outline),
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48)),
        ],
      ),
      body: Column(
        children: [
          // Model selector (nicely styled)
          _buildModelSelector(cs),

          // Audio source buttons
          _buildAudioSourceBar(cs),

          // Audio info area
          Expanded(
            child: _selectedAudios.isEmpty
                ? _buildEmptyState(cs)
                : _buildAudioInfo(cs),
          ),

          // Error message
          if (_retrySourcesIncomplete || _errorMessage != null)
            _buildErrorBanner(cs),

          // Transcription result
          if (_transcriptionResult != null) _buildResultBanner(cs),
        ],
      ),
      bottomNavigationBar:
          NotificationAvoidanceObstacle(child: _buildBottomBar(cs)),
    );
  }

  // ==================================================================
  // Model Selector — nicely styled, pill-shaped dropdown
  // ==================================================================

  Widget _buildModelSelector(ColorScheme cs) {
    final modelOptions = _getAsrModelOptions(ref);

    // No models configured — show configure prompt (like TTS page)
    if (modelOptions.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: cs.errorContainer.withValues(alpha: 0.3),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: cs.error.withValues(alpha: 0.3)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Icon(Icons.warning_amber_rounded, size: 20, color: cs.error),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  AppLocalizations.of(context)!.asrModel,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              TextButton(
                onPressed: () {
                  final entryId = _getFirstAsrEntryId(ref);
                  if (entryId != null) {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ProviderConfigPage(entryId: entryId),
                      ),
                    );
                  } else {
                    Navigator.pushNamed(context, '/settings');
                  }
                },
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  foregroundColor: cs.error,
                ),
                child: ConstrainedText(
                  AppLocalizations.of(context)!.configure,
                  style: const TextStyle(fontSize: 12),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final selectedIndex = _selectedModelOptionIndex(modelOptions);
    final modelLabel = AppLocalizations.of(context)!.asrModel;
    final modelLabelStyle = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w500,
      color: cs.onSurfaceVariant,
    );
    final modelIcon = Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        color: cs.primary.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(8),
      ),
      // 机器人图标，与对话页面输入框的模型标识一致（同 OCR 页面）
      child: Icon(Icons.smart_toy_outlined, size: 16, color: cs.primary),
    );
    final modelDropdown = Container(
      height: 34,
      decoration: BoxDecoration(
        color: cs.surface.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.3)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          dropdownColor: StroomMenuStyle.surface(context),
          borderRadius: StroomMenuStyle.borderRadius,
          value: selectedIndex,
          hint: ConstrainedText(
            _modelSelectionRequired || _selectedModelReference != null
                ? AppLocalizations.of(context)!.reselectModel
                : AppLocalizations.of(context)!.selectAsrModel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          isDense: true,
          isExpanded: true,
          icon: Icon(
            Icons.keyboard_arrow_down_rounded,
            size: 20,
            color: cs.primary,
          ),
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: cs.onSurface,
          ),
          onChanged: _isProcessing || _retryLoading
              ? null
              : (idx) {
                  if (idx == null || idx >= modelOptions.length) return;
                  final option = modelOptions[idx];
                  final newReference = {
                    'configId': option.configId,
                    'modelId': option.modelId,
                  };
                  final resetRetryState = _modelSelectionRequired ||
                      !_sameModelReference(
                        _selectedModelReference,
                        newReference,
                      );
                  setState(() {
                    _selectedModelReference = newReference;
                    _modelSelectionRequired = false;
                    _errorMessage = null;
                    if (resetRetryState) {
                      _retryConfigSnapshot = null;
                      _clearCompletedChunkCheckpoints();
                    }
                  });
                },
          items: List.generate(modelOptions.length, (i) {
            final opt = modelOptions[i];
            final modelName =
                opt.model.name.isNotEmpty ? opt.model.name : opt.model.modelId;
            final displayText = opt.providerName.isNotEmpty
                ? '$modelName | ${opt.providerName}'
                : modelName;
            return DropdownMenuItem<int>(
              value: i,
              child: ConstrainedText(
                displayText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            );
          }),
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Container(
        decoration: BoxDecoration(
          color: cs.surface.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.4)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final labelPainter = TextPainter(
              text: TextSpan(
                text: modelLabel,
                style:
                    DefaultTextStyle.of(context).style.merge(modelLabelStyle),
              ),
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
            )..layout();
            final needsStackedLayout =
                28 + 10 + labelPainter.width + 8 + 104 > constraints.maxWidth;

            if (needsStackedLayout) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      modelIcon,
                      const SizedBox(width: 10),
                      Expanded(
                        child: ConstrainedText(
                          modelLabel,
                          style: modelLabelStyle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SizedBox(width: double.infinity, child: modelDropdown),
                ],
              );
            }

            return Row(
              children: [
                modelIcon,
                const SizedBox(width: 10),
                Text(modelLabel, style: modelLabelStyle),
                const SizedBox(width: 8),
                Expanded(child: modelDropdown),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildAudioSourceBar(ColorScheme cs) {
    final sourceControlsDisabled = _isProcessing || _retryLoading;
    // URL upload mode: the provider downloads from a public link, so the
    // local file pickers don't apply — offer a link input instead.
    if (_getCurrentUploadMethod() == AudioUploadMethod.url) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: SizedBox(
          height: 48,
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: sourceControlsDisabled ? null : _showUrlInputDialog,
            style: ElevatedButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            icon: const Icon(Icons.link, size: 20),
            label: ConstrainedText(
              AppLocalizations.of(context)!.enterPublicAudioUrl,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 48,
              child: ElevatedButton.icon(
                onPressed:
                    sourceControlsDisabled ? null : _showAudioSourceSheet,
                style: ElevatedButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                icon: const Icon(Icons.mic, size: 20),
                label: ConstrainedText(
                  AppLocalizations.of(context)!.recordingSelection,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: SizedBox(
              height: 48,
              child: ElevatedButton.icon(
                onPressed:
                    sourceControlsDisabled ? null : _showAudioSourceSheet,
                style: ElevatedButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                icon: const Icon(Icons.audio_file_outlined, size: 20),
                label: ConstrainedText(
                  AppLocalizations.of(context)!.audioFiles,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(ColorScheme cs) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.multitrack_audio_outlined,
                  size: 64,
                  color: cs.onSurfaceVariant.withValues(alpha: 0.4),
                ),
                const SizedBox(height: 16),
                Text(
                  AppLocalizations.of(context)!.noAudioSelected,
                  style: TextStyle(
                    fontSize: 16,
                    color: cs.onSurfaceVariant.withValues(alpha: 0.6),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  AppLocalizations.of(context)!.supportedAudioFormats,
                  style: TextStyle(
                    fontSize: 13,
                    color: cs.onSurfaceVariant.withValues(alpha: 0.4),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAudioInfo(ColorScheme cs) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: ListView(
        children: [
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: cs.outlineVariant, width: 0.5),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.audiotrack, size: 48, color: cs.primary),
                  const SizedBox(height: 12),
                  Text(
                    AppLocalizations.of(context)!
                        .asrSelectedAudioCount(_selectedAudios.length),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurface,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _isProcessing || _retryLoading
                          ? null
                          : _getCurrentUploadMethod() == AudioUploadMethod.url
                              ? _showUrlInputDialog
                              : _showAudioSourceSheet,
                      icon: const Icon(Icons.refresh, size: 18),
                      label: ConstrainedText(
                        AppLocalizations.of(context)!.asrReselect,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Center(
              child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                      AppLocalizations.of(context)!.asrLongPressToReorder,
                      style: TextStyle(
                          fontSize: 12, color: cs.onSurfaceVariant)))),
          ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            itemCount: _selectedAudios.length,
            onReorderItem: (oldIndex, newIndex) {
              if (_isProcessing || _retryLoading) return;
              setState(() =>
                  reorderAsrAudioItems(_selectedAudios, oldIndex, newIndex));
            },
            itemBuilder: (context, index) {
              final audio = _selectedAudios[index];
              final card = Card(
                  elevation: 0,
                  margin: const EdgeInsets.symmetric(vertical: 3),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                      side: BorderSide(color: cs.outlineVariant, width: 0.5)),
                  child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      child: Row(children: [
                        Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                                color: cs.primary.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(8)),
                            child: Icon(
                                audio.isUrl ? Icons.link : Icons.audiotrack,
                                size: 18,
                                color: cs.primary)),
                        const SizedBox(width: 12),
                        Expanded(
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                              ConstrainedText('${index + 1}. ${audio.name}',
                                  style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                      color: cs.onSurface),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis),
                              const SizedBox(height: 2),
                              Text(
                                  audio.isUrl
                                      ? AppLocalizations.of(context)!
                                          .asrUrlLabel
                                      : '${formatDisplayName(audio.format)}  |  ${_formatFileSize(audio.byteLength)}',
                                  style: TextStyle(
                                      fontSize: 11, color: cs.onSurfaceVariant))
                            ])),
                        IconButton(
                            icon: Icon(Icons.close, size: 16, color: cs.error),
                            onPressed: _isProcessing || _retryLoading
                                ? null
                                : () => _removeAudio(index)),
                      ])));
              return KeyedSubtree(
                  key: ValueKey(audio),
                  child: _isProcessing || _retryLoading
                      ? card
                      : ReorderableDelayedDragStartListener(
                          index: index, child: card));
            },
          ),
        ],
      ),
    );
  }

  Widget _compressionMenuItem(String title, String detail) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(title),
          Text(detail,
              style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant))
        ],
      );

  String _providerCompressionLabel() {
    final options = _getAsrModelOptions(ref);
    final index = _selectedModelOptionIndex(options);
    if (index == null)
      return AppLocalizations.of(context)!.providerCompressionAuto;
    final compression = _configForModelOption(options[index]).compression;
    final strings = AppLocalizations.of(context)!;
    return switch (compression) {
      'none' => strings.providerCompressionNone,
      'flac' => strings.providerCompressionFlac,
      'adpcm' => strings.providerCompressionAdpcm,
      _ => strings.providerCompressionAuto,
    };
  }

  Future<void> _confirmClearAll() async {
    final strings = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
              title: Text(strings.asrClearTitle),
              content: Text(strings.asrClearDescription),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: Text(strings.cancel)),
                TextButton(
                    onPressed: () => Navigator.pop(context, true),
                    style: TextButton.styleFrom(
                        foregroundColor: Theme.of(context).colorScheme.error),
                    child: Text(strings.clear))
              ],
            ));
    if (confirmed == true && mounted) _clearAll();
  }

  void _removeAudio(int index) {
    if (index < 0 || index >= _selectedAudios.length) return;
    setState(() {
      _selectedAudios.removeAt(index);
      if (!_retrySourcesIncomplete) _errorMessage = null;
      _transcriptionResult = null;
    });
  }

  Widget _buildErrorBanner(ColorScheme cs) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      color: cs.errorContainer,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              Icons.error_outline,
              color: cs.onErrorContainer,
              size: 18,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _retrySourcesIncomplete
                      ? (_errorMessage ??
                          AppLocalizations.of(context)!.asrRetryIncomplete)
                      : _errorMessage!,
                  style: TextStyle(color: cs.onErrorContainer, fontSize: 13),
                ),
                if (_lastRawRequest != null || _lastRawResponse != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: TextButton.icon(
                      icon: const Icon(Icons.preview, size: 14),
                      label: ConstrainedText(
                        AppLocalizations.of(context)!.asrErrorDetails,
                        style: TextStyle(fontSize: 12),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onPressed: () => _showErrorDetailDialog(context),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        foregroundColor: cs.onErrorContainer,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(Icons.close, color: cs.onErrorContainer, size: 18),
            onPressed: () => setState(() {
              _errorMessage = null;
              _lastRawRequest = null;
              _lastRawResponse = null;
            }),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
          ),
        ],
      ),
    );
  }

  Widget _buildResultBanner(ColorScheme cs) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      color: cs.primaryContainer.withValues(alpha: 0.5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.check_circle, color: cs.primary, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  AppLocalizations.of(context)!.asrResultSaved,
                  style: TextStyle(
                    color: cs.onPrimaryContainer,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                ConstrainedText(
                  _transcriptionResult!,
                  style: TextStyle(color: cs.onPrimaryContainer, fontSize: 12),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(Icons.close, color: cs.onPrimaryContainer, size: 18),
            onPressed: () => setState(() => _transcriptionResult = null),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomBar(ColorScheme cs) {
    return SafeArea(
      top: false,
      child: Container(
        key: const Key('asr_bottom_bar'),
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        decoration: BoxDecoration(
          color: cs.surface,
          border: Border(top: BorderSide(color: cs.outlineVariant, width: 0.5)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Save-to folder selector (above start button)
            _buildSaveToSelector(),
            const SizedBox(height: 4),
            if (_selectedAudios.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  AppLocalizations.of(context)!
                      .asrSelectedAudioCountShort(_selectedAudios.length),
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
              ),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton.icon(
                onPressed: _selectedAudios.isEmpty ||
                        _isProcessing ||
                        _retryLoading ||
                        _retrySourcesIncomplete
                    ? null
                    : _startTranscription,
                icon: _isProcessing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.transcribe, size: 20),
                label: ConstrainedText(
                  _isProcessing
                      ? AppLocalizations.of(context)!.asrWorking
                      : AppLocalizations.of(context)!.asrStart,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ==================================================================
  // Save-to Folder Selector
  // ==================================================================

  Widget _buildSaveToSelector() {
    final l10n = AppLocalizations.of(context)!;
    return SaveToFolderSelector(
      label: l10n.saveTo,
      folder: _saveFolder.isEmpty ? l10n.rootFolder : _saveFolder,
      onTap: _pickSaveFolder,
    );
  }

  Future<void> _pickSaveFolder() async {
    final folders = await TextManifest.getAllFolders();
    if (!mounted) return;
    final result = await FolderPickerDialog.show(
      context,
      currentFolder: _saveFolder,
      availableFolders: folders,
      title: AppLocalizations.of(context)!.chooseSaveFolder,
      onCreateFolder: (name) async {
        await TextManifest.addFolder(name);
        return null;
      },
      onRefreshFolders: () async => TextManifest.getAllFolders(),
    );
    if (result != null && mounted) {
      setState(() => _saveFolder = result);
    }
  }

  // ==================================================================
  // Audio Source Methods
  // ==================================================================

  /// The upload method of the currently selected ASR provider.
  AudioUploadMethod _getCurrentUploadMethod() {
    final modelOptions = _getAsrModelOptions(ref);
    final idx = _selectedModelOptionIndex(modelOptions);
    if (idx == null) {
      if (_retryLoading) return AudioUploadMethod.multipart;
      return _retryConfigSnapshot?.uploadMethod == AudioUploadMethod.url.name ||
              _selectedAudios.any((audio) => audio.format == 'url')
          ? AudioUploadMethod.url
          : AudioUploadMethod.multipart;
    }
    try {
      return _configForModelOption(modelOptions[idx]).uploadMethod;
    } on StateError {
      return AudioUploadMethod.multipart;
    }
  }

  AsrConfig _configForModelOption(_ModelOption option) =>
      _retryConfigSnapshot?.toConfig(
        apiKey: option.apiKey,
        liveHost: option.host,
        liveModel: option.model.modelId,
        credentialRef: option.credentialRef,
        credentialOrigin:
            option.providerTypeConfig['credentialOrigin'] as String?,
        credentialConnector:
            option.providerTypeConfig['credentialConnector'] as String?,
        credentialOwnerType:
            option.providerTypeConfig['credentialOwnerType'] as String?,
      ) ??
      createAsrConfigFromProviderModel(
        host: option.host,
        apiKey: option.apiKey,
        model: option.model,
        providerTypeConfig: option.providerTypeConfig,
        credentialRef: option.credentialRef,
      );

  int? _selectedModelOptionIndex(List<_ModelOption> options) {
    if (options.isEmpty || _modelSelectionRequired) return null;
    final reference = _selectedModelReference;
    if (reference == null) return 0;
    if (resolveProviderModel(
          ref.read(providerEntriesProvider),
          'asr',
          reference,
        ) ==
        null) {
      return null;
    }
    final index = options.indexWhere(
      (option) =>
          option.configId == reference['configId'] &&
          option.modelId == reference['modelId'],
    );
    return index < 0 ? null : index;
  }

  bool _sameModelReference(
    Map<String, String>? left,
    Map<String, String> right,
  ) =>
      left?['configId'] == right['configId'] &&
      left?['modelId'] == right['modelId'];

  void _clearCompletedChunkCheckpoints() {
    for (var index = 0; index < _selectedAudios.length; index++) {
      final audio = _selectedAudios[index];
      _selectedAudios[index] = audio.copyForChunkCheckpointReset();
    }
  }

  /// Ask the user for a public audio URL (URL upload mode) and add it as
  /// a URL entry. The provider downloads the file server-side, so no bytes
  /// are read on the device.
  Future<void> _showUrlInputDialog() async {
    final feedback = StroomFeedback.capture(context);
    final strings = AppLocalizations.of(context)!;
    final url = await showDialog<String>(
      context: context,
      builder: (_) => const _UrlInputDialog(),
    );
    if (url == null || url.isEmpty) return;
    // Skip duplicates (identical URL twice would create duplicate tasks and
    // duplicate text records).
    if (_selectedAudios.any((a) => a.isUrl && a.name == url)) {
      if (mounted) {
        feedback.show(
          kind: IslandFeedbackKind.warning,
          content: Text(strings.linkAlreadyAdded),
        );
      }
      return;
    }
    if (mounted) {
      setState(() {
        _selectedAudios.add(
          SelectedAudio(bytes: Uint8List(0), name: url, format: 'url'),
        );
        _errorMessage = null;
        _transcriptionResult = null;
      });
    }
  }

  /// Show a bottom sheet with available audio source options as ChoiceCards.
  void _showAudioSourceSheet() {
    final cs = Theme.of(context).colorScheme;
    showModalBottomSheet(
      context: context,
      constraints: modalBottomSheetWidthConstraints(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 32,
                height: 4,
                decoration: BoxDecoration(
                  color: cs.onSurfaceVariant.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 24),
              Text(
                AppLocalizations.of(context)!.chooseAudioSource,
                style: Theme.of(context)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 24),
              Column(
                children: [
                  ChoiceCard(
                    icon: Icons.library_music_outlined,
                    title: AppLocalizations.of(context)!.inAppRecordings,
                    subtitle:
                        AppLocalizations.of(context)!.chooseGeneratedRecordings,
                    color: Colors.green,
                    onTap: () {
                      Navigator.pop(ctx);
                      _showInAppAudioPicker();
                    },
                  ),
                  const SizedBox(height: 8),
                  ChoiceCard(
                    icon: Icons.audio_file_outlined,
                    title: AppLocalizations.of(context)!.systemAudioFiles,
                    subtitle:
                        AppLocalizations.of(context)!.chooseDeviceAudioFiles,
                    color: Colors.blue,
                    onTap: () {
                      Navigator.pop(ctx);
                      _pickAudioFile();
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Pick audio files from the device storage (supports multi-select).
  String _resolveSelectedAudioFormat(
    Uint8List bytes, {
    required String fallbackFormat,
  }) {
    if (detectAudioFormat(bytes) == 'wav') {
      validateWavContainer(bytes);
    }
    return resolveAudioFormat(bytes, fallbackFormat: fallbackFormat);
  }

  Future<void> _pickAudioFile() async {
    final feedback = StroomFeedback.capture(context);
    final strings = AppLocalizations.of(context)!;
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.audio,
        initialDirectory: SystemPickDirectories.music(),
      );
      if (files.isEmpty) return;

      final newAudios = <SelectedAudio>[];
      for (final file in files) {
        final audio = SelectedAudio(
          bytes: Uint8List(0),
          byteLength: file.lengthSync() ?? 0,
          loadBytesWithCancellation: (cancelToken) async {
            final bytes = await readAsrAudioStream(
              file.readAsByteStream(),
              cancelToken: cancelToken,
            );
            throwIfAsrAudioCanceled(cancelToken);
            if (bytes.isEmpty) throw const FormatException('音频数据为空');
            return bytes;
          },
          name: file.name,
          format: _detectFormat(file.name),
          resolveFormat: (bytes) => _resolveSelectedAudioFormat(
            bytes,
            fallbackFormat: _detectFormat(file.name),
          ),
        );
        await audio.validateFormatAndReleaseLoadedBytes(
          loadForValidation: file.readAsBytes,
        );
        if (!mounted) return;
        newAudios.add(audio);
      }

      if (newAudios.isEmpty) {
        if (mounted) {
          feedback.show(
              kind: IslandFeedbackKind.warning,
              content: Text(strings.cannotReadAudioFile));
        }
        return;
      }

      setState(() {
        _selectedAudios.addAll(newAudios);
        _errorMessage = null;
        _transcriptionResult = null;
      });
    } catch (e) {
      if (mounted) {
        feedback.show(
            kind: IslandFeedbackKind.error,
            content: Text(strings.chooseAudioFileFailed(e.toString())));
      }
    }
  }

  /// Show a dialog to pick from in-app audio recordings using the unified
  /// media picker (matching the OCR image picker pattern).
  Future<void> _showInAppAudioPicker() async {
    final feedback = StroomFeedback.capture(context);
    final strings = AppLocalizations.of(context)!;
    List<AudioRecord> selectedRecords = const [];
    final result = await showMediaPickerDialog<AudioRecord>(
      context,
      MediaPickerConfig<AudioRecord>(
        title: AppLocalizations.of(context)!.chooseInAppRecording,
        emptyIcon: Icons.multitrack_audio_outlined,
        emptyText: AppLocalizations.of(context)!.noRecordings,
        fileIcon: Icons.audiotrack,
        fileIconColor: Colors.green,
        multiSelect: true,
        loadRecords: () async {
          await ref.read(audioRecordsProvider.notifier).loadRecords();
          return ref.read(audioRecordsProvider);
        },
        loadFolders: () => FileManifest.getAllFolders(),
        onRecordsPicked: (records) async {
          selectedRecords = List<AudioRecord>.of(records);
        },
        displayName: (record) => record.name,
        subtitleBuilder: (record) => Text(
          [
            formatDisplayName(record.format),
            _formatFileSize(record.size),
            if (record.duration > 0)
              AppLocalizations.of(context)!.durationSeconds(record.duration),
          ].join(' · '),
          style: const TextStyle(fontSize: 12, color: Colors.grey),
        ),
      ),
    );

    if (result == null || result.isEmpty || !mounted) return;

    final newAudios = <SelectedAudio>[];
    try {
      for (final record in selectedRecords) {
        final audio = SelectedAudio(
          bytes: Uint8List(0),
          byteLength: record.size,
          loadBytesWithCancellation: (cancelToken) async {
            throwIfAsrAudioCanceled(cancelToken);
            final bytes = await FileManifest.readFileCancellable(
              record.storagePath,
              cancelToken: cancelToken,
            );
            throwIfAsrAudioCanceled(cancelToken);
            if (bytes == null || bytes.isEmpty) {
              throw const FormatException('无法读取音频文件');
            }
            return bytes;
          },
          name: record.name,
          format: record.format,
          resolveFormat: (bytes) =>
              _resolveSelectedAudioFormat(bytes, fallbackFormat: record.format),
        );
        await audio.validateFormatAndReleaseLoadedBytes();
        newAudios.add(audio);
      }
    } catch (error) {
      if (mounted) {
        feedback.show(
            kind: IslandFeedbackKind.error,
            content: Text(strings.chooseAudioFileFailed(error.toString())));
      }
      return;
    }

    if (!mounted) return;
    setState(() {
      _selectedAudios.addAll(newAudios);
      _errorMessage = null;
      _transcriptionResult = null;
    });
  }

  void _clearAll() {
    setState(() {
      _selectedAudios.clear();
      _retrySourcesIncomplete = false;
      _errorMessage = null;
      _transcriptionResult = null;
      // Clearing a retry's source set abandons that retry. A later selection
      // must create a new task so incomplete saved sources remain recoverable.
      _retryTaskId = null;
    });
  }

  // ==================================================================
  // ASR Processing
  // ==================================================================

  void _startTranscription() {
    if (_isProcessing ||
        _retryLoading ||
        _selectedAudios.isEmpty ||
        _retrySourcesIncomplete) {
      return;
    }

    final modelOptions = _getAsrModelOptions(ref);
    if (modelOptions.isEmpty) {
      setState(() {
        _errorMessage = AppLocalizations.of(context)!.asrNeedsProvider;
      });
      return;
    }
    final modelIndex = _selectedModelOptionIndex(modelOptions);
    if (modelIndex == null) {
      setState(() {
        _modelSelectionRequired = true;
        _errorMessage = AppLocalizations.of(context)!.asrModelUnavailable;
      });
      return;
    }

    final selectedOption = modelOptions[modelIndex];
    final AsrConfig config;
    try {
      final providerConfig = _configForModelOption(selectedOption);
      config = _taskCompressionOverride == null
          ? providerConfig
          : providerConfig.copyWith(compression: _taskCompressionOverride);
    } on StateError catch (error) {
      setState(() {
        _selectedModelReference = null;
        _modelSelectionRequired = true;
        _retryConfigSnapshot = null;
        _errorMessage = '$error';
      });
      return;
    }
    final uploadMethod = config.uploadMethod;

    final hasFileEntries = _selectedAudios.any((audio) => !audio.isUrl);
    final hasUrlEntries = _selectedAudios.any((audio) => audio.isUrl);
    if (uploadMethod == AudioUploadMethod.url && hasFileEntries) {
      setState(() {
        _errorMessage = AppLocalizations.of(context)!.asrUrlProviderRemoveFiles;
      });
      return;
    }
    if (uploadMethod != AudioUploadMethod.url && hasUrlEntries) {
      setState(() {
        _errorMessage = AppLocalizations.of(context)!.asrFileProviderRemoveUrls;
      });
      return;
    }

    final audios = List<AsrTaskAudio>.unmodifiable(
      _selectedAudios.map(
        (audio) => AsrTaskAudio(
          bytes: audio.bytes,
          loadBytesWithCancellation:
              audio.hasCustomLoader ? audio.loadBytesWithCancellation : null,
          byteLength: audio.byteLength,
          resolveFormat: audio.resolveFormat == null
              ? null
              : (bytes) {
                  final format = audio.resolveFormat!(bytes);
                  if (audio.format != format ||
                      audio.byteLength != bytes.length) {
                    audio.format = format;
                    audio.byteLength = bytes.length;
                    if (mounted && _selectedAudios.contains(audio)) {
                      setState(() {});
                    }
                  }
                  return format;
                },
          onSourceReleased: audio.releaseSource,
          name: audio.name,
          format: audio.format,
          audioReference: audio.audioReference,
          priorChunks: audio.priorChunks,
          resetChunkCheckpoint: audio.resetChunkCheckpoint,
        ),
      ),
    );
    final modelReference = {
      'configId': selectedOption.configId,
      'modelId': selectedOption.modelId,
    };
    final saveFolder = _saveFolder;
    final bgNotifier = ref.read(backgroundTasksProvider.notifier);
    final textNotifier = ref.read(textRecordsProvider.notifier);
    final progress = ref.read(longRunningProgressNotifierProvider.notifier);
    final scheduler = AsrTaskScheduler(
      notifier: bgNotifier,
      config: config,
      audios: audios,
      saveFolder: saveFolder,
      modelReference: modelReference,
      sourceTaskId: _retryTaskId,
      compressionOverride: _taskCompressionOverride,
      progress: progress,
      progressVisibilityOwner: _progressVisibilityOwner,
      isProgressOwnerVisible: () => mounted && _routeVisible,
      retryStore: _retryAudioStore,
      serviceFactory: widget.asrServiceFactory,
      onSaved: () => unawaited(textNotifier.loadRecords()),
    );

    setState(() {
      _isProcessing = true;
      _errorMessage = null;
    });
    try {
      final running = scheduler.start();
      _progressNotifier = progress;
      _visibleProgressTaskIds.addAll(scheduler.taskIds);
      for (final taskId in _visibleProgressTaskIds) {
        progress.setHidden(
          taskId,
          true,
          owner: _progressVisibilityOwner,
        );
      }
      unawaited(running.whenComplete(_releaseProgressVisibility));
    } catch (error) {
      if (mounted) {
        setState(() {
          _isProcessing = false;
          _errorMessage = AppLocalizations.of(context)!
              .asrTaskStartFailed(error.toString());
        });
      }
      return;
    }

    final onNavigateBack = widget.onNavigateBack;
    if (mounted) {
      if (onNavigateBack != null) {
        onNavigateBack();
      } else {
        Navigator.pop(context);
      }
    }
  }

  // ==================================================================
  // Error Detail Dialog
  // ==================================================================

  /// Show a dialog with full request/response details for the last error.
  void _showErrorDetailDialog(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        child: Container(
          constraints: BoxConstraints(
            maxWidth: 600,
            maxHeight: MediaQuery.of(ctx).size.height * 0.8,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ErrorDetailDialogHeader(
                title: AppLocalizations.of(ctx)!.asrErrorDetails,
                onClose: () => Navigator.pop(ctx),
              ),
              // Body with scrollable content
              Flexible(
                child: _lastRawRequest != null || _lastRawResponse != null
                    ? ListView(
                        padding: const EdgeInsets.all(16),
                        shrinkWrap: true,
                        children: [
                          if (_lastRawRequest != null) ...[
                            _buildJsonBlock(
                              AppLocalizations.of(ctx)!.chatRequest,
                              _lastRawRequest,
                              isDark,
                            ),
                            const SizedBox(height: 12),
                          ],
                          if (_lastRawResponse != null)
                            _buildJsonBlock(
                              AppLocalizations.of(ctx)!.chatResponse,
                              _lastRawResponse,
                              isDark,
                            ),
                        ],
                      )
                    : Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(
                          child: Text(
                            AppLocalizations.of(ctx)!.chatNoErrorDetails,
                            style: TextStyle(
                              color: Colors.grey,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Render a JSON data block with monospace text.
  Widget _buildJsonBlock(String label, dynamic data, bool isDark) {
    final encoder = const JsonEncoder.withIndent('  ');
    final sanitized = DataSanitizer.sanitizeForDisplay(data);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$label:',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: isDark ? Colors.grey[400] : Colors.grey[700],
          ),
        ),
        const SizedBox(height: 2),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: isDark ? Colors.black : Colors.grey[300],
            borderRadius: BorderRadius.circular(8),
          ),
          child: SelectableText(
            encoder.convert(sanitized),
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 11,
              color: isDark ? Colors.grey[300] : Colors.grey[800],
            ),
          ),
        ),
      ],
    );
  }

  // ==================================================================
  // Helpers
  // ==================================================================

  String _detectFormat(String? name) {
    if (name == null) return 'wav';
    final lower = name.toLowerCase();
    if (lower.endsWith('.mp3')) return 'mp3';
    if (lower.endsWith('.mp4')) return 'mp4';
    if (lower.endsWith('.m4a')) return 'm4a';
    if (lower.endsWith('.ogg')) return 'ogg';
    if (lower.endsWith('.flac')) return 'flac';
    if (lower.endsWith('.aac')) return 'aac';
    if (lower.endsWith('.opus')) return 'opus';
    if (lower.endsWith('.wma')) return 'wma';
    if (lower.endsWith('.webm')) return 'webm';
    return 'wav';
  }

  String _formatFileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

/// Dialog asking for a public audio URL (URL upload mode).
///
/// Owns its [TextEditingController] and error state so the controller is
/// disposed reliably with the dialog's lifecycle.
class _UrlInputDialog extends StatefulWidget {
  const _UrlInputDialog();

  @override
  State<_UrlInputDialog> createState() => _UrlInputDialogState();
}

class _UrlInputDialogState extends State<_UrlInputDialog> {
  final TextEditingController _controller = TextEditingController();
  final MaterialStatesController _hintStatesController =
      MaterialStatesController();
  String? _errorText;

  @override
  void dispose() {
    _controller.dispose();
    _hintStatesController.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _controller.text.trim();
    if (!value.startsWith('http://') && !value.startsWith('https://')) {
      setState(() => _errorText = AppLocalizations.of(context)!.asrInvalidUrl);
      return;
    }
    Navigator.pop(context, value);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: ConstrainedText(
        AppLocalizations.of(context)!.asrEnterAudioUrl,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            AppLocalizations.of(context)!.asrUrlProviderHelp,
            style: TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 12),
          Semantics(
            hint: 'https://example.com/audio.mp3',
            child: TextField(
              controller: _controller,
              statesController: _hintStatesController,
              keyboardType: TextInputType.url,
              autofocus: true,
              decoration: InputDecoration(
                hint: ExcludeSemantics(
                  child: ConstrainedInputHint(
                    'https://example.com/audio.mp3',
                    statesController: _hintStatesController,
                    hasError: _errorText != null,
                  ),
                ),
                border: const OutlineInputBorder(),
                isDense: true,
                errorText: _errorText,
              ),
              onSubmitted: (_) => _submit(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: ConstrainedText(
            AppLocalizations.of(context)!.cancel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        FilledButton(
          onPressed: _submit,
          child: ConstrainedText(
            AppLocalizations.of(context)!.add,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
