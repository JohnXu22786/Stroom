part of 'provider_settings_panel.dart';

// Extension methods on the State class cannot use @protected members
// (setState / state) without analyzer warnings, but the receiver IS the
// State/StateNotifier, so runtime behavior is identical to the original
// inline code.
// ignore_for_file: invalid_use_of_protected_member

extension _ProviderSettingsPanelTabBasicExt on _ProviderSettingsPanelState {
  Widget _buildBasicInfoTab(ColorScheme cs) {
    final mediaEndpointPath = switch (widget.providerType) {
      'asr' => '/v1/audio/transcriptions',
      'tts' => '/v1/audio/speech',
      _ => '/v1/chat/completions',
    };
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: _isMediaProvider
            ? [
                if (widget.onReuseCredential != null &&
                    widget.reusableAccountCount > 0) ...[
                  ProviderAccountReuseEntry(
                    accountCount: widget.reusableAccountCount,
                    subtitle: _reusedAccountName,
                    onPressed: () async {
                      final selection = await widget.onReuseCredential!();
                      if (selection == null || !mounted) return;
                      setState(() {
                        _hostController.text = selection.host;
                        _reusedAccountName = selection.accountName;
                        _keyController.clear();
                        _obscureKey = true;
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                ],
                ProviderFormSurface(
                  nameController: _nameController,
                  apiKeyController: _keyController,
                  urlController: _hostController,
                  protocol: _endpointType,
                  protocols: const ['openai'],
                  protocolLabels: {
                    'openai':
                        AppLocalizations.of(context)!.llmAccountUiCustomOpenAI,
                  },
                  credentialIdentity: widget.config.id,
                  credentialReadOnly: widget.config.credentialRef != null &&
                      !_replaceSavedCredential,
                  onProtocolChanged: (value) {
                    if (value != null && mounted) {
                      setState(() => _endpointType = value);
                    }
                  },
                ),
                if (widget.config.credentialRef != null &&
                    !_replaceSavedCredential)
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: TextButton.icon(
                      onPressed: () => setState(() {
                        _replaceSavedCredential = true;
                        _keyController.clear();
                        _obscureKey = true;
                      }),
                      icon: const Icon(Icons.key_outlined),
                      label: Text(AppLocalizations.of(context)!.mcpApiKey),
                    ),
                  ),
                const SizedBox(height: 8),
                Text(
                  '${AppLocalizations.of(context)!.providerApiUrlLabel}: '
                  'https://api.openai.com$mediaEndpointPath',
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
              ]
            : [
                if (widget.onReuseCredential != null &&
                    widget.reusableAccountCount > 0) ...[
                  ProviderAccountReuseEntry(
                    accountCount: widget.reusableAccountCount,
                    subtitle: _reusedAccountName,
                    onPressed: () async {
                      final selection = await widget.onReuseCredential!();
                      if (selection == null || !mounted) return;
                      setState(() {
                        _hostController.text = selection.host;
                        _reusedAccountName = selection.accountName;
                        _keyController.clear();
                        _obscureKey = true;
                      });
                    },
                  ),
                  const SizedBox(height: 16),
                ],
                _ConstrainedProviderHintField(
                  hint: AppLocalizations.of(context)!.providerNameHint,
                  builder: (context, hintStates) => TextField(
                    controller: _nameController,
                    statesController: hintStates,
                    decoration: InputDecoration(
                      label: _buildProviderInputLabel(
                        AppLocalizations.of(context)!.providerNameLabel,
                      ),
                      hint: ExcludeSemantics(
                        child: ConstrainedInputHint(
                          AppLocalizations.of(context)!.providerNameHint,
                          statesController: hintStates,
                        ),
                      ),
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.label, color: Colors.teal),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                _ConstrainedProviderHintField(
                  hint: AppLocalizations.of(context)!.providerApiUrlHint,
                  builder: (context, hintStates) => TextField(
                    controller: _hostController,
                    statesController: hintStates,
                    decoration: InputDecoration(
                      label: _buildProviderInputLabel(
                        AppLocalizations.of(context)!.providerApiUrlLabel,
                      ),
                      hint: ExcludeSemantics(
                        child: ConstrainedInputHint(
                          AppLocalizations.of(context)!.providerApiUrlHint,
                          statesController: hintStates,
                        ),
                      ),
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.link, color: Colors.orange),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                _ConstrainedProviderHintField(
                  hint: AppLocalizations.of(context)!.providerApiKeyInputHint,
                  builder: (context, hintStates) => TextField(
                    controller: _keyController,
                    statesController: hintStates,
                    decoration: InputDecoration(
                      label: _buildProviderInputLabel(
                        AppLocalizations.of(context)!.mcpApiKey,
                      ),
                      hint: ExcludeSemantics(
                        child: ConstrainedInputHint(
                          AppLocalizations.of(context)!.providerApiKeyInputHint,
                          statesController: hintStates,
                        ),
                      ),
                      border: const OutlineInputBorder(),
                      prefixIcon: const Icon(Icons.key, color: Colors.amber),
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscureKey ? Icons.visibility_off : Icons.visibility,
                          color: Colors.grey,
                        ),
                        onPressed: () =>
                            setState(() => _obscureKey = !_obscureKey),
                      ),
                    ),
                    obscureText: _obscureKey,
                  ),
                ),
                if (_isLlmType) ...[
                  const SizedBox(height: 16),
                  // 端点类型：该供应商下所有对话统一使用的协议格式
                  DropdownButtonFormField<String>(
                    dropdownColor: StroomMenuStyle.surface(context),
                    borderRadius: StroomMenuStyle.borderRadius,
                    isExpanded: true,
                    initialValue: _endpointType,
                    decoration: InputDecoration(
                      label: _buildProviderInputLabel(
                        AppLocalizations.of(context)!.providerEndpointTypeLabel,
                      ),
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.hub_outlined, color: Colors.blue),
                    ),
                    items: [
                      DropdownMenuItem(
                        value: 'openai',
                        child: ConstrainedText(
                          AppLocalizations.of(context)!.providerEndpointOpenAi,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      DropdownMenuItem(
                        value: 'anthropic',
                        child: ConstrainedText(
                          AppLocalizations.of(context)!
                              .providerEndpointAnthropic,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      DropdownMenuItem(
                        value: 'responses',
                        child: ConstrainedText(
                          AppLocalizations.of(context)!.endpointResponsesApi,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _endpointType = v);
                    },
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _endpointType == 'anthropic'
                        ? AppLocalizations.of(context)!
                            .providerAnthropicEndpointHelp
                        : _endpointType == 'responses'
                            ? AppLocalizations.of(context)!
                                .providerResponsesEndpointHelp
                            : AppLocalizations.of(context)!
                                .providerOpenAiEndpointHelp,
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                ],
              ],
      ),
    );
  }

  Widget _buildParameterSettingsTab(ColorScheme cs) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!_isLlmType) ..._buildOverrideRuleSection(cs),
          if (_isOcrType) ...[
            _ConstrainedProviderHintField(
              hint: AppLocalizations.of(context)!.providerUseAppDefault,
              builder: (context, hintStates) => TextField(
                key: const Key('ocr_provider_request_size_budget_mib'),
                controller: _ocrRequestSizeBudgetController,
                statesController: hintStates,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  label: _buildProviderInputLabel(
                    AppLocalizations.of(context)!.providerRequestJsonDefault,
                  ),
                  hint: LayoutBuilder(
                    builder: (context, constraints) {
                      final maxWidth = constraints.maxWidth;
                      return ClipRect(
                        child: SizedBox(
                          width: maxWidth.isFinite ? maxWidth : null,
                          child: ExcludeSemantics(
                            child: ConstrainedInputHint(
                              AppLocalizations.of(context)!
                                  .providerUseAppDefault,
                              statesController: hintStates,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  suffixText: 'MiB',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              AppLocalizations.of(context)!.providerModelJsonBudgetHelp,
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              key: const Key('ocr_provider_image_processing_mode'),
              initialValue: _ocrImageProcessingMode,
              isExpanded: true,
              borderRadius: StroomMenuStyle.borderRadius,
              dropdownColor: StroomMenuStyle.surface(context),
              decoration: InputDecoration(
                label: _buildProviderInputLabel(
                  AppLocalizations.of(context)!.ocrImageProcessingDefault,
                ),
                border: const OutlineInputBorder(),
              ),
              items: [
                DropdownMenuItem(
                  value: 'automatic',
                  child: Text(
                      AppLocalizations.of(context)!.ocrImageQualityAutomatic),
                ),
                DropdownMenuItem(
                  value: 'original',
                  child: Text(
                      AppLocalizations.of(context)!.ocrImageQualityOriginal),
                ),
                DropdownMenuItem(
                  value: 'standard',
                  child: Text(
                      AppLocalizations.of(context)!.ocrImageQualityStandard),
                ),
                DropdownMenuItem(
                  value: 'custom',
                  child:
                      Text(AppLocalizations.of(context)!.ocrImageQualityCustom),
                ),
              ],
              onChanged: (value) {
                if (value != null) {
                  setState(() => _ocrImageProcessingMode = value);
                }
              },
            ),
            if (_ocrImageProcessingMode == 'custom') ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('ocr_provider_image_max_dimension'),
                      controller: _ocrImageMaxDimensionController,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: AppLocalizations.of(context)!
                            .ocrImageCustomDimension,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      key: const Key('ocr_provider_image_quality'),
                      controller: _ocrImageQualityController,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText:
                            AppLocalizations.of(context)!.ocrImageCustomQuality,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 20),
          ],
          if (_isAsrType) ...[
            ..._buildAsrUploadSection(cs),
            const SizedBox(height: 32),
            ..._buildAsrFallbackSection(cs),
            const SizedBox(height: 32),
            ..._buildAsrPreprocessingSection(cs),
            const SizedBox(height: 32),
            ..._buildAsrChunkingSection(cs),
            const SizedBox(height: 32),
            ..._buildAsrCompressionSection(cs),
          ],
          if (_isLlmType) ..._buildReasoningParamsSection(cs),
          if (_isLlmType) ..._buildLlmParamsSection(cs),
          ..._buildCustomParamsSection(cs),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  List<Widget> _buildOverrideRuleSection(ColorScheme cs) {
    return [
      // Override rule explanation (like assistant settings)
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: cs.tertiaryContainer.withValues(alpha: 0.3),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline, size: 16, color: cs.tertiary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                AppLocalizations.of(context)!.providerRequestParamsHelp,
                style: TextStyle(fontSize: 12, color: cs.onTertiaryContainer),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
    ];
  }

  List<Widget> _buildAsrUploadSection(ColorScheme cs) {
    return [
      Text(
        AppLocalizations.of(context)!.providerUploadSettings,
        style: TextStyle(
          fontWeight: FontWeight.w800,
          fontSize: 18,
          color: cs.primary,
          letterSpacing: 0.3,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        AppLocalizations.of(context)!.providerUploadMethodHelp,
        style: Theme.of(context)
            .textTheme
            .bodyMedium
            ?.copyWith(color: cs.onSurfaceVariant, height: 1.4),
      ),
      const SizedBox(height: 16),
      _buildResponsiveSettingsRow(
        context,
        label: AppLocalizations.of(context)!.providerUploadMethod,
        controlBuilder: (isExpanded) => Container(
          decoration: BoxDecoration(
            border: Border.all(color: cs.outlineVariant),
            borderRadius: BorderRadius.circular(8),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<AudioUploadMethod>(
              dropdownColor: StroomMenuStyle.surface(context),
              borderRadius: StroomMenuStyle.borderRadius,
              value: _uploadMethod,
              isDense: true,
              isExpanded: isExpanded,
              selectedItemBuilder: (context) => [
                _buildAsrSelectedDropdownText(
                  context,
                  AppLocalizations.of(context)!.providerMultipart,
                ),
                _buildAsrSelectedDropdownText(context, 'Base64 JSON'),
                _buildAsrSelectedDropdownText(
                  context,
                  AppLocalizations.of(context)!.providerUrlUpload,
                ),
              ],
              items: [
                DropdownMenuItem(
                  value: AudioUploadMethod.multipart,
                  child: ConstrainedText(
                    AppLocalizations.of(context)!.providerMultipart,
                    style: Theme.of(context).textTheme.bodyMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                DropdownMenuItem(
                  value: AudioUploadMethod.base64Json,
                  child: ConstrainedText(
                    'Base64 JSON',
                    style: Theme.of(context).textTheme.bodyMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                DropdownMenuItem(
                  value: AudioUploadMethod.url,
                  child: ConstrainedText(
                    AppLocalizations.of(context)!.providerUrlUpload,
                    style: Theme.of(context).textTheme.bodyMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _uploadMethod = v);
              },
            ),
          ),
        ),
      ),
      const SizedBox(height: 8),
      Text(
        _uploadMethod == AudioUploadMethod.multipart
            ? AppLocalizations.of(context)!.providerUploadMultipartHelp
            : _uploadMethod == AudioUploadMethod.base64Json
                ? AppLocalizations.of(context)!.providerUploadBase64Help
                : AppLocalizations.of(context)!.providerUploadUrlHelp,
        style: TextStyle(
          fontSize: 12,
          color: cs.onSurfaceVariant.withAlpha(180),
          height: 1.4,
        ),
      ),
      const SizedBox(height: 20),
      if (_uploadMethod != AudioUploadMethod.url)
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildResponsiveSettingsRow(
              context,
              label: AppLocalizations.of(context)!.providerMaxUploadSize,
              minimumControlWidth: 90,
              controlBuilder: (_) => SizedBox(
                width: 90,
                child: TextField(
                  controller: _maxFileSizeController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 13),
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 8,
                    ),
                    border: OutlineInputBorder(),
                    suffixText: 'MB',
                    errorText: _maxFileSizeError,
                  ),
                  onChanged: (v) {
                    final parsed = double.tryParse(v.trim());
                    setState(() {
                      if (parsed != null && parsed.isFinite && parsed > 0) {
                        _maxFileSizeMb = parsed;
                        _maxFileSizeError = null;
                      } else {
                        _maxFileSizeError = AppLocalizations.of(context)!
                            .providerMaxUploadSizePositive;
                      }
                    });
                  },
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              AppLocalizations.of(context)!.providerUploadBudgetHelp,
              style: TextStyle(
                fontSize: 12,
                color: cs.onSurfaceVariant.withAlpha(180),
                height: 1.4,
              ),
            ),
          ],
        ),
    ];
  }

  List<Widget> _buildAsrFallbackSection(ColorScheme cs) {
    return [
      Text(
        AppLocalizations.of(context)!.providerFallbackStrategy,
        style: TextStyle(
          fontWeight: FontWeight.w800,
          fontSize: 18,
          color: cs.primary,
          letterSpacing: 0.3,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        AppLocalizations.of(context)!.providerFallbackTriggerHelp,
        style: Theme.of(context)
            .textTheme
            .bodyMedium
            ?.copyWith(color: cs.onSurfaceVariant, height: 1.4),
      ),
      const SizedBox(height: 16),
      _buildResponsiveSettingsRow(
        context,
        label: AppLocalizations.of(context)!.providerFallbackMethod,
        controlBuilder: (isExpanded) => Container(
          decoration: BoxDecoration(
            border: Border.all(color: cs.outlineVariant),
            borderRadius: BorderRadius.circular(8),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              dropdownColor: StroomMenuStyle.surface(context),
              borderRadius: StroomMenuStyle.borderRadius,
              value: _fallbackMethod,
              isDense: true,
              isExpanded: isExpanded,
              selectedItemBuilder: (context) => [
                _buildAsrSelectedDropdownText(
                  context,
                  AppLocalizations.of(context)!.providerFallbackNone,
                ),
                _buildAsrSelectedDropdownText(
                  context,
                  AppLocalizations.of(context)!.providerFallbackSpecific,
                ),
                _buildAsrSelectedDropdownText(
                  context,
                  AppLocalizations.of(context)!.providerFallbackGeneric,
                ),
                _buildAsrSelectedDropdownText(
                  context,
                  AppLocalizations.of(context)!.providerFallbackAll,
                  style: Theme.of(context)
                      .textTheme
                      .labelLarge
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ],
              items: [
                DropdownMenuItem(
                  value: 'none',
                  child: ConstrainedText(
                    AppLocalizations.of(context)!.providerFallbackNone,
                    style: Theme.of(context).textTheme.bodyMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                DropdownMenuItem(
                  value: 'specific',
                  child: ConstrainedText(
                    AppLocalizations.of(context)!.providerFallbackSpecific,
                    style: Theme.of(context).textTheme.bodyMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                DropdownMenuItem(
                  value: 'generic',
                  child: ConstrainedText(
                    AppLocalizations.of(context)!.providerFallbackGeneric,
                    style: Theme.of(context).textTheme.bodyMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                DropdownMenuItem(
                  value: 'all',
                  child: ConstrainedText(
                    AppLocalizations.of(context)!.providerFallbackAll,
                    style: Theme.of(context)
                        .textTheme
                        .labelLarge
                        ?.copyWith(fontWeight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _fallbackMethod = v);
              },
            ),
          ),
        ),
      ),
      const SizedBox(height: 8),
      Text(
        _fallbackMethod == 'specific'
            ? AppLocalizations.of(context)!.providerFallbackSpecificHelp
            : _fallbackMethod == 'generic'
                ? AppLocalizations.of(context)!.providerFallbackGenericHelp
                : _fallbackMethod == 'all'
                    ? AppLocalizations.of(context)!.providerFallbackAllHelp
                    : AppLocalizations.of(context)!.providerFallbackRejectHelp,
        style: TextStyle(
          fontSize: 12,
          color: cs.onSurfaceVariant.withAlpha(180),
          height: 1.4,
        ),
      ),
    ];
  }

  List<Widget> _buildAsrPreprocessingSection(ColorScheme cs) {
    return [
      Text(
        AppLocalizations.of(context)!.providerPreprocessing,
        style: TextStyle(
          fontWeight: FontWeight.w800,
          fontSize: 18,
          color: cs.primary,
          letterSpacing: 0.3,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        AppLocalizations.of(context)!.providerPreprocessingHelp,
        style: Theme.of(context)
            .textTheme
            .bodyMedium
            ?.copyWith(color: cs.onSurfaceVariant, height: 1.4),
      ),
      const SizedBox(height: 16),
      _buildResponsiveSettingsRow(
        context,
        label: AppLocalizations.of(context)!.providerPreprocessingMethod,
        controlBuilder: (isExpanded) => Container(
          decoration: BoxDecoration(
            border: Border.all(color: cs.outlineVariant),
            borderRadius: BorderRadius.circular(8),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              dropdownColor: StroomMenuStyle.surface(context),
              borderRadius: StroomMenuStyle.borderRadius,
              value: _preprocessing,
              isDense: true,
              isExpanded: isExpanded,
              selectedItemBuilder: (context) => [
                _buildAsrSelectedDropdownText(
                  context,
                  AppLocalizations.of(context)!.providerPreprocessNone,
                ),
                _buildAsrSelectedDropdownText(
                  context,
                  AppLocalizations.of(context)!.providerPreprocessResample,
                ),
              ],
              items: [
                DropdownMenuItem(
                  value: 'none',
                  child: ConstrainedText(
                    AppLocalizations.of(context)!.providerPreprocessNone,
                    style: Theme.of(context).textTheme.bodyMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                DropdownMenuItem(
                  value: 'resampleMono',
                  child: ConstrainedText(
                    AppLocalizations.of(context)!.providerPreprocessResample,
                    style: Theme.of(context).textTheme.bodyMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _preprocessing = v);
              },
            ),
          ),
        ),
      ),
      const SizedBox(height: 8),
      Text(
        _preprocessing == 'resampleMono'
            ? AppLocalizations.of(context)!.providerPreprocessResampleHelp
            : AppLocalizations.of(context)!.providerPreprocessNoneHelp,
        style: TextStyle(
          fontSize: 12,
          color: cs.onSurfaceVariant.withAlpha(180),
          height: 1.4,
        ),
      ),
    ];
  }
}

class _ConstrainedProviderHintField extends StatefulWidget {
  const _ConstrainedProviderHintField({
    required this.hint,
    required this.builder,
  });

  final String hint;
  final Widget Function(BuildContext, MaterialStatesController) builder;

  @override
  State<_ConstrainedProviderHintField> createState() =>
      _ConstrainedProviderHintFieldState();
}

class _ConstrainedProviderHintFieldState
    extends State<_ConstrainedProviderHintField> {
  final _hintStates = MaterialStatesController();

  @override
  void dispose() {
    _hintStates.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      Semantics(hint: widget.hint, child: widget.builder(context, _hintStates));
}
