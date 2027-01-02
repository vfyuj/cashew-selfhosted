import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'package:sqlite3/sqlite3.dart';

import '../auth/auth_middleware.dart';
import '../storage.dart';

/// Maps common file extensions to their MIME types so browsers can render
/// attachments natively (images inline, PDFs with the built-in viewer).
const _mimeTypes = {
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.png': 'image/png',
  '.webp': 'image/webp',
  '.gif': 'image/gif',
  '.bmp': 'image/bmp',
  '.svg': 'image/svg+xml',
  '.pdf': 'application/pdf',
  '.txt': 'text/plain',
  '.html': 'text/html',
  '.csv': 'text/csv',
  '.json': 'application/json',
};

/// Resolves the MIME type for [filename] from its extension, defaulting to
/// `application/octet-stream` for unknown types.
String _mimeTypeForFilename(String filename) {
  final lower = filename.toLowerCase();
  for (final entry in _mimeTypes.entries) {
    if (lower.endsWith(entry.key)) {
      return entry.value;
    }
  }
  return 'application/octet-stream';
}

/// Transaction attachments (receipt photos and picked files), stored in the
/// user's own namespace on this server. Replaces the Google Drive upload the
/// fork inherited from upstream -- see specs/03-stage-1-kill-google.md.
///
/// Deliberately the same shape as the sync and backup routers so it reuses
/// [UserFileStore] unchanged: same filename validation, same layout.
/// A third namespace directory keeps attachments out of the way of the sync
/// snapshot diff (which lists every file in its namespace and would otherwise
/// treat a receipt photo as a peer device's database).
Router buildAttachmentRouter(Database db, String dataDir) {
  final router = Router();

  // Scoped by dataset, and it has to be: attachmentUrl() bakes this server's
  // URL into the transaction's note, and that note syncs. Scoped by user, a
  // receipt added by one member of a household would 404 for the other.
  UserFileStore storeFor(Request request) =>
      UserFileStore(dataDir, 'attachments', currentUser(request).datasetId);

  router.get('/list', (Request request) {
    final files = storeFor(request).list();
    return Response.ok(
      jsonEncode(files.map((f) => f.toJson()).toList()),
      headers: {'content-type': 'application/json'},
    );
  });

  router.put('/<filename>', (Request request, String filename) async {
    final bytes = await request.read().expand((chunk) => chunk).toList();
    try {
      storeFor(request).write(filename, bytes);
      return Response.ok('');
    } on InvalidFilenameException {
      return Response(400, body: 'invalid filename');
    }
  });

  router.get('/<filename>', (Request request, String filename) {
    try {
      final bytes = storeFor(request).read(filename);
      if (bytes == null) return Response.notFound('not found');
      final mimeType = _mimeTypeForFilename(filename);
      return Response.ok(bytes, headers: {'content-type': mimeType});
    } on InvalidFilenameException {
      return Response(400, body: 'invalid filename');
    }
  });

  /// A copied transaction shares the file with the original, and a deleted one
  /// can still be brought back with it. The last row to let go removes it.
  bool inUse(int dataset, String filename) =>
      db.select('SELECT 1 FROM finance_attachments WHERE dataset_id=? AND file=?',
          [dataset, filename]).isNotEmpty ||
      db
          .select(
              'SELECT attachments FROM removed_transactions WHERE dataset_id=?',
              [dataset])
          .any((r) => (jsonDecode(r['attachments']) as List)
              .any((file) => file['file'] == filename));

  router.delete('/<filename>', (Request request, String filename) {
    if (inUse(currentUser(request).datasetId, filename)) {
      return Response(409, body: 'in use');
    }
    try {
      storeFor(request).delete(filename);
      return Response.ok('');
    } on InvalidFilenameException {
      return Response(400, body: 'invalid filename');
    }
  });

  return router;
}
