import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/widgets/provider_surfaces/provider_surfaces.dart';

@immutable
class MediaProviderPreset {
  const MediaProviderPreset({
    required this.id,
    required this.name,
    required this.host,
    required this.endpointType,
    required this.credentialConnector,
  });

  final String id;
  final String name;
  final String host;
  final String endpointType;
  final String credentialConnector;
}

/// The modules currently expose these native routes through their production
/// request builders. Other LLM connector presets are deliberately excluded.
String mediaModuleEndpointPath(String providerType) => switch (providerType) {
  'ocr' => '/v1/chat/completions',
  'asr' => '/v1/audio/transcriptions',
  'tts' => '/v1/audio/speech',
  _ => throw ArgumentError.value(providerType, 'providerType'),
};

Future<MediaProviderPreset?> showMediaProviderSetup({
  required BuildContext context,
  required String providerType,
}) {
  final path = mediaModuleEndpointPath(providerType);
  return Navigator.push<MediaProviderPreset>(
    context,
    MaterialPageRoute(
      builder: (_) =>
          _MediaProviderDirectory(providerType: providerType, path: path),
    ),
  );
}

class _MediaProviderDirectory extends StatefulWidget {
  const _MediaProviderDirectory({
    required this.providerType,
    required this.path,
  });
  final String providerType;
  final String path;

  @override
  State<_MediaProviderDirectory> createState() =>
      _MediaProviderDirectoryState();
}

class _MediaProviderDirectoryState extends State<_MediaProviderDirectory> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final openAi = MediaProviderPreset(
      id: 'openai-api',
      name: 'OpenAI',
      host: 'https://api.openai.com${widget.path}',
      endpointType: 'openai',
      credentialConnector: 'openai-api',
    );
    final compatible = MediaProviderPreset(
      id: 'openai-compatibility',
      name: l10n.llmAccountUiCustomOpenAI,
      host: '',
      endpointType: 'openai',
      credentialConnector: 'openai-compatibility',
    );
    return Scaffold(
      appBar: AppBar(title: Text(l10n.providerSetupTitle), centerTitle: true),
      body: ProviderBrandDirectory(
        searchController: _search,
        options: [
          ProviderBrandOption(
            id: openAi.id,
            name: openAi.name,
            logo: SvgPicture.asset(
              'assets/images/providers/openai.svg',
              width: 24,
              height: 24,
              semanticsLabel: 'OpenAI',
            ),
            description: openAi.host,
          ),
          ProviderBrandOption(
            id: compatible.id,
            name: compatible.name,
            logo: const Icon(Icons.dns_outlined),
            description: 'https://api.example.com${widget.path}',
          ),
        ],
        onSelected: (option) => Navigator.pop(
          context,
          option.id == openAi.id ? openAi : compatible,
        ),
        customOption: ListTile(
          leading: const Icon(Icons.add),
          title: Text(l10n.providerSetupCustomEndpoint),
          subtitle: Text('https://api.example.com${widget.path}'),
          trailing: const Icon(Icons.chevron_right),
        ),
        onCustom: () => Navigator.pop(
          context,
          MediaProviderPreset(
            id: 'custom',
            name: '',
            host: '',
            endpointType: 'openai',
            credentialConnector: 'openai-compatibility',
          ),
        ),
      ),
    );
  }
}
