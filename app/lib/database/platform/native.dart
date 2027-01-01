import 'dart:io';
import 'dart:typed_data';
import 'package:drift/isolate.dart';
import 'package:drift/native.dart';
import 'package:drift/drift.dart';

// SQLite is synchronous, so on the UI isolate loading a household snapshot
// would stop every running animation until it finished. Spawned on first open:
// a session that never connects must not leave an isolate behind. Don't replace
// this with createInBackground(File(':memory:')), which creates a real file.
QueryExecutor memoryExecutor() => LazyDatabase(() async {
      final isolate = await DriftIsolate.spawn(_openMemory);
      // The isolate stops when this only client closes.
      return isolate.connect(singleClientMode: true);
    });

QueryExecutor _openMemory() => NativeDatabase.memory();

Future<Uint8List> portableDatabase(
    Uint8List? source, Future<void> Function(QueryExecutor) use) async {
  // The native SQLite driver needs a file for the portable database image.
  // Never open the live projection or a previous installation's database.
  final dir = await Directory.systemTemp.createTemp('cashew-export-');
  try {
    final file = File('${dir.path}/snapshot.sqlite');
    if (source != null) await file.writeAsBytes(source);
    // Exports also run as the automatic backup right after launch. Reading a
    // picked file stays here, where its errors keep their original types.
    await use(source == null
        ? NativeDatabase.createInBackground(file)
        : NativeDatabase(file));
    return source ?? await file.readAsBytes();
  } finally {
    await dir.delete(recursive: true);
  }
}
