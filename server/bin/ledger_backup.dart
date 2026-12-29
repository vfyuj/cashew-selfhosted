import 'package:server/src/ledger/archive.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

void main(List<String> args) {
  if (args.length == 4 && args.first == 'replay') {
    final source =
        sqlite3.open(p.join(args[1], 'db.sqlite'), mode: OpenMode.readOnly);
    final target =
        sqlite3.open(p.join(args[2], 'db.sqlite'), mode: OpenMode.readWrite);
    try {
      target.execute('PRAGMA foreign_keys=ON');
      replayLedger(source, target, int.parse(args[3]));
    } finally {
      source.dispose();
      target.dispose();
    }
    return;
  }
  if (args.length == 3 && args.first == 'restore') {
    restoreArchive(args[1], args[2]);
    return;
  }
  if (args.length != 3 || args.first != 'backup') {
    throw ArgumentError(
        'ledger_backup backup DATA_DIR NEW_ARCHIVE or ledger_backup restore ARCHIVE NEW_DATA_DIR');
  }
  final db =
      sqlite3.open(p.join(args[1], 'db.sqlite'), mode: OpenMode.readOnly);
  try {
    createArchive(db, args[1], args[2]);
  } finally {
    db.dispose();
  }
}
