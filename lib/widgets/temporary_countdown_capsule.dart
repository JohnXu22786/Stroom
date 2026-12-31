import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../providers/conversation_provider.dart'
    show temporaryCountdownTickProvider;

String formatTemporaryCountdown(Duration remaining) {
  final totalSeconds = remaining <= Duration.zero
      ? 0
      : (remaining.inMicroseconds / const Duration(seconds: 1).inMicroseconds)
          .ceil();
  final minutes = totalSeconds ~/ 60;
  final seconds = totalSeconds % 60;
  final minuteText = minutes.toString().padLeft(2, '0');
  final secondText = seconds.toString().padLeft(2, '0');
  return '$minuteText:$secondText';
}

/// 临时对话的琥珀色倒计时胶囊：总分钟与秒数（如 60:00、12:31）。
///
/// 只有本胶囊监听 [temporaryCountdownTickProvider]（每秒递增），因此
/// 倒计时刷新不会整秒重建对话列表/聊天页。颜色用低透明度的琥珀色，
/// 在浅色 / 深色模式下都保持低调，不突兀。
class TemporaryCountdownCapsule extends ConsumerStatefulWidget {
  const TemporaryCountdownCapsule({
    super.key,
    this.expiresAt,
    this.staticRemaining,
    this.pausedRemainingMilliseconds,
    this.animationKey = 0,
    this.animateOnMount = false,
    this.animateOnChange = false,
  });

  /// 倒计时过期时间点（如 [kTemporaryConversationDuration] 之后）。
  final DateTime? expiresAt;

  /// Full configured duration shown while the conversation is visible.
  /// Static capsules do not subscribe to the per-second ticker.
  final Duration? staticRemaining;
  final int? pausedRemainingMilliseconds;
  final int animationKey;
  final bool animateOnMount;
  final bool animateOnChange;

  /// Measures the unchanged capsule at the current text scale. Callers use
  /// this to decide whether the timer can remain beside its title.
  static double measuredWidth(BuildContext context, String text) {
    const timerStyle = TextStyle(
      fontSize: 11,
      height: 1.2,
      fontWeight: FontWeight.w600,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: DefaultTextStyle.of(context).style.merge(timerStyle),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    // Horizontal capsule padding, timer icon, icon/text gap, and trailing
    // margin. These are the same fixed dimensions used below.
    return painter.width + 14 + 12 + 4 + 6;
  }

  @override
  ConsumerState<TemporaryCountdownCapsule> createState() =>
      _TemporaryCountdownCapsuleState();
}

/// Keeps a temporary countdown beside the title when it fits, otherwise gives
/// it a dedicated line below the existing header row.
class ResponsiveTemporaryCountdownHeader extends StatelessWidget {
  const ResponsiveTemporaryCountdownHeader({
    super.key,
    required this.row,
    required this.countdown,
    required this.stackCountdown,
  });

  final Widget row;
  final Widget countdown;
  final bool stackCountdown;

  @override
  Widget build(BuildContext context) {
    if (!stackCountdown) return row;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        row,
        const SizedBox(height: 4),
        countdown,
      ],
    );
  }
}

class _TemporaryCountdownCapsuleState
    extends ConsumerState<TemporaryCountdownCapsule>
    with SingleTickerProviderStateMixin {
  late final AnimationController _highlightController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 560),
  );

  @override
  void initState() {
    super.initState();
    if (widget.animateOnMount) _highlightController.forward();
  }

  @override
  void didUpdateWidget(covariant TemporaryCountdownCapsule oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.animateOnChange &&
        widget.animationKey != oldWidget.animationKey) {
      _highlightController.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _highlightController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ref = this.ref;
    if (widget.staticRemaining == null) {
      ref.watch(temporaryCountdownTickProvider);
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // 向上取整到秒：刚开启时显示完整的配置时长，归零后显示 00:00，
    // 随后由过期清理删除。
    final remaining = widget.staticRemaining ??
        (widget.pausedRemainingMilliseconds == null
            ? widget.expiresAt?.difference(DateTime.now()) ?? Duration.zero
            : Duration(milliseconds: widget.pausedRemainingMilliseconds!));
    final text = formatTemporaryCountdown(remaining);
    final isNearExpiry = widget.staticRemaining == null &&
        remaining <= const Duration(minutes: 5);
    final accent =
        isNearExpiry ? Theme.of(context).colorScheme.error : Colors.amber;

    final l10n = AppLocalizations.of(context)!;
    return AnimatedBuilder(
      animation: _highlightController,
      builder: (context, child) {
        final glowOpacity = _highlightController.isAnimating
            ? (1 - _highlightController.value) * 0.42
            : 0.0;
        return Semantics(
          label: [
            l10n.conversationTemporary,
            text,
            if (isNearExpiry) l10n.conversationTemporaryWarning,
          ].join(', '),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * 0.9,
            ),
            child: Container(
              margin: const EdgeInsets.only(right: 6),
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: isDark ? 0.20 : 0.16),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: accent.withValues(alpha: 0.45)),
                boxShadow: glowOpacity <= 0
                    ? null
                    : [
                        BoxShadow(
                          color: Colors.amber.withValues(alpha: glowOpacity),
                          blurRadius: 12 * glowOpacity,
                          spreadRadius: 2 * glowOpacity,
                        ),
                      ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.timer_outlined, size: 12, color: accent),
                  const SizedBox(width: 4),
                  Text(
                    text,
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.2,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: isNearExpiry
                          ? Theme.of(context).colorScheme.error
                          : (isDark
                              ? Colors.amber.shade100
                              : Colors.amber.shade800),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
