import 'dart:io';
import 'dart:typed_data';
import 'package:drift/native.dart';
import 'package:drift/drift.dart';

QueryExecutor memoryExecutor() => NativeDatabase.memory();

Future<Uint8List> portableDatabase(
    Uint8List? source, Future<void> Function(QueryExecutor) use) async {
  // The native SQLite driver needs a file for the portable database image.
  // Never open the live projection or a previous installation's database.
  final dir = await Directory.systemTemp.createTemp('cashew-export-');
  try {
    final file = File('${dir.path}/snapshot.sqlite');
    if (source != null) await file.writeAsBytes(source);
    await use(NativeDatabase(file));
    return source ?? await file.readAsBytes();
  } finally {
    await dir.delete(recursive: true);
  }
}
