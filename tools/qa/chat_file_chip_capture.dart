import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/chat/composer/chat_file_picker_dialog.dart';
import 'package:stroom/pages/chat/composer/file_picker_shared.dart';
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/utils/directory_store.dart';

Uint8List _minimalPdfFixture() {
  const objects = [
    '1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n',
    '2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n',
    '3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 72 72] '
        '/Contents 4 0 R >>\nendobj\n',
    '4 0 obj\n<< /Length 0 >>\nstream\n\nendstream\nendobj\n',
  ];
  final pdf = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[0];
  for (final object in objects) {
    offsets.add(pdf.length);
    pdf.write(object);
  }
  final xrefOffset = pdf.length;
  pdf.write('xref\n0 5\n0000000000 65535 f \n');
  for (final offset in offsets.skip(1)) {
    pdf.write('${offset.toString().padLeft(10, '0')} 00000 n \n');
  }
  pdf.write(
    'trailer\n<< /Size 5 /Root 1 0 R >>\nstartxref\n$xrefOffset\n%%EOF\n',
  );
  return Uint8List.fromList(utf8.encode(pdf.toString()));
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final query = Uri.base.queryParameters;
  final scale = double.tryParse(query['scale'] ?? '') ?? 3;
  final dark = query['theme'] == 'dark';
  if (query['route'] == 'picker') {
    final fileName = query['file'] ?? 'annual.pdf';
    final dot = fileName.lastIndexOf('.');
    final name = dot < 0 ? fileName : fileName.substring(0, dot);
    final format = dot < 0 ? 'txt' : fileName.substring(dot + 1);
    final sandbox =
        kIsWeb ? null : await Directory.systemTemp.createTemp('qa-chat-chip-');
    final databaseName =
        'qa_chat_chip_${DateTime.now().microsecondsSinceEpoch}';
    DirectoryMode.enabled = true;
    // Keep the arbitrary extension from the capture query visible in the
    // legacy text library, which is how this fixture models the picker source.
    DirectoryMode.unified = false;
    DirectoryMode.open = (root) => kIsWeb
        ? DirectoryStore.web(root, databaseName: databaseName)
        : DirectoryStore.native(root, documentsPath: sandbox!.path);
    final contents = format.toLowerCase() == 'pdf'
        ? _minimalPdfFixture()
        : Uint8List.fromList(utf8.encode('Stroom QA file picker fixture.\n'));
    await (await DirectoryMode.store('texts')).write('$name.$format', contents);
  }
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: const Locale('en', 'US'),
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.blue,
          brightness: Brightness.dark,
        ),
      ),
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      builder: (context, child) {
        final mediaQuery = MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(scale),
          disableAnimations: query['motion'] == 'off',
        );
        final captureTree = TickerMode(
          enabled: query['offscreen'] != 'true',
          child: child!,
        );
        if (query['motion'] == 'controlled') {
          return _MotionCaptureGate(
            mediaQuery: mediaQuery,
            child: captureTree,
          );
        }
        return MediaQuery(data: mediaQuery, child: captureTree);
      },
      home: query['route'] == 'picker'
          ? const _DialogRouteFixture()
          : Scaffold(
              body: const SafeArea(
                child: Align(
                  alignment: AlignmentDirectional.topStart,
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: _FileChipFixture(),
                  ),
                ),
              ),
            ),
    ),
  );
}

class _DialogRouteFixture extends StatefulWidget {
  const _DialogRouteFixture();

  @override
  State<_DialogRouteFixture> createState() => _DialogRouteFixtureState();
}

class _DialogRouteFixtureState extends State<_DialogRouteFixture> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (mounted) showAppFilePickerDialog(context);
    });
  }

  @override
  Widget build(BuildContext context) => const Scaffold();
}

class _MotionCaptureGate extends StatefulWidget {
  const _MotionCaptureGate({required this.mediaQuery, required this.child});

  final MediaQueryData mediaQuery;
  final Widget child;

  @override
  State<_MotionCaptureGate> createState() => _MotionCaptureGateState();
}

class _MotionCaptureGateState extends State<_MotionCaptureGate> {
  bool _enabled = false;

  @override
  void initState() {
    super.initState();
    ServicesBinding.instance.keyboard.addHandler(_handleKey);
  }

  bool _handleKey(KeyEvent event) {
    if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.keyM) {
      setState(() => _enabled = true);
      return true;
    }
    return false;
  }

  @override
  void dispose() {
    ServicesBinding.instance.keyboard.removeHandler(_handleKey);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MediaQuery(
      data: widget.mediaQuery.copyWith(disableAnimations: false),
      child: TickerMode(enabled: _enabled, child: widget.child),
    );
  }
}

class _FileChipFixture extends StatelessWidget {
  const _FileChipFixture();

  @override
  Widget build(BuildContext context) {
    final query = Uri.base.queryParameters;
    final fileName = query['file'] ??
        switch (query['name']) {
          'fit' => 'notes.txt',
          'two-line' => 'annual.pdf',
          _ => 'quarterly-report-2024-final-archive-version.pdf',
        };
    final textStyle = DefaultTextStyle.of(context).style.merge(
          TextStyle(
            fontSize: 10,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        );
    final textLayout = TextPainter(
      text: TextSpan(text: fileName, style: textStyle),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: 100);
    final twoLineLayout = TextPainter(
      text: TextSpan(text: fileName, style: textStyle),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 2,
      ellipsis: '…',
    )..layout(maxWidth: 100);
    debugPrint(
      'CHAT_FILE_CHIP_METRIC:${query['name'] ?? 'long'} '
      'lines=${textLayout.computeLineMetrics().length} '
      'height=${textLayout.height.toStringAsFixed(1)} '
      'twoLineHeight=${twoLineLayout.height.toStringAsFixed(1)} '
      'exceedsTwo=${twoLineLayout.didExceedMaxLines}',
    );
    return PreviewChip(
      fileName: fileName,
      bytes: Uint8List(0),
      isImage: false,
      onRemove: () {},
    );
  }
}
