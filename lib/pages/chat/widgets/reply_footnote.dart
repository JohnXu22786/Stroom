import 'dart:math' show max;

import 'package:flutter/material.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/models/message_block.dart';
import 'package:stroom/widgets/constrained_text.dart';
import 'package:stroom/providers/chat_api_shared.dart' show usageNumberToDouble;
import 'package:stroom/models/tool_call.dart';
import '../chat_types.dart'
    show formatCost, formatTokenCount, hasValidToolCallRoundStarts;

/// A provider can return only its final request's usage. Do not attribute
/// those numbers or the conversation's totals to a multi-request turn.
Widget? replyFootnote(
    BuildContext context, ChatMessage message, VoidCallback? details) {
  final l = AppLocalizations.of(context)!;
  final response = message.rawResponse;
  final data = response?['data'];
  final nested = data is Map ? data['response'] : null;
  final usage = data is Map
      ? data['usage'] ?? (nested is Map ? nested['usage'] : null)
      : null;
  final duration = response?['durationMs'] ?? message.rawRequest?['durationMs'];
  double? metric(String key) =>
      usage is Map ? usageNumberToDouble(usage[key]) : null;
  int? count(String key) {
    final n = metric(key);
    return n != null && n >= 0 && n == n.toInt() ? n.toInt() : null;
  }

  final input = count('input_tokens') ?? count('prompt_tokens');
  final output = count('output_tokens') ?? count('completion_tokens');
  // Anthropic reports cached reads and writes separately from input_tokens.
  final cache = (count('cache_read_input_tokens') ?? 0) +
      (count('cache_creation_input_tokens') ?? 0);
  final tokens = count('total_tokens') ??
      (input != null && output != null ? input + cache + output : null);
  final cost = metric('total_cost') ?? metric('cost');
  final tools = message.toolCalls?.isNotEmpty == true
      ? message.toolCalls!.length - message.toolCalls!.receiptCount
      : message.blocks?.whereType<ToolCallBlock>().length ?? 0;
  // Tool boundaries can mark silent rounds. Ignore unfilled trailing
  // text and reasoning slots created while waiting for another token.
  int lastFilled(List<String>? values) =>
      (values?.lastIndexWhere((s) => s.trim().isNotEmpty) ?? -1) + 1;
  // Legacy histories discard empty slots, so their section count is
  // unreliable when there are tools but no validated round boundaries.
  final starts =
      message.toolCalls?.requestRoundStarts(message.toolCallRoundStarts) ??
          const <int>[];
  final toolRounds =
      hasValidToolCallRoundStarts(tools, starts) ? starts.length : 0;
  final steps = max(
      toolRounds,
      max(lastFilled(message.textSections),
          lastFilled(message.reasoningSections)));
  final single = tools == 0 && steps <= 1;
  final time = single && duration is num && duration.isFinite && duration > 0
      ? l.unifiedDurationSeconds(
          duration / 1000 % 1 == 0 ? duration ~/ 1000 : duration / 1000)
      : null;
  final rounds = steps > 0 && (tools == 0 || toolRounds > 0)
      ? l.chatTurnSteps(steps)
      : tools > 0
          ? l.chatTurnToolCalls(tools)
          : null;
  final amount =
      single && cost != null && cost >= 0 ? '\$${formatCost(cost)}' : null;
  final usageText = single && tokens != null && tokens > 0
      ? l.chatTurnTokens(tokens, formatTokenCount(tokens))
      : null;
  // Keep the duration, then cost, in preference to steps and token usage.
  final variants = {
    [time, rounds, amount, usageText].whereType<String>().join(' · '),
    [time, rounds, amount].whereType<String>().join(' · '),
    [time, amount].whereType<String>().join(' · '),
    if (time != null) time,
  }..remove('');
  if (variants.isEmpty) return null;
  final theme = Theme.of(context);
  final color = theme.colorScheme.onSurfaceVariant.withValues(alpha: .78);
  final style = theme.textTheme.labelSmall!
      .copyWith(fontSize: 12, color: color, height: 1.3);
  return InkWell(
      onTap: details,
      borderRadius: BorderRadius.circular(8),
      child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 36),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Flexible(child: LayoutBuilder(builder: (context, box) {
              var text = variants.last;
              final painter = TextPainter(
                  textDirection: Directionality.of(context),
                  textScaler: MediaQuery.textScalerOf(context),
                  maxLines: 1);
              for (final variant in variants) {
                painter.text = TextSpan(text: variant, style: style);
                painter.layout();
                if (painter.width <= box.maxWidth) {
                  text = variant;
                  break;
                }
              }
              painter.dispose();
              return Semantics(
                  label: variants.first,
                  excludeSemantics: true,
                  child: ConstrainedText(text, maxLines: 1, style: style));
            })),
            if (details != null)
              Icon(Icons.chevron_right, size: 16, color: color),
          ])));
}
