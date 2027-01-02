import 'package:cashew_selfhosted/database/onlineProjection.dart';
import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/ledgerActions.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:drift/drift.dart' show Value, ApplyInterceptor;
import 'package:flutter_test/flutter_test.dart';

void main() {
  late List<Changes> sent;
  final due = DateTime(2026, 1, 31, 12);

  Future<void> add(Transaction t) async =>
      await database.createOrUpdateTransaction(t);
  Future<Transaction?> get(String pk) => database.tryGetTransactionFromPk(pk);
  Transaction payment(String pk, double amount,
          {String wallet = 'cash',
          String category = 'food',
          String? pair,
          TransactionSpecialType type = TransactionSpecialType.repetitive}) =>
      Transaction(
        transactionPk: pk,
        name: pk,
        amount: amount,
        categoryFk: category,
        walletFk: wallet,
        dateCreated: due,
        income: amount > 0,
        paid: false,
        skipPaid: false,
        type: type,
        periodLength: 1,
        reoccurrence: RepeatUnit.monthly,
        pairedTransactionFk: pair,
        createdAnotherFutureTransaction: false,
      );
  Future<void> addTransfer() async {
    await add(payment('in', 5, wallet: 'usd', category: '0'));
    await add(payment('out', -4, category: '0', pair: 'in'));
  }

  setUp(() async {
    sent = [];
    appStateSettings = {
      'selectedWalletPk': 'main',
      'cachedCurrencyExchange': {'eur': 0.8, 'usd': 1.0},
    };
    final projection = OnlineProjection((changes) async => sent.add(changes));
    database = FinanceDatabase(memoryExecutor().interceptWith(projection));
    addTearDown(database.close);
    await projection.install(database);
    for (final (pk, currency) in [
      ('main', 'eur'),
      ('cash', 'eur'),
      ('usd', 'usd')
    ]) {
      await database.createOrUpdateWallet(TransactionWallet(
          walletPk: pk,
          name: pk,
          dateCreated: DateTime(2026),
          order: 0,
          currency: currency,
          decimals: 2));
    }
    for (final pk in ['0', 'food']) {
      await database.createOrUpdateCategory(TransactionCategory(
          categoryPk: pk,
          name: pk,
          dateCreated: DateTime(2026),
          order: 0,
          income: false));
    }
    sent.clear();
  });

  test('paying from another account converts and plans the next one', () async {
    await add(payment('rent', -80));
    sent.clear();
    await payDue((await get('rent'))!, walletPk: 'usd', on: DateTime(2026, 2, 2));
    final paid = (await get('rent'))!;
    expect((paid.paid, paid.walletFk, paid.amount), (true, 'usd', -100));
    expect(paid.originalDateDue, due);
    final next = (await get('rent::predict::1'))!;
    expect((next.paid, next.walletFk, next.amount), (false, 'cash', -80));
    // 31 January plus a month, as the server and the old app count it.
    expect(next.dateCreated, DateTime(2026, 3, 3, 12));
    expect(sent, hasLength(1), reason: 'one command');
  });

  test('an undone payment returns to its day and never repeats twice',
      () async {
    await add(payment('rent', -80));
    await payDue((await get('rent'))!);
    await undoPayment((await get('rent'))!);
    final back = (await get('rent'))!;
    expect((back.paid, back.dateCreated), (false, due));
    expect(isDue(back), true);
    expect(await get('rent::predict::1'), isNotNull);
    await payDue(back);
    expect(await get('rent::predict::2'), isNull);
    expect(await database.select(database.transactions).get(), hasLength(2));
  });

  test('skipping keeps the day, and the payment can be returned', () async {
    await add(payment('rent', -80));
    await skipDue((await get('rent'))!);
    final skipped = (await get('rent'))!;
    expect((skipped.skipPaid, skipped.paid, skipped.dateCreated),
        (true, false, due));
    expect(await get('rent::predict::1'), isNotNull);
    await returnSkipped(skipped);
    expect(isDue((await get('rent'))!), true);
  });

  test('the last day ends a series', () async {
    await add(payment('rent', -80)
        .copyWith(endDate: Value(DateTime(2026, 2, 15))));
    await payDue((await get('rent'))!);
    expect(await database.select(database.transactions).get(), hasLength(1));
  });

  test('both sides of a repeating transfer are paid, undone and planned',
      () async {
    await addTransfer();
    await payDue((await get('in'))!);
    expect((await get('out'))!.paid, true);
    expect((await get('out::predict::1'))!.pairedTransactionFk,
        'in::predict::1');
    expect((await get('in::predict::1'))!.paid, false);
    await undoPayment((await get('out'))!);
    expect((await get('in'))!.paid, false);
  });

  test('deleting one side deletes both, and both come back with their files',
      () async {
    await addTransfer();
    expect(await setAttachments('out', ['a.jpg', 'b.pdf']), isEmpty);
    expect(await setAttachments('out', ['b.pdf', 'c.png']), ['a.jpg']);
    final sides = [(await get('in'))!, (await get('out'))!];
    sent.clear();
    await deleteWithSides([sides.first]);
    expect(await database.select(database.transactions).get(), isEmpty);
    expect(await database.select(database.attachments).get(), isEmpty);
    expect(
        {for (final c in sent.single) '${c['table']}/${c['id']}'},
        {
          'transactions/in',
          'transactions/out',
          'attachments/out:b.pdf',
          'attachments/out:c.png'
        });
    await restoreDeleted(sides);
    expect((await database.select(database.attachments).get())
            .where((a) => a.transactionFk == 'out')
            .map((a) => a.file),
        unorderedEquals(['b.pdf', 'c.png']));
  });

  Future<Set<String>> archived() async => {
        for (final row in await database.select(database.archivedWallets).get())
          row.walletPk
      };

  test('archiving moves payments to the main account and stops transfers',
      () async {
    await add(payment('rent', -80, wallet: 'usd'));
    await add(payment('old', -1, wallet: 'usd').copyWith(paid: true));
    await addTransfer();
    sent.clear();
    await archiveWallet('usd');
    final rent = (await get('rent'))!;
    expect(rent.walletFk, 'main');
    expect(rent.amount, closeTo(-64, 1e-9));
    expect((await get('old'))!.walletFk, 'usd');
    expect(await get('in'), isNull);
    expect(await get('out'), isNull);
    expect(await archived(), {'usd'});
    expect(sent, hasLength(1));
    await unarchiveWallet('usd');
    expect(await archived(), isEmpty);
    await expectLater(archiveWallet('main'), throwsStateError);
  });

  test('a change says what the row was before the whole command', () async {
    await add(payment('rent', -80));
    sent.clear();
    await database.transaction(() async {
      await add((await get('rent'))!.copyWith(amount: -81));
      await add((await get('rent'))!.copyWith(amount: -82));
      await add(payment('new', -1));
    });
    final changes = {for (final c in sent.single) c['id']: c};
    expect(changes['rent']!['was']['amount'], -80);
    expect(changes['rent']!['row']['amount'], -82);
    expect(changes['new']!.containsKey('was'), true);
    expect(changes['new']!['was'], isNull);
    sent.clear();
    await database.deleteTransactions(['new']);
    expect(sent.single.single['was']['amount'], -1);
    sent.clear();
    await database.transaction(() async {
      await add(payment('short', -1));
      await database.deleteTransactions(['short']);
    });
    expect(sent, isEmpty);
  });
}
