import 'dart:convert';
import 'dart:io';
import 'package:sqlite3/sqlite3.dart';
import 'package:server/src/database.dart';
import 'package:server/src/ledger/migration.dart';
import 'package:server/src/ledger/store.dart';

void main(List<String> args) {
  if (args.length < 3) {
    stderr.writeln(
        'migrate_ledger DATA_DIR DATASET_ID USER_ID=FILE.sqlite ... [--apply=review.json]');
    exitCode = 64;
    return;
  }
  final applying = args.last.startsWith('--apply=');
  final file = File('${args[0]}/db.sqlite');
  if (!file.existsSync()) throw StateError('Existing server database required');
  final db = sqlite3.open(file.path,
      mode: applying ? OpenMode.readWrite : OpenMode.readOnly);
  try {
    final ledger = Ledger(db, int.parse(args[1]));
    final review = ImportReview(ledger);
    for (final arg in args.skip(2).take(args.length - (applying ? 3 : 2))) {
      final split = arg.indexOf('=');
      final source =
          sqlite3.open(arg.substring(split + 1), mode: OpenMode.readOnly);
      try {
        review.addExport(source, int.parse(arg.substring(0, split)));
      } finally {
        source.dispose();
      }
    }
    if (!applying) {
      stdout.writeln(const JsonEncoder.withIndent('  ').convert(review.report));
      return;
    }
    final approval =
        jsonDecode(File(args.last.substring(8)).readAsStringSync()) as Json;
    if (approval['fingerprint'] != review.fingerprint)
      throw StateError('Inputs changed. Repeat review.');
    final choices = approval['decisions'] as Json;
    review.command(choices);
    db.execute('PRAGMA foreign_keys=ON');
    migrate(db);
    final version = review.apply(choices);
    stdout.writeln(
        jsonEncode({'revision': version, 'balances': ledger.balances()}));
  } finally {
    db.dispose();
  }
}
