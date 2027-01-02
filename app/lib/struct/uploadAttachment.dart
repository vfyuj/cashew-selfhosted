import 'dart:typed_data';

import 'package:cashew_selfhosted/struct/selfHostedClient.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;

/// Uploads to the signed-in server's attachment namespace and returns the URL
/// to record with the transaction. Throws when signed out -- unlike sync, there is no
/// sensible local fallback for "put this file somewhere the other device can
/// see it", so the user is told rather than silently losing the attachment.
Future<String> uploadAttachmentToServer({
  required Uint8List fileBytes,
  required String fileName,
}) async {
  // Timestamp prefix mirrors the Drive naming, and keeps two receipts picked
  // with the same camera-assigned name from overwriting each other.
  final String timestamp =
      DateFormat("yyyy-MM-dd-HHmmss").format(DateTime.now());
  final String storedName = _sanitizeFilename("$timestamp-$fileName");

  try {
    return await uploadAttachmentBytes(storedName, fileBytes);
  } on SelfHostedSignedOutException {
    throw ("attachment-requires-account".tr());
  }
}

/// The server rejects anything that isn't a bare filename. Strip separators
/// and anything else awkward in a URL here so a picked file with an odd name
/// fails at upload time rather than silently 400ing.
String _sanitizeFilename(String name) {
  final cleaned = name
      .replaceAll(RegExp(r'[\\/\s]+'), '-')
      .replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '');
  return cleaned.isEmpty ? 'attachment' : cleaned;
}
