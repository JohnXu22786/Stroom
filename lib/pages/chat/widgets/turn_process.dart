// Adapted for Stroom from dsh-Go's chat_rows.dart, thinking_pill.dart,
// tool_row.dart and turn_process.dart. See THIRD_PARTY_NOTICES.md.
import 'package:flutter/material.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/models/tool_call.dart';
import 'package:stroom/widgets/llm/process_row.dart';
import 'package:stroom/widgets/llm/tool_call_card.dart';
import '../chat_types.dart';

/// While streaming, wait for a complete first line in the next paragraph
/// before replacing the last preview. Settled rows always show the opening.
String thinkingPreview(String text, {required bool active}) {
  if (!active) {
    final content = text.trimLeft();
    final end = content.indexOf('\n');
    return (end < 0 ? content : content.substring(0, end))
        .replaceAll('**', '')
        .trim();
  }
  return (ThinkingPreview()..append(text)).value;
}

/// Stream updates carry deltas. Keep just an unfinished line and the last
/// complete heading, avoiding a full snapshot or reparse on each token.
class ThinkingPreview {
  final _pending = StringBuffer();
  bool _first = true;
  String value = '';
  void append(String delta) {
    final lines = delta.split('\n');
    for (var i = 0; i < lines.length - 1; i++) {
      _pending.write(lines[i]);
      final line = _pending.toString().trim();
      _pending.clear();
      if (line.isEmpty) {
        _first = true;
        continue;
      }
      if (_first) value = line.replaceAll('**', '').trim();
      _first = false;
    }
    _pending.write(lines.last);
  }
}

typedef TurnPlan = ({int? answerIndex, int messages, int tools, int thoughts});

/// Caller supplies visible, merged segments from a settled assistant turn.
/// Work after the last text makes that text intermediate as well.
TurnPlan? planTurn(List<MessageSegment> segments) {
  int tools = 0, thoughts = 0, messages = 0;
  int? answer;
  for (final (i, item) in segments.indexed) {
    switch (item) {
      case TextSegment():
        if (item.text.trim().isEmpty) continue;
        messages++;
        answer = i;
      case ErrorSegment():
        return null;
      case ReasoningSegment():
        if (item.isStreaming) return null;
        thoughts++;
        answer = null;
      case ToolCallSegment():
        if (item.data.status != ToolCallStatus.completed) return null;
        tools++;
        answer = null;
    }
  }
  if (answer != null) messages--;
  if (tools == 0 && messages == 0 && thoughts <= 1) return null;
  return (
    answerIndex: answer,
    messages: messages,
    tools: tools,
    thoughts: thoughts
  );
}

class TurnProcess extends StatelessWidget {
  const TurnProcess(
      {super.key,
      required this.plan,
      required this.children,
      this.settle = false});
  final bool settle;
  final TurnPlan plan;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final summary = _Group(
        label: [
          l.statusCompleted,
          if (plan.tools > 0) l.chatTurnToolCalls(plan.tools),
          if (plan.messages > 0) l.chatTurnMessages(plan.messages),
          if (plan.messages == 0 && plan.tools == 0)
            l.chatTurnThoughts(plan.thoughts),
        ].join(' · '),
        icon: Icons.check,
        children: children);
    return ProcessReveal(
        expanded: false,
        settle: settle,
        summary: summary,
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: children));
  }
}

class ToolGroup extends StatelessWidget {
  const ToolGroup({super.key, required this.tools});
  final List<ToolCallData> tools;
  @override
  Widget build(BuildContext context) => _Group(
          key: key,
          label: AppLocalizations.of(context)!.chatTurnToolCalls(tools.length),
          icon: Icons.layers_outlined,
          children: [
            for (final (i, tool) in tools.indexed)
              ToolCallCard(key: ProcessKey((key, i, tool.id)), data: tool)
          ]);
}

class _Group extends StatefulWidget {
  const _Group(
      {super.key,
      required this.label,
      required this.icon,
      required this.children});
  final String label;
  final IconData icon;
  final List<Widget> children;
  @override
  State<_Group> createState() => _GroupState();
}

class _GroupState extends State<_Group> with ProcessExpansion<_Group> {
  @override
  Widget build(BuildContext context) => ProcessRow(
      label: widget.label,
      wrapLabel: true,
      icon: Icon(widget.icon),
      expanded: expanded,
      onToggle: toggleExpansion,
      child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: widget.children));
}
