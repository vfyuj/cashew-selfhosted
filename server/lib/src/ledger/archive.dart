import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'store.dart';

/// The service uses a single isolate. During this synchronous operation no
/// attachment or database write from the HTTP handlers can interleave.
void createArchive(Database db, String dataDir, String destination) {
  if (p.isWithin(p.absolute(dataDir), p.absolute(destination))) {
    throw ArgumentError('Choose a destination outside DATA_DIR');
  }
  final root = Directory(destination);
  if (root.existsSync()) throw StateError('Destination exists');
  root.createSync(recursive: true);
  final file = p.join(destination, 'db.sqlite');
  db.execute('VACUUM INTO ?', [file]);
  final copy = sqlite3.open(file, mode: OpenMode.readOnly);
  try {
    if (copy.select('PRAGMA integrity_check').single.columnAt(0) != 'ok' ||
        copy.select('PRAGMA foreign_key_check').isNotEmpty)
      throw StateError('Invalid database snapshot');
  } finally {
    copy.dispose();
  }
  final files = <String, String>{};
  void record(String relative) {
    files[relative] = sha256
        .convert(File(p.join(destination, relative)).readAsBytesSync())
        .toString();
  }

  record('db.sqlite');
  for (final name in ['attachments', 'backup']) {
    final directory = Directory(p.join(dataDir, name));
    if (!directory.existsSync()) continue;
    for (final item
        in directory.listSync(recursive: true, followLinks: false)) {
      if (item is! File) continue;
      final relative = p.relative(item.path, from: dataDir);
      final target = File(p.join(destination, relative));
      target.parent.createSync(recursive: true);
      item.copySync(target.path);
      record(relative);
    }
  }
  File(p.join(destination, 'manifest.json'))
      .writeAsStringSync(jsonEncode(files), flush: true);
}

/// Restore to an unused directory. Never replace a running installation.
void restoreArchive(String source, String destination) {
  if (Directory(destination).existsSync())
    throw StateError('Destination exists');
  final files =
      jsonDecode(File(p.join(source, 'manifest.json')).readAsStringSync())
          as Json;
  if (!files.containsKey('db.sqlite')) throw StateError('Incomplete archive');
  for (final entry in files.entries) {
    if (p.isAbsolute(entry.key) ||
        !p.isWithin(p.absolute(source), p.absolute(source, entry.key)))
      throw StateError('Invalid archive path');
    final file = File(p.join(source, entry.key));
    if (sha256.convert(file.readAsBytesSync()).toString() != entry.value)
      throw StateError('Invalid archive');
  }
  for (final relative in files.keys) {
    final file = File(p.join(destination, relative));
    file.parent.createSync(recursive: true);
    File(p.join(source, relative)).copySync(file.path);
  }
}

// Apply confirmed financial commands from a newer copy of the same deployment.
// A different branch of history must be reconciled by the operator.
void replayLedger(Database source, Database destination, int id) {
  final target = Ledger(destination, id);
  final base = target.revision;
  if (base == null) throw StateError('Missing baseline');
  atomic(destination, () {
    int last = 0;
    for (final row in source.select(
        'SELECT * FROM ledger_journal WHERE dataset_id=? ORDER BY revision',
        [id])) {
      final version = row['revision'] as int;
      if (version != last + 1) throw StateError('Journal gap');
      last = version;
      if (version <= base) {
        final previous = destination.select(
            'SELECT command,actor FROM ledger_journal WHERE dataset_id=? AND revision=?',
            [id, version]).single;
        if (previous['command'] != row['command'] ||
            previous['actor'] != row['actor'])
          throw StateError('Different history');
      } else {
        if (row['request_id'] == schemaMarker)
          throw StateError('The archive is older than the schema');
        target.applyCommand(row['actor'], jsonDecode(row['command']));
      }
    }
    if (last < base || last != Ledger(source, id).revision)
      throw StateError('Unexpected journal length');
  });
}
