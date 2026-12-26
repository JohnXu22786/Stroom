import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../models/chat_message.dart';
import '../providers/conversation_provider.dart';
import '../services/attachment_recovery.dart';
import '../services/attachment_storage.dart';
import '../utils/format_file_size.dart';
import '../widgets/constrained_text.dart';

typedef _Entry = ({String title, Attachment file, bool draft});

class AttachmentHealthPage extends ConsumerStatefulWidget {
  const AttachmentHealthPage({super.key, this.focusId});
  final String? focusId;

  @override
  ConsumerState<AttachmentHealthPage> createState() => _HealthState();
}

class _HealthState extends ConsumerState<AttachmentHealthPage> {
  var _busy = true;
  var _error = false;
  var _total = 0;
  List<_Entry> _missing = [];

  @override
  void initState() {
    super.initState();
    _scan();
  }

  Future<void> _scan() async {
    setState(() {
      _busy = true;
      _error = false;
    });
    try {
      final notifier = ref.read(conversationsProvider.notifier);
      await notifier.ready;
      if (mounted) {
        await notifier.recoverAttachments();
      }
      if (!mounted) return;
      final entries = [
        for (final c in ref.read(conversationsProvider)) ...[
          for (final m in c.messages)
            for (final a in m.attachments)
              (title: c.title, file: a, draft: false),
          for (final a in c.draftAttachments)
            (title: c.title, file: a, draft: true),
        ],
      ];
      final available = (await AttachmentRecovery.availablePaths(
        entries.map((entry) => entry.file.storagePath),
      ));
      final missing = <_Entry>[];
      for (final entry in entries) {
        if (!mounted) return;
        if (entry.file.missingOriginal ||
            !(available?.contains(entry.file.storagePath) ??
                await AttachmentRecovery.intact(entry.file.toMap()))) {
          missing.add(entry);
        }
      }
      final focus = missing.indexWhere((e) => e.file.id == widget.focusId);
      if (focus > 0) missing.insert(0, missing.removeAt(focus));
      _total = entries.length;
      _missing = missing;
    } catch (_) {
      _error = true;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _repair(Attachment file, {required bool pick}) async {
    if (_busy) return;
    final strings = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      final data = file.toMap();
      final files = pick
          ? await FilePicker.pickFiles(type: FileType.any)
          : null;
      if (files != null && files.isEmpty) return;
      if (files != null && await files.first.length() != file.fileSize) {
        throw const FormatException();
      }
      final bytes = files == null
          ? await AttachmentRecovery().findCopy(data)
          : await files.first.readAsBytes();
      if (bytes == null) {
        if (mounted) {
          messenger.showSnackBar(
            SnackBar(content: Text(strings.attachmentMissing)),
          );
        }
        return;
      }
      if (!mounted) return;
      final path = await AttachmentRecovery.saveVerified(data, bytes);
      if (!mounted) return;
      if (!await ref
          .read(conversationsProvider.notifier)
          .relinkAttachment(file, path)) {
        throw StateError('Attachment changed during repair');
      }
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(strings.attachmentFixed)));
      await _scan();
    } catch (error) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              error is FormatException
                  ? strings.attachmentMismatch
                  : strings.attachmentCheckFailed,
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(
        title: ConstrainedText(
          s.attachmentHealth,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        scrolledUnderElevation: 0,
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: _busy || _error ? 1 : _missing.length + 1,
              itemBuilder: (context, index) {
                if (_busy) {
                  return LinearProgressIndicator(
                    semanticsLabel: s.attachmentScan,
                  );
                }
                if (index == 0) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _error
                            ? s.attachmentCheckFailed
                            : '${s.attachmentTotal}  $_total\n${s.attachmentMissing}  ${_missing.length}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      TextButton.icon(
                        onPressed: _scan,
                        icon: const Icon(Icons.refresh),
                        label: Text(s.attachmentScan),
                      ),
                    ],
                  );
                }
                final entry = _missing[index - 1];
                final file = entry.file;
                final thumb = file.thumbnailPath;
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          file.fileName,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          [
                            entry.title,
                            if (entry.draft) s.attachmentDraft,
                            MaterialLocalizations.of(context)
                                .formatMediumDate(file.createdAt),
                            formatFileSize(file.fileSize),
                          ].join(' · '),
                        ),
                        if (thumb != null &&
                            AttachmentRecovery.key(thumb) != null) ...[
                          Text(s.attachmentPreviewOnly),
                          FutureBuilder(
                            future: AttachmentStorage.readFile(
                              thumb,
                              maxBytes: 8 * 1024 * 1024,
                            ),
                            builder: (context, snapshot) => snapshot.hasData
                                ? Image.memory(
                                    snapshot.data!,
                                    height: 112,
                                    errorBuilder: (_, _, _) =>
                                        const Icon(Icons.broken_image_outlined),
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ],
                        Wrap(
                          spacing: 8,
                          children: [
                            TextButton(
                              onPressed: () => _repair(file, pick: false),
                              child: Text(s.attachmentRepair),
                            ),
                            OutlinedButton(
                              onPressed: () => _repair(file, pick: true),
                              child: Text(s.attachmentRelink),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
