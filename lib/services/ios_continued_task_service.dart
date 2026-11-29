import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart'
    show debugPrint, kIsWeb, visibleForTesting;
import 'package:flutter/services.dart';

/// iOS 常驻后台任务桥接（BGContinuedProcessingTask）。
///
/// 机制：后台任务在前台启动时（用户操作）提交一个「继续处理任务」
/// 请求；用户切到后台或锁屏后，系统保持进程运行，任务继续执行，
/// 并在系统 UI（灵动岛 / 锁屏）显示进度。全部任务结束后调用
/// [complete] 通知系统。
///
/// 原生侧实现位于 ios/Runner/AppDelegate.swift；
/// 原生任务载体尚未实现，因此当前构建会禁用此功能；载体实现后还需
/// iOS 26+ 才能使用。低版本 iOS 上所有调用均为安全空操作。
class IosContinuedTaskService {
  IosContinuedTaskService._();

  static final IosContinuedTaskService instance = IosContinuedTaskService._();

  /// Method channel name — must match ios/Runner/AppDelegate.swift.
  static const _channel =
      MethodChannel('com.johntsui.stroom/ios_continued_task');

  /// BGContinuedProcessingTask 的原生提交、进度与完成处理仍未实现。
  static const _hasNativeTaskCarrier = false;

  /// 测试专用：强制视为 iOS 26+（测试机为 Windows/macOS 主机，
  /// 无法真实判断 iOS 版本）。
  @visibleForTesting
  static bool debugForceSupported = false;

  @visibleForTesting
  static bool isSupportedVersion(String version) {
    final match = RegExp(
      r'^(?:Version\s+)?(\d+(?:\.\d+)*)(?:\s|\(|$)',
      caseSensitive: false,
    ).firstMatch(version.trim());
    final major = int.tryParse(match?.group(1)?.split('.').first ?? '');
    return major != null && major >= 26;
  }

  @visibleForTesting
  static bool isSupportedForPlatform({
    required bool isIOS,
    required String version,
    required bool hasNativeCarrier,
  }) {
    return isIOS && hasNativeCarrier && isSupportedVersion(version);
  }

  /// 当前构建是否支持常驻后台任务（原生载体实现后需 iOS 26+）。
  bool get isSupported {
    if (debugForceSupported) return true;
    if (kIsWeb) return false;
    try {
      return isSupportedForPlatform(
        isIOS: Platform.isIOS,
        version: Platform.operatingSystemVersion,
        hasNativeCarrier: _hasNativeTaskCarrier,
      );
    } catch (_) {
      return false;
    }
  }

  /// 提交常驻后台任务请求。
  ///
  /// 幂等：原生侧在已有激活任务时跳过提交；任务被系统终止后
  /// 下一次同步会自动重新建立保护（App 回到前台时）。
  Future<void> submit({required String title}) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod('submit', {
        'title': title,
      });
    } catch (e) {
      debugPrint('[IosContinuedTask] submit failed: $e');
    }
  }

  /// 更新系统进度 UI（0–100，整数百分比）。
  Future<void> updateProgress(int percent) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod('updateProgress', {'percent': percent});
    } catch (e) {
      debugPrint('[IosContinuedTask] updateProgress failed: $e');
    }
  }

  /// 全部任务结束：通知系统完成常驻任务。
  Future<void> complete() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod('complete');
    } catch (e) {
      debugPrint('[IosContinuedTask] complete failed: $e');
    }
  }
}
