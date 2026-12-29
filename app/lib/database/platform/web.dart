import 'dart:typed_data';
import 'package:drift/drift.dart';
import 'package:drift/web.dart';

QueryExecutor memoryExecutor() =>
    WebDatabase.withStorage(DriftWebStorage.volatile());

Future<Uint8List> portableDatabase(
    Uint8List? source, Future<void> Function(QueryExecutor) use) async {
  final storage = DriftWebStorage.volatile();
  if (source != null) await storage.store(source);
  // Closing the executor flushes sql.js into this private memory buffer.
  await use(WebDatabase.withStorage(storage));
  return source ?? (await storage.restore())!;
}
