import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:stroom/l10n/app_localizations.dart';

import '../models/tts_models.dart';
import '../widgets/constrained_text.dart';

enum ProviderEndpointFilter { all, openAi, anthropic, responses }

class ProviderConnectionPreset {
  final String id;
  final String name;
  final String vendor;
  final String endpointType;
  final String endpoint;
  final bool isCustom;
  final String? iconAsset;
  final String initials;
  final Color brandColor;
  final bool requiresApiKey;
  final List<String> aliases;

  const ProviderConnectionPreset({
    required this.id,
    required this.name,
    required this.vendor,
    required this.endpointType,
    required this.endpoint,
    this.isCustom = false,
    this.iconAsset,
    this.initials = '',
    this.brandColor = const Color(0xFF64748B),
    this.requiresApiKey = true,
    this.aliases = const [],
  });

  String get searchText => isCustom
      ? '$name $vendor'
      : '$name $vendor ${aliases.join(' ')} ${_filterForType(endpointType).name}';
}

const providerConnectionPresets = <ProviderConnectionPreset>[
  ProviderConnectionPreset(
    id: 'openai',
    name: 'OpenAI',
    vendor: 'OpenAI',
    endpointType: 'openai',
    endpoint: 'https://api.openai.com/v1/chat/completions',
    iconAsset: 'assets/images/providers/openai.svg',
    initials: 'O',
    brandColor: Color(0xFF111827),
  ),
  ProviderConnectionPreset(
    id: 'openai_responses',
    name: 'OpenAI Responses',
    vendor: 'OpenAI',
    endpointType: 'responses',
    endpoint: 'https://api.openai.com/v1/responses',
    iconAsset: 'assets/images/providers/openai.svg',
    initials: 'O',
    brandColor: Color(0xFF111827),
  ),
  ProviderConnectionPreset(
    id: 'anthropic',
    name: 'Anthropic',
    vendor: 'Anthropic',
    endpointType: 'anthropic',
    endpoint: 'https://api.anthropic.com/v1/messages',
    iconAsset: 'assets/images/providers/anthropic.svg',
    initials: 'A',
    brandColor: Color(0xFFD97757),
  ),
  ProviderConnectionPreset(
    id: 'deepseek',
    name: 'DeepSeek',
    vendor: 'DeepSeek',
    endpointType: 'openai',
    endpoint: 'https://api.deepseek.com/chat/completions',
    iconAsset: 'assets/images/providers/deepseek.svg',
    initials: 'D',
    brandColor: Color(0xFF4D6BFE),
    aliases: ['deep seek'],
  ),
  ProviderConnectionPreset(
    id: 'moonshot',
    name: 'Moonshot AI · Kimi API',
    vendor: 'Moonshot AI',
    endpointType: 'openai',
    endpoint: 'https://api.moonshot.ai/v1/chat/completions',
    iconAsset: 'assets/images/providers/moonshot.svg',
    initials: 'K',
    brandColor: Color(0xFF111827),
    aliases: ['kimi', 'moonshot kimi', 'kimi api'],
  ),
  ProviderConnectionPreset(
    id: 'glm',
    name: 'Zhipu GLM',
    vendor: 'Zhipu AI',
    endpointType: 'openai',
    endpoint: 'https://open.bigmodel.cn/api/paas/v4/chat/completions',
    initials: 'GLM',
    brandColor: Color(0xFF2867F0),
    aliases: ['bigmodel', '智谱', '智谱清言'],
  ),
  ProviderConnectionPreset(
    id: 'minimax',
    name: 'MiniMax',
    vendor: 'MiniMax',
    endpointType: 'openai',
    endpoint: 'https://api.minimax.io/v1/chat/completions',
    iconAsset: 'assets/images/providers/minimax.svg',
    initials: 'M',
    brandColor: Color(0xFF8B5CF6),
  ),
  ProviderConnectionPreset(
    id: 'qwen',
    name: 'Qwen (DashScope)',
    vendor: 'Alibaba Cloud',
    endpointType: 'openai',
    endpoint: 'https://dashscope-intl.aliyuncs.com/compatible-mode/v1/chat/completions',
    iconAsset: 'assets/images/providers/alibaba_cloud.svg',
    initials: 'Q',
    brandColor: Color(0xFFFF6A00),
    aliases: ['qwen', '通义千问', 'dashscope'],
  ),
  ProviderConnectionPreset(
    id: 'mistral',
    name: 'Mistral AI',
    vendor: 'Mistral AI',
    endpointType: 'openai',
    endpoint: 'https://api.mistral.ai/v1/chat/completions',
    iconAsset: 'assets/images/providers/mistral.svg',
    initials: 'M',
    brandColor: Color(0xFFFF7000),
  ),
  ProviderConnectionPreset(
    id: 'groq',
    name: 'Groq',
    vendor: 'Groq',
    endpointType: 'openai',
    endpoint: 'https://api.groq.com/openai/v1/chat/completions',
    initials: 'G',
    brandColor: Color(0xFFF55036),
  ),
  ProviderConnectionPreset(
    id: 'openrouter',
    name: 'OpenRouter',
    vendor: 'OpenRouter',
    endpointType: 'openai',
    endpoint: 'https://openrouter.ai/api/v1/chat/completions',
    iconAsset: 'assets/images/providers/openrouter.svg',
    initials: 'O',
    brandColor: Color(0xFF64748B),
  ),
  ProviderConnectionPreset(
    id: 'siliconflow',
    name: 'SiliconFlow',
    vendor: 'SiliconFlow',
    endpointType: 'openai',
    endpoint: 'https://api.siliconflow.com/v1/chat/completions',
    initials: 'S',
    brandColor: Color(0xFF4D6BFE),
    aliases: ['硅基流动'],
  ),
  ProviderConnectionPreset(
    id: 'together',
    name: 'Together AI',
    vendor: 'Together AI',
    endpointType: 'openai',
    endpoint: 'https://api.together.xyz/v1/chat/completions',
    initials: 'T',
    brandColor: Color(0xFF111827),
  ),
  ProviderConnectionPreset(
    id: 'fireworks',
    name: 'Fireworks AI',
    vendor: 'Fireworks AI',
    endpointType: 'openai',
    endpoint: 'https://api.fireworks.ai/inference/v1/chat/completions',
    initials: 'F',
    brandColor: Color(0xFFF97316),
  ),
  ProviderConnectionPreset(
    id: 'ollama',
    name: 'Ollama',
    vendor: 'Ollama',
    endpointType: 'openai',
    endpoint: 'http://localhost:11434/v1/chat/completions',
    iconAsset: 'assets/images/providers/ollama.svg',
    initials: 'O',
    brandColor: Color(0xFF101010),
    requiresApiKey: false,
    aliases: ['local', '本地'],
  ),
  ProviderConnectionPreset(
    id: 'custom',
    name: 'Custom endpoint',
    vendor: 'Custom',
    endpointType: 'openai',
    endpoint: '',
    initials: '+',
    brandColor: Color(0xFF64748B),
    requiresApiKey: true,
    isCustom: true,
  ),
];

ProviderEndpointFilter _filterForType(String endpointType) =>
    switch (endpointType) {
      'anthropic' => ProviderEndpointFilter.anthropic,
      'responses' => ProviderEndpointFilter.responses,
      _ => ProviderEndpointFilter.openAi,
    };

List<ProviderConnectionPreset> filterProviderConnectionPresets(
  String query,
  ProviderEndpointFilter filter, {
  String? customEndpointLabel,
}) {
  final normalizedQuery = query.trim().toLowerCase();
  final presets = providerConnectionPresets
      .where((preset) {
        final matchesFilter =
            filter == ProviderEndpointFilter.all ||
            (!preset.isCustom &&
                filter == ProviderEndpointFilter.openAi &&
                preset.endpointType == 'openai') ||
            (!preset.isCustom &&
                filter == ProviderEndpointFilter.anthropic &&
                preset.endpointType == 'anthropic') ||
            (!preset.isCustom &&
                filter == ProviderEndpointFilter.responses &&
                preset.endpointType == 'responses');
        final searchText = preset.isCustom
            ? '${customEndpointLabel ?? preset.name} ${preset.vendor}'
            : preset.searchText;
        return matchesFilter &&
            (normalizedQuery.isEmpty ||
                searchText.toLowerCase().contains(normalizedQuery));
      })
      .toList(growable: false);
  return presets.toList()..sort((a, b) {
    if (a.isCustom != b.isCustom) return a.isCustom ? -1 : 1;
    final aVendor = a.isCustom ? customEndpointLabel ?? a.vendor : a.vendor;
    final bVendor = b.isCustom ? customEndpointLabel ?? b.vendor : b.vendor;
    final vendorOrder = _comparePickerText(aVendor, bVendor);
    if (vendorOrder != 0) return vendorOrder;
    final aName = a.isCustom ? customEndpointLabel ?? a.name : a.name;
    final bName = b.isCustom ? customEndpointLabel ?? b.name : b.name;
    final nameOrder = _comparePickerText(aName, bName);
    return nameOrder != 0 ? nameOrder : a.id.compareTo(b.id);
  });
}

int _comparePickerText(String a, String b) {
  final caseInsensitiveOrder = a.toLowerCase().compareTo(b.toLowerCase());
  return caseInsensitiveOrder != 0 ? caseInsensitiveOrder : a.compareTo(b);
}

Future<ProviderConfigItem?> showProviderConnectionSetup({
  required BuildContext context,
  required ProviderConfigItem config,
}) {
  return showDialog<ProviderConfigItem>(
    context: context,
    builder: (_) => _ProviderConnectionSetupDialog(config: config.copy()),
  );
}

class _ProviderConnectionSetupDialog extends StatefulWidget {
  final ProviderConfigItem config;

  const _ProviderConnectionSetupDialog({required this.config});

  @override
  State<_ProviderConnectionSetupDialog> createState() =>
      _ProviderConnectionSetupDialogState();
}

class _ProviderConnectionSetupDialogState
    extends State<_ProviderConnectionSetupDialog> {
  late final TextEditingController _searchController;
  late final TextEditingController _nameController;
  late final TextEditingController _endpointController;
  late final TextEditingController _keyController;
  ProviderEndpointFilter _filter = ProviderEndpointFilter.all;
  ProviderConnectionPreset? _selected;
  String? _lastSelectedPresetId;
  String _endpointType = 'openai';
  String? _endpointError;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
    _nameController = TextEditingController(text: widget.config.providerName);
    _endpointController = TextEditingController(text: widget.config.host);
    _keyController = TextEditingController(text: widget.config.key);
  }

  @override
  void dispose() {
    _searchController.dispose();
    _nameController.dispose();
    _endpointController.dispose();
    _keyController.dispose();
    super.dispose();
  }

  void _select(ProviderConnectionPreset preset) {
    setState(() {
      final selectionChanged = _lastSelectedPresetId != null
          ? _lastSelectedPresetId != preset.id
          : _endpointController.text.trim() != preset.endpoint;
      if (selectionChanged || !preset.requiresApiKey) {
        _keyController.clear();
      }
      _lastSelectedPresetId = preset.id;
      _selected = preset;
      _endpointType = preset.endpointType;
      _nameController.text = preset.isCustom ? '' : preset.name;
      _endpointController.text = preset.endpoint;
      _endpointError = null;
    });
  }

  void _returnToPicker() {
    setState(() {
      _selected = null;
      _searchController.clear();
      _filter = ProviderEndpointFilter.all;
    });
  }

  void _save() {
    final endpoint = _endpointController.text.trim();
    final parsedEndpoint = Uri.tryParse(endpoint);
    if (parsedEndpoint == null ||
        !parsedEndpoint.hasScheme ||
        !{'http', 'https'}.contains(parsedEndpoint.scheme.toLowerCase()) ||
        parsedEndpoint.host.isEmpty) {
      setState(
        () => _endpointError = AppLocalizations.of(context)!.providerApiUrlHint,
      );
      return;
    }
    final preset = _selected!;
    final name = _nameController.text.trim();
    final fallbackName = preset.isCustom
        ? AppLocalizations.of(context)!.providerSetupCustomEndpoint
        : preset.name;
    final effectiveName = name.isEmpty ? fallbackName : name;
    _nameController.text = effectiveName;
    final result = widget.config.copy()
      ..providerName = effectiveName
      ..host = endpoint
      ..key = _keyController.text.trim()
      ..endpointType = _endpointType;
    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final height = math.min(720.0, MediaQuery.sizeOf(context).height - 48);
    return PopScope(
      canPop: _selected == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selected != null) _returnToPicker();
      },
      child: Dialog(
        insetPadding: const EdgeInsets.all(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: SizedBox(
            height: height,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l10n.providerSetupTitle,
                              style: theme.textTheme.titleLarge,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              l10n.providerSetupDescription,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: MaterialLocalizations.of(context)
                            .closeButtonTooltip,
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: _selected == null
                        ? _buildPicker(context)
                        : _buildSetup(context),
                  ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (_selected != null)
                        TextButton.icon(
                          key: const ValueKey('provider_setup_change_provider'),
                          onPressed: _returnToPicker,
                          icon: const Icon(Icons.arrow_back),
                          label: Text(l10n.providerSetupChooseProvider),
                        ),
                      if (_selected != null)
                        FilledButton(
                          key: const ValueKey('provider_setup_save'),
                          onPressed: _save,
                          child: Text(
                            MaterialLocalizations.of(context).saveButtonLabel,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPicker(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;
    final presets = filterProviderConnectionPresets(
      _searchController.text,
      _filter,
      customEndpointLabel: l10n.providerSetupCustomEndpoint,
    );
    final groups = <String, List<ProviderConnectionPreset>>{};
    for (final preset in presets) {
      groups.putIfAbsent(preset.vendor, () => []).add(preset);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.providerSetupChooseProvider,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('provider_picker_search'),
          controller: _searchController,
          textInputAction: TextInputAction.search,
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => FocusScope.of(context).unfocus(),
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            hintText: l10n.providerSetupSearchProviders,
            border: const OutlineInputBorder(),
            suffixIcon: _searchController.text.isEmpty
                ? null
                : IconButton(
                    key: const ValueKey('provider_picker_clear'),
                    tooltip: MaterialLocalizations.of(context)
                        .clearButtonTooltip,
                    onPressed: () {
                      _searchController.clear();
                      setState(() {});
                    },
                    icon: const Icon(Icons.clear),
                  ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final (filter, label) in [
              (ProviderEndpointFilter.all, l10n.providerSetupFilterAll),
              (ProviderEndpointFilter.openAi, l10n.providerSetupFilterOpenAi),
              (
                ProviderEndpointFilter.anthropic,
                l10n.providerSetupFilterAnthropic,
              ),
              (
                ProviderEndpointFilter.responses,
                l10n.providerSetupFilterResponses,
              ),
            ])
              ChoiceChip(
                label: Text(label),
                selected: _filter == filter,
                onSelected: (selected) {
                  if (selected) setState(() => _filter = filter);
                },
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (groups.isEmpty)
          Padding(
            padding: const EdgeInsets.all(20),
            child: Center(
              child: Text(
                l10n.providerSetupNoProviders,
                style: TextStyle(color: cs.onSurfaceVariant),
              ),
            ),
          )
        else
          for (final entry in groups.entries) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
              child: Text(
                entry.key == 'Custom'
                    ? l10n.providerSetupCustomEndpoint
                    : entry.key,
                style: Theme.of(context).textTheme.labelLarge
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
            ),
            LayoutBuilder(
              builder: (context, constraints) {
                final columns = constraints.maxWidth >= 520 ? 2 : 1;
                final itemWidth =
                    (constraints.maxWidth - (columns - 1) * 8) / columns;
                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final preset in entry.value)
                      SizedBox(
                        width: itemWidth,
                        child: _buildPresetCard(context, preset),
                      ),
                  ],
                );
              },
            ),
          ],
      ],
    );
  }

  Widget _buildPresetCard(
    BuildContext context,
    ProviderConnectionPreset preset,
  ) {
    final cs = Theme.of(context).colorScheme;
    final title = preset.isCustom
        ? AppLocalizations.of(context)!.providerSetupCustomEndpoint
        : preset.name;
    return Semantics(
      button: true,
      child: OutlinedButton(
        key: ValueKey('provider_preset_${preset.id}'),
        onPressed: () => _select(preset),
        style: OutlinedButton.styleFrom(
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          side: BorderSide(color: cs.outlineVariant),
        ),
        child: Row(
          children: [
            if (preset.isCustom)
              Icon(Icons.add_link, color: cs.primary)
            else
              _providerLogo(context, preset, size: 24),
            const SizedBox(width: 10),
            Expanded(
              child: ConstrainedText(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const Icon(Icons.chevron_right),
          ],
        ),
      ),
    );
  }

  Widget _buildSetup(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final preset = _selected!;
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Card(
          key: const ValueKey('provider_setup_selected_summary'),
          margin: EdgeInsets.zero,
          color: cs.secondaryContainer,
          child: ListTile(
            leading: preset.isCustom
                ? Icon(Icons.add_link, color: cs.onSecondaryContainer)
                : _providerLogo(context, preset, size: 28),
            title: Text(
              preset.isCustom ? l10n.providerSetupCustomEndpoint : preset.name,
            ),
            subtitle: Text(preset.vendor),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          key: const ValueKey('provider_setup_name'),
          controller: _nameController,
          decoration: InputDecoration(
            label: Text(l10n.providerNameLabel),
            hintText: l10n.providerNameHint,
            border: const OutlineInputBorder(),
          ),
        ),
        if (preset.isCustom) ...[
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            key: const ValueKey('provider_setup_endpoint_type'),
            initialValue: _endpointType,
            isExpanded: true,
            decoration: InputDecoration(
              label: Text(l10n.providerEndpointTypeLabel),
              border: const OutlineInputBorder(),
            ),
            items: [
              DropdownMenuItem(
                value: 'openai',
                child: Text(l10n.providerEndpointOpenAi),
              ),
              DropdownMenuItem(
                value: 'anthropic',
                child: Text(l10n.providerEndpointAnthropic),
              ),
              DropdownMenuItem(
                value: 'responses',
                child: Text(l10n.endpointResponsesApi),
              ),
            ],
            onChanged: (value) =>
                setState(() => _endpointType = value ?? 'openai'),
          ),
        ],
        const SizedBox(height: 16),
        TextField(
          key: const ValueKey('provider_setup_endpoint'),
          controller: _endpointController,
          keyboardType: TextInputType.url,
          onChanged: (_) => setState(() => _endpointError = null),
          decoration: InputDecoration(
            label: Text(l10n.providerApiUrlLabel),
            hintText: l10n.providerApiUrlHint,
            border: const OutlineInputBorder(),
            errorText: _endpointError,
          ),
        ),
        if (preset.requiresApiKey) ...[
          const SizedBox(height: 16),
          TextField(
            key: const ValueKey('provider_setup_api_key'),
            controller: _keyController,
            obscureText: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => FocusScope.of(context).unfocus(),
            decoration: InputDecoration(
              label: Text(l10n.mcpApiKey),
              hintText: l10n.providerApiKeyInputHint,
              border: const OutlineInputBorder(),
              prefixIcon: const Icon(Icons.key),
            ),
          ),
        ],
      ],
    );
  }

  Widget _providerLogo(
    BuildContext context,
    ProviderConnectionPreset preset, {
    required double size,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final iconAsset =
        preset.iconAsset ??
        (preset.endpointType == 'anthropic'
            ? 'assets/images/providers/anthropic.svg'
            : 'assets/images/providers/openai.svg');
    final effectiveAsset =
        isDark &&
            (iconAsset.endsWith('/openai.svg') ||
                iconAsset.endsWith('/anthropic.svg'))
        ? iconAsset.replaceFirst('.svg', '_white.svg')
        : iconAsset;
    final iconSize = preset.id == 'anthropic' ? size * 0.68 : size * 0.82;
    if (preset.iconAsset == null &&
        !{'openai', 'openai_responses', 'anthropic'}.contains(preset.id)) {
      return Container(
        key: ValueKey('provider_logo_${preset.id}'),
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: preset.brandColor.withValues(alpha: isDark ? 0.24 : 0.12),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          preset.initials,
          style: TextStyle(
            color: preset.brandColor,
            fontSize: preset.initials.length > 1 ? 9 : 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
    }
    final tileColor = isDark && {'ollama', 'moonshot'}.contains(preset.id)
        ? Colors.white
        : preset.brandColor.withValues(alpha: isDark ? 0.18 : 0.08);
    return Container(
      key: ValueKey('provider_logo_${preset.id}'),
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: tileColor,
        borderRadius: BorderRadius.circular(8),
      ),
      child: SvgPicture.asset(
        effectiveAsset,
        width: iconSize,
        height: iconSize,
        fit: BoxFit.contain,
        excludeFromSemantics: true,
      ),
    );
  }
}
