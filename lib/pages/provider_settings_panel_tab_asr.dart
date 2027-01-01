part of 'provider_settings_panel.dart';

// Extension methods on the State class cannot use @protected members
// (setState / state) without analyzer warnings, but the receiver IS the
// State/StateNotifier, so runtime behavior is identical to the original
// inline code.
// ignore_for_file: invalid_use_of_protected_member

extension _ProviderSettingsPanelTabAsrExt on _ProviderSettingsPanelState {
  List<Widget> _buildAsrChunkingSection(ColorScheme cs) {
    return [
      Text(
        AppLocalizations.of(context)!.providerAudioChunkingTitle,
        style: TextStyle(
          fontWeight: FontWeight.w800,
          fontSize: 18,
          color: cs.primary,
          letterSpacing: 0.3,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        AppLocalizations.of(context)!.providerAudioChunkingHint,
        style: Theme.of(context)
            .textTheme
            .bodyMedium
            ?.copyWith(color: cs.onSurfaceVariant, height: 1.4),
      ),
      const SizedBox(height: 16),
      _buildResponsiveSettingsRow(
        context,
        label: AppLocalizations.of(context)!.providerChunkingMode,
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
              value: _chunking,
              isDense: true,
              isExpanded: isExpanded,
              selectedItemBuilder: (context) => [
                _buildAsrSelectedDropdownText(
                  context,
                  AppLocalizations.of(context)!.providerChunkNone,
                ),
                _buildAsrSelectedDropdownText(
                  context,
                  AppLocalizations.of(context)!.providerChunkSmart,
                  style: Theme.of(context)
                      .textTheme
                      .labelLarge
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                _buildAsrSelectedDropdownText(
                  context,
                  AppLocalizations.of(context)!.providerChunkFixedDuration,
                ),
                _buildAsrSelectedDropdownText(
                  context,
                  AppLocalizations.of(context)!.providerChunkFixedSize,
                ),
              ],
              items: [
                DropdownMenuItem(
                  value: 'none',
                  child: ConstrainedText(
                    AppLocalizations.of(context)!.providerChunkNone,
                    style: Theme.of(context).textTheme.bodyMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                DropdownMenuItem(
                  value: 'silence',
                  child: ConstrainedText(
                    AppLocalizations.of(context)!.providerChunkSmart,
                    style: Theme.of(context)
                        .textTheme
                        .labelLarge
                        ?.copyWith(fontWeight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                DropdownMenuItem(
                  value: 'fixedDuration',
                  child: ConstrainedText(
                    AppLocalizations.of(context)!.providerChunkFixedDuration,
                    style: Theme.of(context).textTheme.bodyMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                DropdownMenuItem(
                  value: 'fixedSize',
                  child: ConstrainedText(
                    AppLocalizations.of(context)!.providerChunkFixedSize,
                    style: Theme.of(context).textTheme.bodyMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _chunking = v);
              },
            ),
          ),
        ),
      ),
      const SizedBox(height: 8),
      Text(
        _chunkingDescription(),
        style: TextStyle(
          fontSize: 12,
          color: cs.onSurfaceVariant.withAlpha(180),
          height: 1.4,
        ),
      ),
    ];
  }

  List<Widget> _buildAsrCompressionSection(ColorScheme cs) {
    return [
      Text(
        AppLocalizations.of(context)!.providerCompressionTitle,
        style: TextStyle(
          fontWeight: FontWeight.w800,
          fontSize: 18,
          color: cs.primary,
          letterSpacing: 0.3,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        AppLocalizations.of(context)!.providerCompressionHint,
        style: Theme.of(context)
            .textTheme
            .bodyMedium
            ?.copyWith(color: cs.onSurfaceVariant, height: 1.4),
      ),
      const SizedBox(height: 16),
      _buildResponsiveSettingsRow(
        context,
        label: AppLocalizations.of(context)!.providerCompressionMode,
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
              value: _compression,
              isDense: true,
              isExpanded: isExpanded,
              selectedItemBuilder: (context) => [
                _buildAsrSelectedDropdownText(context,
                    AppLocalizations.of(context)!.providerCompressionAuto),
                _buildAsrSelectedDropdownText(
                  context,
                  AppLocalizations.of(context)!.providerCompressionNone,
                ),
                _buildAsrSelectedDropdownText(
                  context,
                  AppLocalizations.of(context)!.providerCompressionAdpcm,
                ),
                _buildAsrSelectedDropdownText(
                  context,
                  AppLocalizations.of(context)!.providerCompressionFlac,
                ),
              ],
              items: [
                DropdownMenuItem(
                    value: 'auto',
                    child: ConstrainedText(
                        AppLocalizations.of(context)!.providerCompressionAuto,
                        style: Theme.of(context).textTheme.bodyMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis)),
                DropdownMenuItem(
                  value: 'none',
                  child: ConstrainedText(
                    AppLocalizations.of(context)!.providerCompressionNone,
                    style: Theme.of(context).textTheme.bodyMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                DropdownMenuItem(
                  value: 'adpcm',
                  child: ConstrainedText(
                    AppLocalizations.of(context)!.providerCompressionAdpcm,
                    style: Theme.of(context).textTheme.bodyMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                DropdownMenuItem(
                  value: 'flac',
                  child: ConstrainedText(
                    AppLocalizations.of(context)!.providerCompressionFlac,
                    style: Theme.of(context).textTheme.bodyMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _compression = v);
              },
            ),
          ),
        ),
      ),
      const SizedBox(height: 8),
      Text(
        _compression == 'auto'
            ? AppLocalizations.of(context)!.providerCompressionAutoDescription
            : _compression == 'adpcm'
                ? AppLocalizations.of(context)!
                    .providerCompressionAdpcmDescription
                : _compression == 'flac'
                    ? AppLocalizations.of(context)!
                        .providerCompressionFlacDescription
                    : AppLocalizations.of(context)!
                        .providerCompressionWavDescription,
        style: TextStyle(
          fontSize: 12,
          color: cs.onSurfaceVariant.withAlpha(180),
          height: 1.4,
        ),
      ),
    ];
  }

  void _resetProviderLlmParam(String name) {
    setState(() {
      switch (name) {
        case 'temperature':
          _temperature = (_initialLlmValues[name] as num).toDouble();
          _enableTemperature = _initialLlmEnabled[name]!;
        case 'top_p':
          _topP = (_initialLlmValues[name] as num).toDouble();
          _enableTopP = _initialLlmEnabled[name]!;
        case 'max_tokens':
          _maxTokensController.text = _initialLlmValues[name].toString();
          _enableMaxTokens = _initialLlmEnabled[name]!;
        case 'frequency_penalty':
          _frequencyPenalty = (_initialLlmValues[name] as num).toDouble();
          _enableFrequencyPenalty = _initialLlmEnabled[name]!;
        case 'presence_penalty':
          _presencePenalty = (_initialLlmValues[name] as num).toDouble();
          _enablePresencePenalty = _initialLlmEnabled[name]!;
        case 'seed':
          _seedController.text = _initialLlmValues[name].toString();
          _enableSeed = _initialLlmEnabled[name]!;
      }
      _editedLlmParamFields.removeWhere((field) => field.startsWith('$name.'));
    });
  }

  List<Widget> _buildLlmParamsSection(ColorScheme cs) {
    final strings = AppLocalizations.of(context)!;
    Widget slider(
      double value,
      double min,
      double max,
      int divisions,
      ValueChanged<double> onChanged,
    ) =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Slider(
              value: value,
              min: min,
              max: max,
              divisions: divisions,
              onChanged: onChanged,
            ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Text(
                value.toStringAsFixed(2),
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
          ],
        );
    return [
      // A legacy custom wire field replaces its matching built-in row.
      LlmParamSection(
        title: strings.providerLlmParams,
        children: [
          if (!_customParams.any((p) => p.paramName.trim() == 'temperature'))
            LlmParamSettingRow(
              flat: true,
              title: strings.providerTemperatureLabel,
              subtitle: 'temperature · ${_temperature.toStringAsFixed(2)}',
              enabled: _enableTemperature,
              canReset: _editedLlmParamFields.any(
                (f) => f.startsWith('temperature.'),
              ),
              onReset: () => _resetProviderLlmParam('temperature'),
              onEnabledChanged: (v) => setState(() {
                _enableTemperature = v;
                _editedLlmParamFields.add('temperature.enabled');
              }),
              details: slider(
                _temperature,
                0,
                2,
                40,
                (v) => setState(() {
                  _temperature = v;
                  _editedLlmParamFields.add('temperature.value');
                }),
              ),
            ),
          if (!_customParams.any((p) => p.paramName.trim() == 'top_p'))
            LlmParamSettingRow(
              flat: true,
              title: 'Top P',
              subtitle: 'top_p · ${_topP.toStringAsFixed(2)}',
              enabled: _enableTopP,
              canReset:
                  _editedLlmParamFields.any((f) => f.startsWith('top_p.')),
              onReset: () => _resetProviderLlmParam('top_p'),
              onEnabledChanged: (v) => setState(() {
                _enableTopP = v;
                _editedLlmParamFields.add('top_p.enabled');
              }),
              details: slider(
                _topP,
                0,
                1,
                20,
                (v) => setState(() {
                  _topP = v;
                  _editedLlmParamFields.add('top_p.value');
                }),
              ),
            ),
          if (!_customParams.any((p) => p.paramName.trim() == 'max_tokens'))
            LlmParamSettingRow(
              flat: true,
              title: strings.providerMaxOutputTokensLabel,
              subtitle: 'max_tokens · ${_maxTokensController.text}',
              enabled: _enableMaxTokens,
              canReset: _editedLlmParamFields.any(
                (f) => f.startsWith('max_tokens.'),
              ),
              onReset: () => _resetProviderLlmParam('max_tokens'),
              onEnabledChanged: (v) => setState(() {
                _enableMaxTokens = v;
                _editedLlmParamFields.add('max_tokens.enabled');
              }),
              details: TextField(
                controller: _maxTokensController,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: strings.providerMaxOutputTokensLabel,
                  border: const OutlineInputBorder(),
                ),
                onChanged: (_) => _editedLlmParamFields.add('max_tokens.value'),
              ),
            ),
          if (!_customParams
              .any((p) => p.paramName.trim() == 'frequency_penalty'))
            LlmParamSettingRow(
              flat: true,
              title: strings.providerFrequencyPenaltyLabel,
              subtitle:
                  'frequency_penalty · ${_frequencyPenalty.toStringAsFixed(2)}',
              enabled: _enableFrequencyPenalty,
              canReset: _editedLlmParamFields.any(
                (f) => f.startsWith('frequency_penalty.'),
              ),
              onReset: () => _resetProviderLlmParam('frequency_penalty'),
              onEnabledChanged: (v) => setState(() {
                _enableFrequencyPenalty = v;
                _editedLlmParamFields.add('frequency_penalty.enabled');
              }),
              details: slider(
                _frequencyPenalty,
                -2,
                2,
                40,
                (v) => setState(() {
                  _frequencyPenalty = v;
                  _editedLlmParamFields.add('frequency_penalty.value');
                }),
              ),
            ),
          if (!_customParams
              .any((p) => p.paramName.trim() == 'presence_penalty'))
            LlmParamSettingRow(
              flat: true,
              title: strings.providerPresencePenaltyLabel,
              subtitle:
                  'presence_penalty · ${_presencePenalty.toStringAsFixed(2)}',
              enabled: _enablePresencePenalty,
              canReset: _editedLlmParamFields.any(
                (f) => f.startsWith('presence_penalty.'),
              ),
              onReset: () => _resetProviderLlmParam('presence_penalty'),
              onEnabledChanged: (v) => setState(() {
                _enablePresencePenalty = v;
                _editedLlmParamFields.add('presence_penalty.enabled');
              }),
              details: slider(
                _presencePenalty,
                -2,
                2,
                40,
                (v) => setState(() {
                  _presencePenalty = v;
                  _editedLlmParamFields.add('presence_penalty.value');
                }),
              ),
            ),
          if (!_customParams.any((p) => p.paramName.trim() == 'seed'))
            LlmParamSettingRow(
              flat: true,
              title: strings.providerSeedLabel,
              subtitle: 'seed · ${_seedController.text}',
              enabled: _enableSeed,
              canReset: _editedLlmParamFields.any((f) => f.startsWith('seed.')),
              onReset: () => _resetProviderLlmParam('seed'),
              onEnabledChanged: (v) => setState(() {
                _enableSeed = v;
                _editedLlmParamFields.add('seed.enabled');
              }),
              details: TextField(
                controller: _seedController,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: strings.providerSeedLabel,
                  border: const OutlineInputBorder(),
                ),
                onChanged: (_) => _editedLlmParamFields.add('seed.value'),
              ),
            ),
        ],
      ),
      const SizedBox(height: 20),
    ];
  }

  String _chunkingDescription() {
    final strings = AppLocalizations.of(context)!;
    switch (_chunking) {
      case 'silence':
        return strings.providerChunkSmartDescription;
      case 'fixedDuration':
        return strings.providerChunkDurationDescription;
      case 'fixedSize':
        return strings.providerChunkSizeDescription;
      default:
        return strings.providerChunkNoneDescription;
    }
  }
}
