import 'package:cashew_selfhosted/database/onlineProjection.dart';
import 'package:cashew_selfhosted/database/platform/shared.dart';
import 'package:cashew_selfhosted/database/tables.dart';
import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
      'writes require acknowledgement, batch is atomic and snapshots never echo',
      () async {
    final sent = <Changes>[];
    bool connected = false;
    final projection = OnlineProjection((changes) async {
      if (!connected) throw StateError('offline');
      sent.add(changes);
    });
    final db =
        FinanceDatabase(memoryExecutor().interceptWith(projection));
    addTearDown(db.close);
    await projection.install(db);
    final wallet = TransactionWallet(
        walletPk: '0',
        name: 'Cash',
        dateCreated: DateTime(2026),
        order: 0,
        decimals: 2);
    await expectLater(db.createOrUpdateWallet(wallet), throwsStateError);
    expect(await db.getAllWallets(), isEmpty);
    connected = true;
    await db.transaction(() async {
      await db.createOrUpdateWallet(wallet);
      await db.transaction(() async {
        await db.createOrUpdateWallet(wallet.copyWith(walletPk: '1'));
      });
    });
    expect(sent.single.length, 2);
    final raw = sent.first.first['row'];
    await projection.replace(
        db,
        {
          for (final key in ledgerTables.keys)
            key: key == 'wallets' ? [raw] : []
        },
        () {},
        () {});
    expect(sent.length, 1);
    expect((await db.getAllWallets()).single.name, 'Cash');
    connected = false;
    await expectLater(db.transaction(() async {
      await db.createOrUpdateWallet(wallet.copyWith(name: 'Changed'));
    }), throwsStateError);
    expect((await db.getAllWallets()).single.name, 'Cash');
    connected = true;
    await db.batch((b) => b.deleteAll(db.wallets));
    expect(sent.last.single['delete'], true);
  });
}
