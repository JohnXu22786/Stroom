import 'package:flutter/material.dart';
import 'package:stroom/feedback/stroom_feedback.dart';

import '../l10n/app_localizations.dart';
import '../services/camera_capture_preferences.dart';

class CameraCaptureSettingsPage extends StatefulWidget {
  const CameraCaptureSettingsPage({super.key});

  @override
  State<CameraCaptureSettingsPage> createState() =>
      _CameraCaptureSettingsPageState();
}

class _CameraCaptureSettingsPageState extends State<CameraCaptureSettingsPage> {
  CameraCaptureMode? _mode;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    CameraCapturePreferences.read().then(
      (mode) {
        if (mounted) setState(() => _mode = mode);
      },
      onError: (_) {
        if (mounted) setState(() => _mode = CameraCaptureMode.stroom);
      },
    );
  }

  Future<void> _select(CameraCaptureMode mode) async {
    if (_saving || mode == _mode) return;
    setState(() => _saving = true);
    try {
      await CameraCapturePreferences.write(mode);
      if (mounted) setState(() => _mode = mode);
    } catch (_) {
      if (mounted) {
        StroomFeedback.showText(
          context,
          AppLocalizations.of(context)!.cameraCaptureSaveFailed,
          kind: IslandFeedbackKind.error,
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final strings = AppLocalizations.of(context)!;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          strings.cameraCaptureSettings,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 20),
        RadioGroup<CameraCaptureMode>(
          groupValue: _mode,
          onChanged: (value) {
            if (!_saving && _mode != null) _select(value!);
          },
          child: Column(
            children: [
              RadioListTile<CameraCaptureMode>(
                value: CameraCaptureMode.stroom,
                title: Text(strings.cameraCaptureStroom),
                subtitle: Text(strings.cameraCaptureStroomDescription),
                secondary: Icon(
                  Icons.camera_alt_outlined,
                  color: colors.primary,
                ),
              ),
              RadioListTile<CameraCaptureMode>(
                value: CameraCaptureMode.system,
                title: Text(strings.cameraCaptureSystem),
                subtitle: Text(strings.cameraCaptureSystemDescription),
                secondary: Icon(
                  Icons.smartphone_outlined,
                  color: colors.primary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text(
          strings.cameraCaptureAppliesTo,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ],
    );
  }
}
