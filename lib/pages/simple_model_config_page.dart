import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/widgets/stroom_menu_style.dart';

import '../providers/provider_config.dart';
import 'model_config_shared.dart';

import '../widgets/constrained_text.dart';

/// 简洁模型配置编辑页面（适用于 OCR、ASR 等不需要 TTS 特有字段的类型）
/// 包含：模型名称（可选）、模型ID（必填）、自定义参数（可选）
class SimpleModelConfigPage extends StatefulWidget {
  final ModelConfig? model; // null = 新建, non-null = 编辑

  const SimpleModelConfigPage({super.key, this.model});

  @override
  State<SimpleModelConfigPage> createState() => _SimpleModelConfigPageState();
}

class _SimpleModelConfigPageState extends State<SimpleModelConfigPage> {
  late final TextEditingController _nameController;
  late final TextEditingController _modelIdController;
  final _nameHintStates = WidgetStatesController();
  final _modelIdHintStates = WidgetStatesController();
  final _customParamHintStates = <CustomParam, WidgetStatesController>{};
  late List<CustomParam> _customParams;
  bool _isSaving = false;

  bool get _isEditing => widget.model != null;

  @override
  void initState() {
    super.initState();
    final m = widget.model;
    _nameController = TextEditingController(text: m?.name ?? '');
    _modelIdController = TextEditingController(text: m?.modelId ?? '');
    _customParams = (m?.customParams ?? []).map((p) => p.copy()).toList();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _modelIdController.dispose();
    _nameHintStates.dispose();
    _modelIdHintStates.dispose();
    for (final states in _customParamHintStates.values) {
      states.dispose();
    }
    super.dispose();
  }

  // ===================================================================
  // 自定义参数
  // ===================================================================

  void _addCustomParam() {
    setState(() {
      _customParams.insert(0, CustomParam(paramName: '', defaultValue: ''));
    });
  }

  void _removeCustomParam(int index) {
    setState(() {
      final param = _customParams.removeAt(index);
      _customParamHintStates.remove(param)?.dispose();
    });
  }

  // ===================================================================
  // 保存
  // ===================================================================

  void _save() {
    final modelId = _modelIdController.text.trim();
    if (modelId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.modelIdRequired),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    // 验证自定义参数：参数名和默认值不能为空，参数名不能重复，
    // JSON 类型的默认值必须是合法 JSON
    final seenNames = <String>{};
    for (int i = 0; i < _customParams.length; i++) {
      final param = _customParams[i];
      final name = param.paramName.trim();
      if (name.isEmpty || param.defaultValue.trim().isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.modelCustomParamRequired,
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }
      if (!seenNames.add(name)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.modelParamDuplicate(name),
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }
      // JSON 类型的默认值必须是合法 JSON
      if (param.type == 'json' && param.defaultValue.trim().isNotEmpty) {
        try {
          jsonDecode(param.defaultValue.trim());
        } catch (_) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                AppLocalizations.of(context)!
                    .modelParamJsonInvalid(name, param.defaultValue),
              ),
              behavior: SnackBarBehavior.floating,
            ),
          );
          return;
        }
      }
    }

    setState(() => _isSaving = true);

    var name = _nameController.text.trim();
    if (name.isEmpty && modelId.isNotEmpty) {
      name = modelId;
    }

    final result = ModelConfig(
      id: widget.model?.id,
      name: name,
      modelId: modelId,
      customParams: _customParams.map((p) => p.copy()).toList(),
    );

    Navigator.pop(context, result);
  }

  // ===================================================================
  // Build
  // ===================================================================

  @override
  Widget build(BuildContext context) {
    final title = _isEditing
        ? (widget.model!.name.isNotEmpty
              ? widget.model!.name
              : AppLocalizations.of(context)!.modelEditTitle)
        : AppLocalizations.of(context)!.modelCreateTitle;

    return Scaffold(
      appBar: AppBar(
        title: ConstrainedText(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          TextButton(
            onPressed: _isSaving ? null : _save,
            child: ConstrainedText(
              AppLocalizations.of(context)!.mermaidSaveButton,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // ==========================================================
          // 模型名称
          // ==========================================================
          Text(
            AppLocalizations.of(context)!.modelNameLabel,
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Semantics(
            hint: AppLocalizations.of(context)!.modelNameHint,
            child: TextField(
              controller: _nameController,
              statesController: _nameHintStates,
              decoration: InputDecoration(
                hint: ExcludeSemantics(
                  child: ConstrainedInputHint(
                    AppLocalizations.of(context)!.modelNameHint,
                    statesController: _nameHintStates,
                  ),
                ),
                border: OutlineInputBorder(),
              ),
            ),
          ),
          const SizedBox(height: 16),

          // ==========================================================
          // 模型 ID
          // ==========================================================
          Text(
            '${AppLocalizations.of(context)!.modelIdLabel} *',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _modelIdController,
            statesController: _modelIdHintStates,
            decoration: InputDecoration(
              hint: ConstrainedInputHint(
                AppLocalizations.of(context)!.modelIdExample('gpt-4o'),
                statesController: _modelIdHintStates,
              ),
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),

          // ==========================================================
          // 自定义参数
          // ==========================================================
          Row(
            children: [
              Flexible(
                child: ConstrainedText(
                  AppLocalizations.of(context)!.chatCustomParameters,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const Spacer(),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 148),
                child: TextButton.icon(
                  icon: const Icon(Icons.add, size: 18),
                  label: ConstrainedText(
                    AppLocalizations.of(context)!.assistantAddParameter,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onPressed: _addCustomParam,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          if (_customParams.isEmpty)
            Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: Text(
                  AppLocalizations.of(context)!.assistantNoCustomParameters,
                  style: TextStyle(color: Colors.grey),
                ),
              ),
            )
          else
            ...List.generate(_customParams.length, (i) {
              final param = _customParams[i];
              final hintStates = _customParamHintStates.putIfAbsent(
                param,
                WidgetStatesController.new,
              );
              final name = param.paramName.trim();
              final isDuplicate =
                  name.isNotEmpty &&
                  _customParams.indexWhere((p) => p.paramName.trim() == name) !=
                      i;
              return Card(
                key: ObjectKey(param),
                margin: const EdgeInsets.only(bottom: 8),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              initialValue: param.paramName,
                              decoration: InputDecoration(
                                label: ConstrainedText(
                                  AppLocalizations.of(context)!
                                      .assistantParameterName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                border: const OutlineInputBorder(),
                                isDense: true,
                                errorText: isDuplicate
                                    ? AppLocalizations.of(context)!
                                          .modelParamExists
                                    : null,
                                errorStyle: const TextStyle(fontSize: 11),
                              ),
                              onChanged: (v) {
                                param.paramName = v;
                                setState(() {});
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          // 类型选择
                          Container(
                            width: 110,
                            decoration: BoxDecoration(
                              border: Border.all(color: Colors.grey.shade400),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                dropdownColor: StroomMenuStyle.surface(context),
                                borderRadius: StroomMenuStyle.borderRadius,
                                value: param.paramType.value,
                                isDense: true,
                                isExpanded: true,
                                items: ParamType.values
                                    .map(
                                      (t) => DropdownMenuItem(
                                        value: t.value,
                                        child: ConstrainedText(
                                          localizedParamTypeLabel(
                                            AppLocalizations.of(context)!,
                                            t,
                                          ),
                                          style: const TextStyle(fontSize: 13),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    )
                                    .toList(),
                                onChanged: (v) {
                                  if (v != null) {
                                    setState(() => param.type = v);
                                  }
                                },
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          IconButton(
                            icon: const Icon(
                              Icons.delete,
                              color: Colors.red,
                              size: 20,
                            ),
                            onPressed: () => _removeCustomParam(i),
                            tooltip: AppLocalizations.of(context)!
                                .modelParamDelete,
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      TextFormField(
                        initialValue: param.defaultValue,
                        statesController: hintStates,
                        decoration: InputDecoration(
                          label: ConstrainedText(
                            AppLocalizations.of(context)!
                                .modelParamDefaultValue,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          hint: ConstrainedInputHint(
                            localizedParamTypeDefaultValueHint(
                              AppLocalizations.of(context)!,
                              param.paramType,
                            ),
                            statesController: hintStates,
                          ),
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                        onChanged: (v) => param.defaultValue = v,
                      ),
                    ],
                  ),
                ),
              );
            }),
          const SizedBox(height: 32),
        ],
      ),
    );
  }
}
