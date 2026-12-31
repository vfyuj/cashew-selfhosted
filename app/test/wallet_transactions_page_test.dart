import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/pages/walletTransactionsPage.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/defaultPreferences.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/widgets/dateDivider.dart';
import 'package:cashew_selfhosted/widgets/transactionEntry/transactionEntry.dart';
import 'package:cashew_selfhosted/widgets/transactionsAmountBox.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Transaction transaction(int i, {String walletFk = '0', double amount = -1}) =>
      Transaction(
        transactionPk: '$walletFk-$i',
        name: 'Payment $i',
        amount: amount,
        note: '',
        categoryFk: '1',
        walletFk: walletFk,
        dateCreated: DateTime(2026, 1, 1).subtract(Duration(days: i ~/ 2)),
        income: amount > 0,
        paid: true,
        skipPaid: false,
      );

  testWidgets('the balance stays pinned over the list and follows changes',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    sharedPreferences = await SharedPreferences.getInstance();
    appStateSettings = await getDefaultPreferences();
    appStateSettings['selectedWalletPk'] = '0';

    final wallet = TransactionWallet(
        walletPk: '0',
        name: 'Card',
        dateCreated: DateTime(2026),
        order: 0,
        currency: 'usd',
        decimals: 2);
    final other = wallet.copyWith(walletPk: '1', name: 'Other', order: 1);
    database = FinanceDatabase(NativeDatabase.memory());
    await tester.runAsync(() async {
      await database.batch((b) {
        b.insertAll(database.wallets, [wallet, other]);
        b.insert(
            database.categories,
            TransactionCategory(
                categoryPk: '1',
                name: 'Food',
                dateCreated: DateTime(2026),
                order: 0,
                income: false));
        b.insertAll(database.transactions, [
          for (int i = 0; i < 60; i++) transaction(i),
          transaction(0, walletFk: '1', amount: -500),
        ]);
      });
    });

    Future<void> settle() async {
      for (int i = 0; i < 15; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    await tester.pumpWidget(
      Provider<AllWallets>.value(
        value: AllWallets(
            list: [wallet, other], indexedByPk: {'0': wallet, '1': other}),
        child: MaterialApp(
            home: WatchedWalletTransactionsPage(walletPk: wallet.walletPk)),
      ),
    );
    await settle();

    final balance = find.byType(TransactionsAmountBox);
    Finder balanceText(String amount) => find.descendant(
        of: balance, matching: find.textContaining(amount, findRichText: true));
    // Only this account's 60 transactions of -1 are counted.
    expect(balanceText('-60 '), findsOneWidget);
    expect(find.byType(TransactionEntry), findsWidgets);
    // Search is reachable without opening the overflow menu.
    expect(find.byTooltip('search-transactions'), findsOneWidget);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
    await settle();
    expect(find.text('Payment 0', findRichText: true), findsNothing);
    final box = tester.getRect(balance);
    expect(box.top, greaterThanOrEqualTo(56));
    expect(box.bottom, lessThan(300));
    // The current date sticks right below the balance, not underneath it.
    final dates = find.byType(DateDivider);
    expect([
      for (int i = 0; i < dates.evaluate().length; i++)
        tester.getRect(dates.at(i)).top
    ], anyElement(inInclusiveRange(box.bottom, box.bottom + 10)));

    // Adding the missing transaction updates the balance in place.
    await tester.runAsync(() => database
        .into(database.transactions)
        .insert(transaction(60, amount: -40)));
    await settle();
    expect(balanceText('-100 '), findsOneWidget);

    // Unmounting cancels the queries, which Drift finishes on a timer. The
    // database is not closed: close() waits for subscriptions made under the
    // test's fake clock and never returns. It is in memory, so nothing leaks.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });
}
