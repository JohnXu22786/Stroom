enum ToolCallStatus { pending, running, completed, error }

class ToolCallData {
  final String id;
  final String name;
  final Map<String, dynamic> arguments;
  final ToolCallStatus status;
  final String? result;

  /// Immutable wire result for a successfully loaded skill. Kept separate from
  /// [result] so chat history and diagnostic previews can stay redacted while
  /// later requests replay the exact skill instructions.
  final String? skillContentSnapshot;

  /// Skill identifier when this tool call successfully activated a skill.
  final String? _loadedSkillId;
  final String? loadedSkillName;

  /// A timeline receipt from older skill loading flows, not an API tool call.
  final bool presentationOnly;
  String? get loadedSkillId =>
      status == ToolCallStatus.completed ? _loadedSkillId : null;

  /// 工具结果被 prune 的时间戳（软删除标记，压缩标记）。
  /// 非 null 时 [result] 已被替换为占位文本，UI 显示"已压缩"，
  /// 序列化体积保持最小。v3 原位演进：旧数据缺省 null。
  final DateTime? compactedAt;

  const ToolCallData({
    required this.id,
    required this.name,
    required this.arguments,
    this.status = ToolCallStatus.pending,
    this.result,
    this.skillContentSnapshot,
    String? loadedSkillId,
    this.loadedSkillName,
    this.presentationOnly = false,
    this.compactedAt,
  }) : _loadedSkillId = loadedSkillId;

  ToolCallData copyWith({
    ToolCallStatus? status,
    String? result,
    DateTime? compactedAt,
    String? loadedSkillId,
    String? loadedSkillName,
    bool? presentationOnly,
    String? skillContentSnapshot,
    bool clearSkillContentSnapshot = false,
  }) =>
      ToolCallData(
        id: id,
        name: name,
        arguments: arguments,
        status: status ?? this.status,
        result: result ?? this.result,
        skillContentSnapshot: clearSkillContentSnapshot
            ? null
            : skillContentSnapshot ?? this.skillContentSnapshot,
        loadedSkillId: loadedSkillId ?? _loadedSkillId,
        loadedSkillName: loadedSkillName ?? this.loadedSkillName,
        presentationOnly: presentationOnly ?? this.presentationOnly,
        compactedAt: compactedAt ?? this.compactedAt,
      );

  Map<String, dynamic> toMap({bool includeSkillContentSnapshot = false}) => {
        'id': id,
        'name': name,
        'arguments': arguments,
        'status': status.name,
        if (result != null) 'result': result,
        if (includeSkillContentSnapshot && skillContentSnapshot != null)
          'skillContentSnapshot': skillContentSnapshot,
        if (_loadedSkillId != null) 'loadedSkillId': _loadedSkillId,
        if (loadedSkillName != null) 'loadedSkillName': loadedSkillName,
        if (presentationOnly) 'presentationOnly': true,
        if (compactedAt != null) 'compactedAt': compactedAt!.toIso8601String(),
      };

  factory ToolCallData.fromMap(Map<String, dynamic> map) {
    // Parse arguments defensively: handle null, non-Map, or Map types.
    Map<String, dynamic> parsedArgs;
    final rawArgs = map['arguments'];
    if (rawArgs is Map) {
      try {
        parsedArgs = Map<String, dynamic>.from(rawArgs);
      } catch (_) {
        parsedArgs = <String, dynamic>{};
      }
    } else {
      parsedArgs = <String, dynamic>{};
    }

    // Parse status defensively: fall back to pending on unknown/null values.
    final statusStr = map['status'] as String?;
    final status = ToolCallStatus.values.firstWhere(
      (s) => s.name == statusStr,
      orElse: () => ToolCallStatus.pending,
    );

    // Defensive compactedAt parsing
    DateTime? compactedAt;
    final compactedRaw = map['compactedAt'];
    if (compactedRaw is String) {
      try {
        compactedAt = DateTime.parse(compactedRaw);
      } catch (_) {
        compactedAt = null;
      }
    }

    return ToolCallData(
      id: (map['id'] as String?) ?? '',
      name: (map['name'] as String?) ?? '',
      arguments: parsedArgs,
      status: status,
      result: map['result'] as String?,
      skillContentSnapshot: map['skillContentSnapshot'] as String?,
      loadedSkillId: map['loadedSkillId'] as String?,
      loadedSkillName: map['loadedSkillName'] as String?,
      presentationOnly: map['presentationOnly'] == true,
      compactedAt: compactedAt,
    );
  }
}

class ToolDefinition {
  final String name;
  final String description;
  final Map<String, dynamic> parameters;

  const ToolDefinition({
    required this.name,
    required this.description,
    required this.parameters,
  });

  Map<String, dynamic> toJson() => {
        'type': 'function',
        'function': {
          'name': name,
          'description': description,
          'parameters': parameters,
        },
      };
}

/// Manual receipts precede round zero and consume no text or reasoning slot.
extension SkillReceipts on List<ToolCallData> {
  int get receiptCount => takeWhile((call) => call.presentationOnly).length;
}

/// Adjusts round boundaries after timeline-only receipts are removed.
extension RequestToolRounds on List<ToolCallData> {
  List<int>? requestRoundStarts(List<int>? starts) {
    if (starts == null || !any((call) => call.presentationOnly)) return starts;
    return <int>{
      for (final start in starts)
        take(start.clamp(0, length).toInt())
            .where((call) => !call.presentationOnly)
            .length,
    }.toList()
      ..sort();
  }
}
