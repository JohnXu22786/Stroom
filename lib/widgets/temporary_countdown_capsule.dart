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

/// 临时对话的黄色倒计时胶囊：显示剩余时间的 MM:SS（如 60:00、12:31）。
///
/// 只有本胶囊监听 [temporaryCountdownTickProvider]（每秒递增），因此
/// 倒计时刷新不会整秒重建对话列表/聊天页。颜色用低透明度的琥珀色，
/// 在浅色 / 深色模式下都保持低调，不突兀。
class TemporaryCountdownCapsule extends ConsumerStatefulWidget {
  const TemporaryCountdownCapsule({
    super.key,
    required this.expiresAt,
    this.pausedRemainingMilliseconds,
    this.animationKey = 0,
    this.animateOnMount = false,
    this.animateOnChange = false,
  });

  /// 倒计时过期时间点（如 [kTemporaryConversationDuration] 之后）。
  final DateTime expiresAt;
  final int? pausedRemainingMilliseconds;
  final int animationKey;
  final bool animateOnMount;
  final bool animateOnChange;

  /// Measures the countdown text at the current text scale.
  static double measuredTextWidth(BuildContext context, String text) {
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
    return painter.width;
  }

  /// Measures the capsule at its normal size for the current text scale.
  static double measuredWidth(BuildContext context, String text) {
    // Horizontal padding, border, timer icon, icon/text gap, and trailing
    // margin. These are the same fixed dimensions used below.
    return measuredTextWidth(context, text) + 14 + 2 + 12 + 4 + 6;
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
    ref.watch(temporaryCountdownTickProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // 向上取整到秒：刚开启时显示完整的 60:00，归零后显示 00:00，
    // 随后由过期清理删除。
    final remaining = widget.pausedRemainingMilliseconds == null
        ? widget.expiresAt.difference(DateTime.now())
        : Duration(milliseconds: widget.pausedRemainingMilliseconds!);
    final text = formatTemporaryCountdown(remaining);
    final isNearExpiry = remaining <= const Duration(minutes: 5);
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
            child: LayoutBuilder(
              builder: (context, constraints) {
                final contentWidth = constraints.maxWidth > 22
                    ? constraints.maxWidth - 22
                    : 0.0;
                final timeParts = text.split(':');
                final fitsOnOneLine =
                    TemporaryCountdownCapsule.measuredTextWidth(
                      context,
                      text,
                    ) <=
                    contentWidth;
                final separatorGroupFits =
                    TemporaryCountdownCapsule.measuredTextWidth(
                      context,
                      '${timeParts[0]}:',
                    ) <=
                    contentWidth;
                final minuteFits =
                    TemporaryCountdownCapsule.measuredTextWidth(
                      context,
                      timeParts[0],
                    ) <=
                    contentWidth;
                final secondFits =
                    TemporaryCountdownCapsule.measuredTextWidth(
                      context,
                      timeParts[1],
                    ) <=
                    contentWidth;
                final digitFits =
                    TemporaryCountdownCapsule.measuredTextWidth(context, '0') <=
                    contentWidth;
                final splitDigits = !fitsOnOneLine &&
                    !separatorGroupFits &&
                    !(minuteFits && secondFits);
                final displayText = fitsOnOneLine
                    ? text
                    : (separatorGroupFits
                          ? '${timeParts[0]}:\n${timeParts[1]}'
                          : (minuteFits && secondFits
                                ? '${timeParts[0]}\n:\n${timeParts[1]}'
                                : '${timeParts[0].split('').join('\n')}\n:\n${timeParts[1].split('').join('\n')}'));
                final Text timeLabel = Text(
                  displayText,
                  softWrap: false,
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
                );
                final Widget countdownLabel = splitDigits && !digitFits
                    ? Flexible(
                        child: FittedBox(
                          alignment: Alignment.centerLeft,
                          fit: BoxFit.scaleDown,
                          child: timeLabel,
                        ),
                      )
                    : timeLabel;
                final showIcon =
                    constraints.maxWidth >=
                        TemporaryCountdownCapsule.measuredWidth(context, text) +
                            2 &&
                    fitsOnOneLine;
                return Container(
                  margin: const EdgeInsets.only(right: 6),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: isDark ? 0.20 : 0.16),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: accent.withValues(alpha: 0.45)),
                    boxShadow: glowOpacity <= 0
                        ? null
                        : [
                            BoxShadow(
                              color: Colors.amber.withValues(
                                alpha: glowOpacity,
                              ),
                              blurRadius: 12 * glowOpacity,
                              spreadRadius: 2 * glowOpacity,
                            ),
                          ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (showIcon) ...[
                        Icon(Icons.timer_outlined, size: 12, color: accent),
                        const SizedBox(width: 4),
                      ],
                      countdownLabel,
                    ],
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}
