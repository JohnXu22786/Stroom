import 'dart:convert';

import 'package:stroom/models/chat_message.dart';
import 'package:stroom/services/attachment_storage.dart';

/// Lets protocol unit tests supply already-selected bytes without creating
/// real user files. Tests that exercise missing originals still use the real
/// storage path because those attachments have no fixture payload here.
void useInlineAttachmentBytesForTests() {
  AttachmentStorage.readAttachmentBytesOverrideForTesting = (
    Attachment attachment, {
    required int? maxBytes,
  }) async {
    final encoded = attachment.base64Data;
    if (encoded == null || attachment.missingOriginal) return null;
    try {
      return base64Decode(encoded);
    } on FormatException {
      return null;
    }
  };
}

void resetInlineAttachmentBytesForTests() {
  AttachmentStorage.readAttachmentBytesOverrideForTesting = null;
}
