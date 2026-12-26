import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'locale_provider.dart';

import '../utils/file_manifest.dart';
import '../utils/tts_audio_stream.dart';
import 'provider_config.dart';
import 'tts_provider.dart' as tts_provider_base;
import 'tts_state_shared.dart';
export 'tts_state_shared.dart';
import '../utils/audio_trim.dart';
import '../utils/audio_utils.dart';

/// @deprecated 不再使用，保留以备外部引用。
/// 如需合成，请使用 [TTSStateNotifier.synthesize] 并传入 config。
final ttsProviderProvider = Provider<tts_provider_base.BaseTTSProvider?>((ref) {
  final entriesState = ref.watch(providerEntriesProvider);
  final ttsEntry = entriesState.entries
      .where((e) => e.name == 'TTS供应商')
      .firstOrNull;
  if (ttsEntry == null || ttsEntry.configs.isEmpty) return null;
  final config = ttsEntry.configs.first;
  if (config.host.isEmpty || config.key.isEmpty) return null;
  return tts_provider_base.createProviderFromConfig(
    config,
    locale: ref.read(localeProvider),
  );
});

/// 合成配置提供器（支持持久化）
final synthesisConfigProvider =
    StateNotifierProvider<SynthesisConfigNotifier, SynthesisConfig>((ref) {
      final notifier = SynthesisConfigNotifier();
      notifier._loading = notifier.loadConfig();
      return notifier;
    });

class SynthesisConfigNotifier extends StateNotifier<SynthesisConfig> {
  SynthesisConfigNotifier() : super(const SynthesisConfig());

  Future<void> _loading = Future<void>.value();
  Future<void> _saveQueue = Future<void>.value();
  Future<void> get ready => _loading;

  /// 已知的 voice ID 白名单（非语音名称）
  static const _knownVoiceIds = {
    'female',
    'male',
    'alloy',
    'echo',
    'fable',
    'onyx',
    'nova',
    'shimmer',
  };

  Future<void> loadConfig() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final configJson = prefs.getString('synthesis_config');
      if (configJson != null) {
        final configMap = Map<String, dynamic>.from(
          (jsonDecode(configJson) as Map).cast<String, dynamic>(),
        );
        final persistedConfig = SynthesisConfig.fromMap(configMap);
        var config = persistedConfig;
        // 统一强制为 wav 格式，忽略旧数据中的 mp3
        config = config.copyWith(format: 'wav');

        // 迁移旧 voice name → voice ID：如果 voice 包含中文字符，则是旧名称
        final voice = config.voice;
        if (voice.contains(RegExp(r'[\u4e00-\u9fff]')) ||
            (voice.isNotEmpty &&
                !_knownVoiceIds.contains(voice) &&
                !RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(voice))) {
          config = config.copyWith(voice: 'female');
          // 覆写持久化值
          late final bool persisted;
          try {
            persisted = await prefs.setString(
              'synthesis_config',
              jsonEncode(config.toMap()),
            );
          } catch (_) {
            state = persistedConfig;
            rethrow;
          }
          if (!persisted) {
            state = persistedConfig;
            return;
          }
        }

        state = config;
      }
    } catch (e) {
      debugPrint('Failed to load synthesis config: $e');
    }
  }

  Future<void> saveConfig(SynthesisConfig config) async {
    await _enqueueConfigSave((_) => config);
  }

  Future<void> _enqueueConfigSave(
    SynthesisConfig Function(SynthesisConfig current) buildConfig,
  ) {
    final save = _saveQueue.catchError((Object _) {}).then((_) async {
      await _loading;
      final config = buildConfig(state);
      final prefs = await SharedPreferences.getInstance();
      final persisted = await prefs.setString(
        'synthesis_config',
        jsonEncode(config.toMap()),
      );
      if (!persisted) {
        throw StateError('Failed to persist synthesis config');
      }
      state = config;
    });
    _saveQueue = save;
    return save;
  }

  Future<void> updateVoice(String voice) async {
    await _enqueueConfigSave((current) => current.copyWith(voice: voice));
  }

  Future<void> updateSpeed(double speed) async {
    await _enqueueConfigSave((current) => current.copyWith(speed: speed));
  }

  Future<void> updateVolume(double volume) async {
    await _enqueueConfigSave((current) => current.copyWith(volume: volume));
  }

  Future<void> updateFormat(String format) async {
    await _enqueueConfigSave((current) => current.copyWith(format: format));
  }

  Future<void> resetToDefaults() async {
    await saveConfig(const SynthesisConfig());
  }
}

/// 音频目录扫描结果
final audioRecordsProvider =
    StateNotifierProvider<AudioRecordsNotifier, List<AudioRecord>>(
      (ref) => AudioRecordsNotifier(),
    );

/// 文件夹列表提供器
final folderListProvider =
    StateNotifierProvider<FolderListNotifier, Set<String>>(
      (ref) => FolderListNotifier(),
    );

/// 文件夹列表状态管理
class FolderListNotifier extends StateNotifier<Set<String>> {
  FolderListNotifier() : super({});

  Future<void> loadFolders() async {
    final folders = await FileManifest.getAllFolders();
    state = folders;
  }

  Future<void> addFolder(String name) async {
    await FileManifest.addFolder(name);
    await loadFolders();
  }

  Future<void> removeFolder(String name) async {
    await FileManifest.removeFolder(name);
    await loadFolders();
  }
}

class AudioRecordsNotifier extends StateNotifier<List<AudioRecord>> {
  AudioRecordsNotifier() : super([]);

  Future<void> refreshAfterSave() async {
    try {
      await loadRecords();
    } catch (error) {
      // The recording is already saved. The Files tab can retry the scan.
      debugPrint('Audio library refresh failed: $error');
    }
  }

  Future<void> loadRecords() async {
    final records = await FileManifest.loadRecords();
    if (!mounted) return;
    records.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    state = List<AudioRecord>.from(records);
  }

  Future<void> deleteRecord(String id) async {
    await FileManifest.deleteRecord(id);
    await loadRecords();
  }

  Future<void> deleteRecords(List<String> ids) async {
    await FileManifest.deleteRecords(ids);
    await loadRecords();
  }

  Future<void> renameRecord(String id, String newName) async {
    await FileManifest.renameRecord(id, newName);
    await loadRecords();
  }

  Future<void> moveRecord(String id, String targetFolder) async {
    await FileManifest.moveRecord(id, targetFolder);
    await loadRecords();
  }

  // ====================================================================
  // 文件夹管理
  // ====================================================================

  /// 获取所有有效文件夹（含空文件夹 + 记录中存在的文件夹）
  Future<Set<String>> getFolders() async {
    return FileManifest.getAllFolders();
  }

  /// 创建文件夹
  Future<void> createFolder(String folderName) async {
    await FileManifest.addFolder(folderName);
  }

  /// 删除文件夹（同时删除内部所有记录）
  Future<void> deleteFolder(String folderName) async {
    await FileManifest.removeFolder(folderName);
    await loadRecords();
  }

  /// 重命名文件夹（只更新末级名称，保留层级结构）
  Future<void> renameFolder(String oldName, String newName) async {
    await FileManifest.library.renameFolder(oldName, newName);
    return loadRecords();
  }

  /// 移动文件夹（保持层级结构，整体搬入目标文件夹）
  Future<void> moveFolder(String oldName, String targetFolder) async {
    await FileManifest.library.moveFolder(oldName, targetFolder);
    return loadRecords();
  }

  /// 复制文件夹（保持层级结构，整体复制到目标文件夹）
  Future<void> copyFolder(String sourceFolder, String targetFolder) async {
    await FileManifest.library.moveFolder(
      sourceFolder,
      targetFolder,
      copy: true,
    );
    return loadRecords();
  }
}

/// TTS 合成状态提供器
final ttsStateProvider = StateNotifierProvider<TTSStateNotifier, TTSState>(
  (ref) => TTSStateNotifier(ref),
);

class TTSStateNotifier extends StateNotifier<TTSState> {
  final Ref ref;

  TTSStateNotifier(this.ref) : super(const TTSState());

  /// 合成语音
  ///
  /// [text] 要合成的文本
  /// [providerConfig] 供应商配置（含 host/key）
  /// [modelConfig] 选中的模型配置（含 modelId、自定义参数等）
  /// [customParams] 用户在页面上输入的自定义参数值
  /// [trimPreset] 裁切预设，包含 durationSeconds(秒) 和 direction('head'/'tail')
  Future<AudioRecord?> synthesize(
    String text, {
    required ProviderConfigItem providerConfig,
    required ModelConfig modelConfig,
    Map<String, String>? customParams,
    Map<String, dynamic>? trimPreset,
    String title = '',
  }) async {
    if (state.isSynthesizing) {
      return null;
    }

    if (providerConfig.host.isEmpty || providerConfig.key.isEmpty) {
      state = state.copyWith(error: '请先配置TTS供应商的API地址和密钥');
      return null;
    }

    final provider = tts_provider_base.createProviderFromConfig(
      providerConfig,
      locale: ref.read(localeProvider),
    );
    final synthConfig = ref.read(synthesisConfigProvider);

    try {
      state = state.copyWith(
        isSynthesizing: true,
        currentText: text,
        progress: 0,
        clearError: true,
      );

      state = state.copyWith(progress: 0.3);

      // 构建参数：通用参数 + 模型ID + 自定义参数
      final params = <String, dynamic>{
        'voice': synthConfig.voice,
        'speed': synthConfig.speed,
        'volume': synthConfig.volume,
        'format': synthConfig.format,
        'response_format': synthConfig.format,
        'model': modelConfig.modelId,
      };
      if (customParams != null) {
        params.addAll(customParams);
      }
      // Parse JSON-type custom params from string to actual JSON
      // objects/arrays so they are sent as raw JSON, not quoted strings.
      _parseJsonCustomParams(params, modelConfig);

      // 执行合成
      var audioData = await provider.synthesize(text, params: params);

      state = state.copyWith(progress: 0.7);

      // 格式校验：确保音频数据含有效文件头，裸 PCM 自动补 WAV 头
      var actualFormat = synthConfig.format;
      if (audioData.isNotEmpty) {
        final fixed = ensureValidAudioFormat(
          audioData,
          requestedFormat: synthConfig.format,
          sampleRate: 24000,
        );
        audioData = fixed.$1;
        actualFormat = fixed.$2;
      }

      // 如果指定了裁切预设，应用裁切
      if (trimPreset != null && audioData.isNotEmpty) {
        try {
          audioData = trimAudio(audioData, preset: trimPreset);
        } catch (e) {
          debugPrint('Failed to trim audio: $e');
        }
      }

      // 保存音频文件（使用 actualFormat 确保扩展名与数据格式一致）
      final audioFile = await _saveAudioFile(
        audioData,
        actualFormat,
        text,
        name: title,
      );

      state = state.copyWith(
        isSynthesizing: false,
        progress: 1.0,
        lastGeneratedAudio: audioFile,
      );

      // 触发音频文件列表更新
      await ref.read(audioRecordsProvider.notifier).refreshAfterSave();

      return audioFile;
    } catch (e) {
      final error = e is tts_provider_base.SynthesisException
          ? e.message
          : appLocalizationsForLocale(ref.read(localeProvider))
                .ttsErrorSynthesisFailed('$e');
      state = state.copyWith(isSynthesizing: false, error: error);
      return null;
    }
  }

  Future<void> startStreaming(
    String text, {
    required ProviderConfigItem providerConfig,
    required ModelConfig modelConfig,
    Map<String, String>? customParams,
    required Future<void> Function(Stream<Uint8List> chunks, String format)
    playAudioStream,
  }) async {
    if (state.isStreaming) {
      return;
    }

    if (providerConfig.host.isEmpty || providerConfig.key.isEmpty) {
      state = state.copyWith(error: '请先配置TTS供应商的API地址和密钥');
      return;
    }

    try {
      state = state.copyWith(
        isStreaming: true,
        currentText: text,
        clearError: true,
      );

      final provider = tts_provider_base.createProviderFromConfig(
        providerConfig,
        locale: ref.read(localeProvider),
      );
      final synthConfig = ref.read(synthesisConfigProvider);

      // 构建参数：通用参数 + 模型ID + 自定义参数
      final params = <String, dynamic>{
        'voice': synthConfig.voice,
        'speed': synthConfig.speed,
        'volume': synthConfig.volume,
        'format': synthConfig.format,
        'response_format': synthConfig.format,
        'model': modelConfig.modelId,
      };
      if (customParams != null) {
        params.addAll(customParams);
      }
      // Parse JSON-type custom params from string to actual JSON
      // objects/arrays so they are sent as raw JSON, not quoted strings.
      _parseJsonCustomParams(params, modelConfig);

      final stream = provider.streamSynthesize(text, params: params);

      final sampleRateValue = params['sample_rate'];
      final sampleRate = sampleRateValue is num
          ? sampleRateValue.toInt()
          : int.tryParse('$sampleRateValue') ?? 24000;
      final preparedStream = await prepareTtsPlaybackStream(
        stream,
        requestedFormat: (params['format'] ?? synthConfig.format).toString(),
        sampleRate: sampleRate,
      );
      await playAudioStream(preparedStream.chunks, preparedStream.format);

      state = state.copyWith(isStreaming: false);
    } catch (e) {
      final error = e is tts_provider_base.SynthesisException
          ? e.message
          : appLocalizationsForLocale(ref.read(localeProvider))
                .ttsErrorStreamingSynthesisFailed('$e');
      state = state.copyWith(isStreaming: false, error: error);
    }
  }

  void stopStreaming() {
    state = state.copyWith(isStreaming: false);
  }

  void clearError() {
    state = state.copyWith(clearError: true);
  }

  Future<AudioRecord> _saveAudioFile(
    Uint8List audioData,
    String format,
    String text, {
    String name = '',
  }) async {
    final timestamp = DateTime.now();

    // Use provided name or generate default
    final displayName = name.isNotEmpty
        ? name
        : '录音_${timestamp.year}-${timestamp.month.toString().padLeft(2, '0')}-${timestamp.day.toString().padLeft(2, '0')}_${timestamp.hour.toString().padLeft(2, '0')}-${timestamp.minute.toString().padLeft(2, '0')}-${timestamp.second.toString().padLeft(2, '0')}';

    return FileManifest.library.save(
      '',
      displayName,
      format,
      audioData,
      sourceText: text.isEmpty ? null : utf8.encode(text),
    );
  }

  /// Parse JSON-type custom param values from string to actual JSON
  /// objects/arrays so they are sent as raw JSON, not quoted strings.
  void _parseJsonCustomParams(
    Map<String, dynamic> params,
    ModelConfig modelConfig,
  ) {
    for (final cp in modelConfig.customParams) {
      if (cp.type != 'json') continue;
      if (!params.containsKey(cp.paramName)) continue;
      final rawValue = params[cp.paramName];
      if (rawValue is String) {
        try {
          params[cp.paramName] = jsonDecode(rawValue);
        } catch (_) {
          if (rawValue.trim().isNotEmpty) {
            debugPrint(
              '[TTSStateNotifier] _parseJsonCustomParams: failed to parse '
              '"$rawValue" as JSON for param "${cp.paramName}" — '
              'keeping raw string.',
            );
          }
        }
      }
    }
  }
}
