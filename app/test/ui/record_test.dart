import 'package:cashew_selfhosted/database/onlineProjection.dart';
import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/ledgerActions.dart';
import 'package:cashew_selfhosted/struct/liveSyncClient.dart';
import 'package:cashew_selfhosted/struct/trash.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/calculator.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/menu.dart';
import 'package:cashew_selfhosted/ui/record/draft.dart';
import 'package:cashew_selfhosted/ui/record/record_page.dart';
import 'package:drift/drift.dart' show ApplyInterceptor;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/demo_household.dart';
import 'support/demo_ledger.dart';
import 'support/shots.dart';

void main() {
  setUpAll(loadUiFonts);
  setUp(demoSettings);

  group('the draft', () {
    late List<Changes> sent;
    late DemoHousehold demo;

    setUp(() async {
      demo = DemoHousehold();
      sent = [];
      final projection = OnlineProjection((changes) async => sent.add(changes));
      database = FinanceDatabase(memoryExecutor().interceptWith(projection));
      addTearDown(database.close);
      await demo.writeTo(database);
      await projection.install(database);
    });

    Future<Ledger> ledger() async => Ledger(
          now: demoNow,
          locale: 'en',
          wallets: await database.select(database.wallets).get(),
          categories: await database.select(database.categories).get(),
          transactions: await database.select(database.transactions).get(),
          objectives: await database.select(database.objectives).get(),
          attachments: {
            for (final a in await database.select(database.attachments).get())
              a.transactionFk: [a]
          },
        );
    RecordDraft draft(RecordKind kind, String sum, {String? to}) =>
        RecordDraft(kind: kind, walletPk: '0', toWalletPk: to, date: demoNow)
          ..categoryPk = kind == RecordKind.transfer
              ? null
              : kind == RecordKind.income
                  ? 'i0'
                  : 'e1'
          ..input = CalculatorInput(sum);

    test('an expense is one command, and saving it twice adds no copy',
        () async {
      final before = await ledger();
      final form = draft(RecordKind.expense, '12,5+3')
        ..subcategoryPk = 'e1s1'
        ..title = '  Coffee — with Ben '
        ..files = ['2027-01-18-094100-receipt.jpg'];
      await form.save(before);
      expect(sent, hasLength(1));
      await form.save(await ledger());
      final after = await ledger();
      expect(after.transactions.length, before.transactions.length + 1);
      final row = after.transactions.firstWhere((t) => t.amount == -15.5);
      expect((row.name, row.amount, row.income, row.paid, row.type),
          ('Coffee — with Ben', -15.5, false, true, null));
      expect((row.categoryFk, row.subCategoryFk), ('e1', 'e1s1'));
      expect(after.attachments[row.transactionPk]!.single.file,
          '2027-01-18-094100-receipt.jpg');
      expect(after.balanceOf('0'), 1863 - 15.5);
    });

    test('a date ahead makes it upcoming and leaves the balance', () async {
      await (draft(RecordKind.expense, '40')
            ..setDate(DateTime(2027, 1, 30), demoNow))
          .save(await ledger());
      final after = await ledger();
      final row =
          after.transactions.firstWhere((t) => t.amount == -40 && !t.paid);
      expect(row.type, TransactionSpecialType.upcoming);
      expect(after.balanceOf('0'), 1863);
      expect(after.due, contains(row));
    });

    test('a repeating one counts at once and plans the next', () async {
      final form = draft(RecordKind.expense, '9')
        ..setType(TransactionSpecialType.subscription)
        ..every = const Every(2, RepeatUnit.weekly);
      final keys = await form.save(await ledger());
      await form.save(await ledger());
      final after = await ledger();
      final first = after.transaction(keys.single)!;
      final rows = after.transactions
          .where((t) => t.amount == -9 && t.categoryFk == 'e1')
          .toList();
      expect(rows, hasLength(2));
      final next = rows.singleWhere((t) => t != first);
      expect((first.paid, first.dateCreated), (true, demoNow));
      expect((next.paid, next.dateCreated),
          (false, demoNow.add(const Duration(days: 14))));
      expect(after.balanceOf('0'), 1863 - 9);

      // Changing it later plans nothing more.
      await (RecordDraft.edit(after, first)
            ..setType(TransactionSpecialType.repetitive)
            ..title = 'Music')
          .save(after);
      final last = await ledger();
      expect(last.transactions.length, after.transactions.length);
      expect(last.transaction(keys.single)!.paid, true);
    });

    test('a repeating one with a day ahead waits for it', () async {
      final form = draft(RecordKind.expense, '9')
        ..setType(TransactionSpecialType.repetitive)
        ..setDate(DateTime(2027, 1, 30), demoNow);
      final keys = await form.save(await ledger());
      final after = await ledger();
      expect(after.transaction(keys.single)!.paid, false);
      expect(after.balanceOf('0'), 1863);
      // The type can be chosen after the day just as well.
      final other = draft(RecordKind.expense, '9')
        ..setDate(DateTime(2027, 1, 30), demoNow)
        ..setType(TransactionSpecialType.repetitive);
      expect(other.paid, false);
    });

    test('a stored one that starts to repeat keeps its state', () async {
      final now = await ledger();
      await (RecordDraft.edit(now, now.transaction('t2')!)
            ..setType(TransactionSpecialType.repetitive))
          .save(now);
      final after = await ledger();
      expect(after.transaction('t2')!.paid, true);
      expect(after.transactions.length, now.transactions.length + 1);
      final due = draft(RecordKind.expense, '9')
        ..setType(TransactionSpecialType.upcoming);
      final key = (await due.save(after)).single;
      final planned = await ledger();
      final edit = RecordDraft.edit(planned, planned.transaction(key)!)
        ..setType(TransactionSpecialType.repetitive);
      expect(edit.paid, false);
    });

    test('a repeating transfer plans both sides', () async {
      final before = await ledger();
      await (draft(RecordKind.transfer, '10', to: '1')
            ..setType(TransactionSpecialType.repetitive))
          .save(before);
      final after = await ledger();
      expect(after.transactions.length, before.transactions.length + 4);
      expect(after.balanceOf('0'), 1853);
      final next = after.due.singleWhere((t) => t.amount.abs() == 10);
      final other = after.pairOf(next)!;
      expect((other.amount, other.paid, other.dateCreated.day),
          (-next.amount, false, next.dateCreated.day));
    });

    test('a day ahead plans a transaction, and a day back undoes it', () {
      final form = draft(RecordKind.expense, '9')
        ..setDate(DateTime(2027, 1, 30), demoNow);
      expect((form.type, form.paid), (TransactionSpecialType.upcoming, false));
      form.setDate(demoNow, demoNow);
      expect((form.type, form.paid), (null, true));
      form
        ..setType(TransactionSpecialType.upcoming)
        ..setDate(demoNow, demoNow);
      expect(form.type, TransactionSpecialType.upcoming,
          reason: 'chosen by hand');
    });

    test('a category brings its direction until that is chosen', () async {
      final now = await ledger();
      final cafe = now.categoriesByPk['e1']!, pay = now.categoriesByPk['i0']!;
      final form = draft(RecordKind.expense, '9')
        ..setCategory(pay, null, income: true);
      expect(form.isIncome, true);
      form
        ..setIncome(false)
        ..setCategory(pay, null, income: true);
      expect((form.isIncome, form.categoryPk), (false, 'i0'));

      form
        ..setType(TransactionSpecialType.debt)
        ..setCategory(cafe, null, income: false);
      expect(form.isIncome, true, reason: 'borrowed money comes in');
      form.setIncome(false);
      expect(form.type, TransactionSpecialType.credit);
    });

    test('every kind opens in one form and can change its category', () async {
      final keys = <String>{};
      final now = await ledger();
      for (final type in <TransactionSpecialType?>[
        null,
        ...TransactionSpecialType.values
      ]) {
        keys.addAll(
            await (draft(RecordKind.expense, '7')..setType(type)).save(now));
      }
      keys.addAll(
          await (draft(RecordKind.expense, '7')..setLoan(pk: 'l2')).save(now));
      keys.addAll(await draft(RecordKind.transfer, '7', to: '1').save(now));
      await correctBalance('0', -12, categoryName: 'Correction', key: 'fix');
      keys.add('fix');
      for (final key in keys) {
        final before = await ledger();
        final was = before.transaction(key)!;
        final form = RecordDraft.edit(before, was);
        expect((form.isTransfer, form.isChanged), (false, false));
        form.setCategory(before.categoriesByPk['i0']!, null, income: true);
        await form.save(before);
        final row = (await ledger()).transaction(key)!;
        expect(row.categoryFk, 'i0', reason: key);
        expect((row.type, row.objectiveLoanFk, row.pairedTransactionFk),
            (was.type, was.objectiveLoanFk, was.pairedTransactionFk));
        expect(row.amount.abs(), was.amount.abs());
      }
    });

    test('a transfer moves money between currencies at either sum', () async {
      final now = await ledger();
      final form = draft(RecordKind.transfer, '100', to: '3');
      expect(form.sums(now).$2, closeTo(110, .001));
      form.setOtherSum(now, 108.37);
      expect(form.sums(now), (100, 108.37));
      form.typeIn(now, target: true);
      expect(form.input.text, '108,37');
      expect(form.sums(now), (100, 108.37));
      await form.save(now);
      final after = await ledger();
      expect(after.balanceOf('0'), 1763);
      expect(after.balanceOf('3'), closeTo(1358.37, .001));
      final side = after.transactions.firstWhere((t) => t.amount == -100);
      expect(after.pairOf(side)!.amount, 108.37);
      expect(after.titleOf(side), 'transfer');

      // Each side opens as the transaction it is.
      for (final t in [side, after.pairOf(side)!]) {
        final again = RecordDraft.edit(after, t);
        expect((again.walletPk, again.isTransfer), (t.walletFk, false));
        expect(again.amount(after), t.amount.abs());
        expect(again.isChanged, false);
      }
      final edit = RecordDraft.edit(after, side)
        ..input = const CalculatorInput('50');
      expect(edit.isChanged, true);
      await edit.save(after, both: true);
      final last = await ledger();
      expect(last.transactions.length, after.transactions.length);
      expect(last.balanceOf('0'), 1813);
      expect(last.transaction(after.pairOf(side)!.transactionPk)!.amount,
          closeTo(55, .001));
    });

    Future<(Transaction, Transaction)> transfer(String sum,
        {String to = '1', double? arrives}) async {
      final now = await ledger();
      final form = draft(RecordKind.transfer, sum, to: to);
      if (arrives != null) form.setOtherSum(now, arrives);
      final keys = await form.save(now);
      final after = await ledger();
      final out = after.transactions
          .firstWhere((t) => keys.contains(t.transactionPk) && t.amount < 0);
      return (out, after.pairOf(out)!);
    }

    test('a fee inside one currency survives opening from either side',
        () async {
      final (out, into) = await transfer('100', arrives: 98);
      expect((out.amount, into.amount), (-100, 98));
      final now = await ledger();
      for (final t in [out, into]) {
        final form = RecordDraft.edit(now, t)..title = 'Same';
        expect(form.amount(now), t.amount.abs(), reason: 'its own sum');
        expect(form.otherChange(now), isNull);
        final row = form.rows(now).single;
        expect((row.amount, row.name), (t.amount, 'Same'));
      }
    });

    test('one side of a transfer changes alone or with the other', () async {
      final (out, into) = await transfer('100');
      var now = await ledger();
      // From the receiving side: a fee, a day later and a title of its own.
      var form = RecordDraft.edit(now, into)
        ..input = const CalculatorInput('97')
        ..setDate(into.dateCreated.subtract(const Duration(days: 1)), demoNow)
        ..title = 'Arrived';
      final (alone, both) = form.otherChange(now)!;
      expect((alone.amount, both.amount), (-100, -97));
      await form.save(now);
      now = await ledger();
      final kept = now.transaction(out.transactionPk)!;
      final changed = now.transaction(into.transactionPk)!;
      expect((kept.amount, kept.name, kept.dateCreated, kept.paid),
          (-100, '', out.dateCreated, true));
      expect(
          (changed.amount, changed.name, changed.paid), (97, 'Arrived', true));
      expect(changed.dateCreated, isNot(out.dateCreated));
      expect(now.pairOf(kept)!.transactionPk, changed.transactionPk);

      // Both: only what was changed is copied.
      form = RecordDraft.edit(now, kept)..input = const CalculatorInput('200');
      expect(form.otherChange(now), isNotNull);
      await form.save(now, both: true);
      now = await ledger();
      final last = now.transaction(into.transactionPk)!;
      expect((last.amount, last.name, last.dateCreated),
          (200, 'Arrived', changed.dateCreated));
    });

    test('nobody is asked about what does not reach the other side', () async {
      final (out, _) = await transfer('100');
      final now = await ledger();
      expect(RecordDraft.edit(now, out).otherChange(now), isNull);
      // The account, the title and the goal belong to one side only.
      final moved = RecordDraft.edit(now, out)
        ..walletPk = '2'
        ..title = 'Mine'
        ..goalPk = 'g0';
      expect(moved.otherChange(now), isNull);
      expect(moved.rows(now), hasLength(1));
      expect(draft(RecordKind.expense, '5').otherChange(now), isNull);
      // Turned around, the money goes the other way on both.
      final turned = RecordDraft.edit(now, out)..setIncome(true);
      expect(turned.otherChange(now), isNull);
      expect([for (final t in turned.rows(now)) t.amount], [-100, 100]);
    });

    test('a category goes to one side of a transfer or to both', () async {
      for (final both in [false, true]) {
        final (out, into) = await transfer('100');
        final now = await ledger();
        final form = RecordDraft.edit(now, out)
          ..setCategory(now.categoriesByPk['e1']!, 'e1s1', income: false);
        expect(form.otherChange(now), isNotNull);
        await form.save(now, both: both);
        final after = await ledger();
        expect(after.transaction(out.transactionPk)!.categoryFk, 'e1');
        expect(after.transaction(into.transactionPk)!.categoryFk,
            both ? 'e1' : '0');
      }
    });

    test('a side of a transfer may count as spending', () async {
      var now = await ledger();
      final month = DateTime(2027, 1);
      double spent(Ledger l) => l.usedIn(l.categoriesByPk['e1']!, month);
      final was = spent(now), all = now.totalIn(month, income: false);
      final form = draft(RecordKind.transfer, '100', to: '1')
        ..categoryPk = 'e1'
        ..subcategoryPk = 'e1s1';
      final keys = await form.save(now);
      now = await ledger();
      final out = now.transactions
          .firstWhere((t) => keys.contains(t.transactionPk) && t.amount < 0);
      final into = now.pairOf(out)!;
      expect((out.categoryFk, out.subCategoryFk, into.categoryFk),
          ('e1', 'e1s1', '0'));
      expect(spent(now), was + 100);
      expect(now.totalIn(month, income: false), all + 100);
      expect(
          (now.isPlainTransfer(out), now.isPlainTransfer(into)), (false, true));

      // A copy is a pair of its own with the same categories.
      await duplicateWithSides([into], demoNow);
      now = await ledger();
      expect(spent(now), was + 200);
      expect(
          now.transactions.where((t) =>
              t.amount == -100 &&
              t.categoryFk == 'e1' &&
              now.pairOf(t)?.amount == 100),
          hasLength(2));

      // And it can be an ordinary transfer again.
      final plain = RecordDraft.edit(now, now.transaction(out.transactionPk)!)
        ..setCategory(now.correctionCategory!, null, income: false);
      await plain.save(now);
      expect(spent(await ledger()), was + 100);
    });

    test('deleting, and a deleted category, know a transfer with a category',
        () async {
      final form = draft(RecordKind.transfer, '100', to: '1')
        ..categoryPk = 'e1';
      final keys = await form.save(await ledger());
      var now = await ledger();
      final balances = (now.balanceOf('0'), now.balanceOf('1'));
      await changeCategoryType('e1', income: true);
      now = await ledger();
      expect((now.balanceOf('1')), balances.$2);
      expect([for (final k in keys) now.transaction(k)!.amount]..sort(),
          [-100, 100]);
      await changeCategoryType('e1', income: false);
      await deleteCategoryWithAll(now.categoriesByPk['e1']!);
      now = await ledger();
      for (final key in keys) {
        expect(now.transaction(key)!.categoryFk, '0');
      }
      await deleteWithSides([now.transaction(keys.first)!]);
      now = await ledger();
      expect(keys.any((k) => now.transaction(k) != null), false);
    });

    test('a planned transfer keeps one day', () async {
      final now = await ledger();
      final keys = await (draft(RecordKind.transfer, '30', to: '1')
            ..setDate(DateTime(2027, 1, 25), demoNow))
          .save(now);
      final planned = await ledger();
      final side = planned.transaction(keys.first)!;
      final form = RecordDraft.edit(planned, side)
        ..setDate(DateTime(2027, 1, 27), demoNow);
      expect(form.otherChange(planned), isNull);
      await form.save(planned);
      final after = await ledger();
      for (final key in keys) {
        final t = after.transaction(key)!;
        expect((t.dateCreated.day, t.paid), (27, false));
      }
    });

    test('one side of a transfer can go, and come back with its link',
        () async {
      for (final outGoes in [true, false]) {
        final (out, into) = await transfer('100');
        final (gone, stays) = outGoes ? (out, into) : (into, out);
        final before = await ledger();
        sent.clear();
        await deleteOneSide(gone);
        expect(sent, hasLength(1));
        var now = await ledger();
        final left = now.transaction(stays.transactionPk)!;
        expect(now.transaction(gone.transactionPk), isNull);
        expect((left.amount, left.pairedTransactionFk), (stays.amount, null));
        expect(now.titleOf(left), now.correctionCategory!.name);
        expect(now.balanceOf(stays.walletFk), before.balanceOf(stays.walletFk));
        expect(now.balanceOf(gone.walletFk),
            before.balanceOf(gone.walletFk) - gone.amount);
        expect(
            deletedTransaction(gone.transactionPk)!.pairedTransactionFk, isNull,
            reason: 'the log brings it back alone');
        await restoreDeleted([into, out]);
        now = await ledger();
        expect(now.pairOf(now.transaction(out.transactionPk)!)!.transactionPk,
            into.transactionPk);
      }
    });

    test('a correction becomes an ordinary transaction', () async {
      await correctBalance('0', -12, categoryName: 'Correction', key: 'fix');
      final before = await ledger();
      final balance = before.balanceOf('0');
      final form = RecordDraft.edit(before, before.transaction('fix')!);
      expect(form.canSave(before), true);
      form
        ..setCategory(before.categoriesByPk['e1']!, null, income: false)
        ..date = DateTime(2027, 1, 10)
        ..title = 'Found it';
      await form.save(before);
      final after = await ledger();
      final row = after.transaction('fix')!;
      expect((row.categoryFk, row.amount, row.name, row.dateCreated),
          ('e1', -12, 'Found it', DateTime(2027, 1, 10)));
      expect(after.isCorrection(row), false);
      expect(after.balanceOf('0'), balance);

      // And back.
      await (RecordDraft.edit(after, row)
            ..setCategory(after.correctionCategory!, null, income: false))
          .save(after);
      final last = await ledger();
      expect(last.isCorrection(last.transaction('fix')!), true);
      expect(last.balanceOf('0'), balance);
    });

    test('a new loan is added with its transaction in one command', () async {
      for (final (kind, lent) in [
        (RecordKind.expense, true),
        (RecordKind.income, false),
      ]) {
        sent.clear();
        final name = 'For $lent';
        final form = draft(kind, '40')..setLoan(name: name);
        await form.save(await ledger());
        expect(sent, hasLength(1));
        await form.save(await ledger());
        final after = await ledger();
        final line = after.loans.singleWhere((l) => l.loan?.name == name);
        expect((line.lent, line.left, line.closed), (lent, 40, false));
        final row = after.transactions
            .singleWhere((t) => t.objectiveLoanFk == line.loan!.objectivePk);
        expect((row.type, row.paid), (null, true));
        final again = RecordDraft.edit(after, row);
        expect((again.inLoan, again.loanPk, again.isSingleLoan),
            (true, line.key, false));
      }
    });

    test('choosing the same account on both sides swaps them', () async {
      final now = await ledger();
      final form = draft(RecordKind.transfer, '5', to: '1');
      form.setAccounts(now, to: '0');
      expect((form.walletPk, form.toWalletPk), ('1', '0'));
      form.setAccounts(now, from: '0');
      expect((form.walletPk, form.toWalletPk), ('0', '1'));
    });

    test('lending is a loan of its own or part of one', () async {
      await (draft(RecordKind.expense, '25')
            ..setType(TransactionSpecialType.credit))
          .save(await ledger());
      await (draft(RecordKind.income, '30')..setLoan(pk: 'l0'))
          .save(await ledger());
      final after = await ledger();
      final own = after.transactions.firstWhere((t) => t.amount == -25);
      expect((own.type, own.paid), (TransactionSpecialType.credit, true));
      expect(after.loans.firstWhere((l) => l.single != null).left, 25);
      expect(
          after.loans.firstWhere((l) => l.loan?.objectivePk == 'l0').left, 150);
    });

    test('changing one keeps what the form does not show', () async {
      final before = await ledger();
      final goal = before.transactions.firstWhere((t) => t.objectiveFk == 'g0');
      final form = RecordDraft.edit(before, goal)..title = 'Lens';
      await form.save(before);
      final row = (await ledger()).transaction(goal.transactionPk)!;
      expect((row.name, row.objectiveFk, row.amount, row.walletFk),
          ('Lens', 'g0', goal.amount, goal.walletFk));
    });

    test('a planned payment stays planned when its date has passed', () async {
      final before = await ledger();
      final due = before.due.first;
      await (RecordDraft.edit(before, due)
            ..input = const CalculatorInput('250'))
          .save(before);
      final row = (await ledger()).transaction(due.transactionPk)!;
      expect((row.paid, row.amount, row.type, row.reoccurrence),
          (false, -250, due.type, due.reoccurrence));
    });
  });

  test('word forms', () async {
    // Only the shape: the languages are checked on the screens below.
    expect(const Every(1, RepeatUnit.monthly).label, 'ui-every-monthly');
  });

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  testWidgets('from the category to the card', (tester) async {
    await showWithLedger(tester, const RecordPage());
    expect(tester.getSize(find.byType(UiTile).first).height, 104);
    await shoot(tester, 'Новая');
    await tapText(tester, 'Продукты');
    expect(find.text('Без подкатегории'), findsOneWidget);
    await shoot(tester, 'Подкатегория');
    await tapText(tester, 'Без подкатегории');
    expect(find.byType(UiKeypad), findsOneWidget);
    for (final key in ['1', '2', '+', '3']) {
      await tapText(tester, key);
    }
    expect(find.text('12+3'), findsOneWidget);
    expect(find.text('= 15\u00a0€'), findsOneWidget);
    await shoot(tester, 'Сумма');
    await tapText(tester, 'Готово');
    expect(find.text('15\u00a0€'), findsOneWidget);
    expect(find.text('1\u00a0848\u00a0€'), findsOneWidget);
    await shoot(tester, 'Форма');
    expect(tester.widget<UiChip>(find.widgetWithText(UiChip, 'Сегодня')).empty,
        false);
    for (final tag in ['Обычная', 'Цель', 'Долг', 'Вложение']) {
      expect(
          tester.widget<UiChip>(find.widgetWithText(UiChip, tag)).empty, true,
          reason: tag);
    }

    await tapText(tester, 'Обычная');
    for (final type in [
      'Предстоящая',
      'Подписка',
      'Одолжено',
      'Взято в долг'
    ]) {
      expect(find.text(type), findsOneWidget);
    }
    await tapText(tester, 'Повторяющаяся');
    await tester.tap(find.byIcon(Icons.add_rounded).last);
    await tester.pumpAndSettle();
    expect(find.text('Раз в 2 месяца'), findsWidgets);
    await shoot(tester, 'Тип');
    await tapText(tester, 'Готово');
    await tapText(tester, 'Долг');
    expect(find.text('Велосипед'), findsOneWidget);
    expect(find.text('Ноутбук'), findsNothing, reason: 'repaid');
    await shoot(tester, 'Долг в форме');
    await tapText(tester, 'Новый долг');
    expect(find.text('Эту сумму будут должны тебе.'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'Лена');
    await shoot(tester, 'Новый долг в форме');
    await tapText(tester, 'Готово');
    // Both sheets are closed and the tag says whose loan it is.
    expect(find.text('Велосипед'), findsNothing);
    expect(find.widgetWithText(UiChip, 'Лена'), findsOneWidget);
    await shoot(tester, 'Форма с долгом');
    await tapText(tester, 'Сегодня');
    await shoot(tester, 'Дата');
    await tapText(tester, 'Готово');

    // Back to the categories, and a question before the sum is lost.
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Выбери категорию'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Бросить начатое?'), findsOneWidget);
  });

  testWidgets('a transfer', (tester) async {
    await showWithLedger(tester, const RecordPage());
    await tapText(tester, 'Перевод');
    await shoot(tester, 'Перевод');
    await tapText(tester, 'Наличные');
    await tapText(tester, 'Долларовый');
    await tapText(tester, 'Дальше');
    for (final key in ['5', '0']) {
      await tapText(tester, key);
    }
    expect(find.text('По курсу 1\u00a0€ = 1,1\u00a0\$'), findsOneWidget);
    await shoot(tester, 'Сумма перевода');
    await tapText(tester, 'Готово');
    expect(find.text('Общая карта → Долларовый'), findsOneWidget);
    await shoot(tester, 'Форма перевода');
    await tapText(tester, 'Категория');
    await shoot(tester, 'Категория перевода');
    await tapText(tester, 'Продукты');
    await tapText(tester, 'Без подкатегории');
    expect(tester.widget<UiChip>(find.widgetWithText(UiChip, 'Продукты')).empty,
        false);
    await shoot(tester, 'Перевод с категорией');
    await tapText(tester, 'Продукты');
    await tapText(tester, 'Без категории');
    expect(find.widgetWithText(UiChip, 'Категория'), findsOneWidget);
  });

  testWidgets('the kind is switched in the form and keeps what was typed',
      (tester) async {
    await showWithLedger(tester, const RecordPage());
    await tapText(tester, 'Покупки');
    await tapText(tester, '7');
    await tapText(tester, 'Готово');
    UiSegments kinds() => tester.widget<UiSegments>(find.byType(UiSegments));
    expect(kinds().labels, ['Расход', 'Доход', 'Перевод']);
    expect(kinds().index, 0);
    await shoot(tester, 'Форма с видами');
    await tapText(tester, 'Доход');
    expect(kinds().index, 1);
    expect(find.text('Покупки'), findsOneWidget, reason: 'the category stays');
    await tapText(tester, 'Перевод');
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Покупки'), findsOneWidget, reason: 'back to the form');
    await tapText(tester, 'Перевод');
    await tapText(tester, 'Дальше');
    expect(find.text('Общая карта → Наличные'), findsOneWidget);
    expect(find.text('7\u00a0€'), findsWidgets);
    expect(kinds().index, 2);
    await tapText(tester, 'Расход');
    expect(find.text('Выбери категорию'), findsOneWidget);
    await tapText(tester, 'Здоровье');
    expect(find.text('7\u00a0€'), findsWidgets);
    expect(kinds().index, 0);
  });

  testWidgets('changing a stored one', (tester) async {
    final ledger = demoLedger();
    await showWithLedger(
        tester,
        RecordPage.edit(
            ledger.transactions.firstWhere((t) => t.name == 'Рынок')));
    // The stored expense is not counted twice.
    expect(find.text('93\u00a0€'), findsOneWidget);
    expect(find.text('36,40\u00a0€'), findsOneWidget);
    await shoot(tester, 'Изменить');
    expect(find.byIcon(Icons.more_horiz_rounded), findsNothing);
    expect(find.byIcon(Icons.undo_rounded), findsNothing);
    await tester.tap(find.byIcon(Icons.delete_outline_rounded));
    await tester.pumpAndSettle();
    expect(
        find.textContaining('«Наличные» изменится на 36,40'), findsOneWidget);
  });

  /// The household with one more transfer, or a fixed balance.
  Ledger having(List<Transaction> more) {
    final demo = DemoHousehold(russian: true);
    return Ledger(
      now: demoNow,
      locale: 'ru',
      wallets: demo.wallets,
      categories: demo.categories,
      transactions: [...demo.transactions, ...more],
      objectives: demo.objectives,
    );
  }

  Transaction service(String key, String wallet, double amount,
          {String? pair}) =>
      Transaction(
        transactionPk: key,
        name: '',
        amount: amount,
        categoryFk: '0',
        walletFk: wallet,
        dateCreated: demoNow,
        income: amount > 0,
        paid: true,
        skipPaid: false,
        pairedTransactionFk: pair,
      );

  testWidgets('a transfer asks before it changes the other side',
      (tester) async {
    final into = service('into', '1', 100);
    final ledger = having([into, service('out', '0', -100, pair: 'into')]);
    await showWithLedger(tester, RecordPage.edit(into), ledger: ledger);
    await shoot(tester, 'Изменить перевод');
    await tester.tap(find.byIcon(Icons.delete_outline_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Удалить обе стороны перевода?'), findsOneWidget);
    expect(find.text('Только эту'), findsOneWidget);
    await shoot(tester, 'Удалить перевод');
    await tester.tapAt(const Offset(195, 20));
    await tester.pumpAndSettle();
    expect(find.text('Только эту'), findsNothing);
    await tapText(tester, '100\u00a0€');
    await tester.tap(find.byIcon(Icons.backspace_outlined).evaluate().isEmpty
        ? find.byType(UiKeypad)
        : find.byIcon(Icons.backspace_outlined));
    await tester.pumpAndSettle();
    await tapText(tester, 'Готово');
    await tapText(tester, 'Сохранить');
    expect(find.text('Изменить обе стороны перевода?'), findsOneWidget);
    expect(find.text('Вторая сторона, «Общая карта», тоже изменится'),
        findsOneWidget);
    await shoot(tester, 'Обе стороны перевода');
  });

  testWidgets('turning a transfer around warns about both sides',
      (tester) async {
    final into = service('into', '1', 100);
    final ledger = having([into, service('out', '0', -100, pair: 'into')]);
    await showWithLedger(tester, RecordPage.edit(into), ledger: ledger);
    UiSegments kinds() => tester.widget<UiSegments>(find.byType(UiSegments));
    expect(kinds().labels, ['Расход', 'Доход']);
    await tapText(tester, 'Расход');
    expect(find.text('Изменятся обе транзакции: «Наличные» → «Общая карта».'),
        findsOneWidget);
    await shoot(tester, 'Направление перевода');
    await tester.tapAt(const Offset(195, 20));
    await tester.pumpAndSettle();
    expect(kinds().index, 1, reason: 'nothing changes without a yes');
    await tapText(tester, 'Расход');
    await tapText(tester, 'Изменить обе');
    expect(kinds().index, 0);
    await tapText(tester, 'Доход');
    expect(find.text('Изменить обе'), findsNothing, reason: 'as it was');
    expect(kinds().index, 1);
  });

  testWidgets('a correction opens as a form and takes a category',
      (tester) async {
    final fix = service('fix', '0', -12);
    await showWithLedger(tester, RecordPage.edit(fix), ledger: having([fix]));
    expect(find.text('Исправление баланса'), findsOneWidget);
    expect(find.text('12\u00a0€'), findsOneWidget);
    await shoot(tester, 'Исправление баланса');
    await tapText(tester, 'Исправление баланса');
    expect(find.widgetWithText(UiTile, 'Исправление баланса'), findsOneWidget);
    await tapText(tester, 'Продукты');
    await tapText(tester, 'Без подкатегории');
    expect(find.text('Исправление баланса'), findsNothing);
    expect(find.text('Продукты'), findsOneWidget);
    expect(find.text('12\u00a0€'), findsOneWidget);
  });

  group('when a save does not go through', () {
    Future<void> saveWith(WidgetTester tester, Object failure) async {
      await tester.runAsync(() async {
        final projection = OnlineProjection((_) async => throw failure);
        database = FinanceDatabase(memoryExecutor().interceptWith(projection));
        await DemoHousehold(russian: true).writeTo(database);
        await projection.install(database);
      });
      addTearDown(() => tester.runAsync(database.close));
      final ledger = demoLedger();
      await showWithLedger(tester, RecordPage.edit(ledger.transaction('t2')!),
          ledger: ledger);
      await tester.enterText(find.byType(TextField), 'Ярмарка');
      await tester.pump();
      // The database answers outside the test's own clock.
      await tester.runAsync(() => tester.tap(find.text('Сохранить')));
      await tester.pump();
      expect(find.text('Сохраняю…'), findsOneWidget);
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(find.text('Ярмарка'), findsWidgets, reason: 'nothing is lost');
    }

    testWidgets('no connection', (tester) async {
      await saveWith(tester, WriteNotSent());
      expect(find.text('Нет связи. Форма подождёт.'), findsOneWidget);
      await shoot(tester, 'Связь пропала в форме');
    });

    testWidgets('no answer', (tester) async {
      await saveWith(tester, WriteLost(Future.any([])));
      expect(
          find.text('Ответа нет. Проверяем, записалось ли…'), findsOneWidget);
      await shoot(tester, 'Ответ не пришёл');
    });

    testWidgets('someone was first', (tester) async {
      await saveWith(
          tester,
          WriteConflict([
            {
              'table': 'transactions',
              'id': 't2',
              'row': {
                'amount': -45.5,
                'name': 'Рынок',
                'category_fk': 'e0',
                'wallet_fk': '1',
                'date_created':
                    DateTime(2027, 1, 17, 9).millisecondsSinceEpoch ~/ 1000,
              }
            }
          ]));
      expect(find.text('−45,50\u00a0€'), findsOneWidget);
      expect(find.text('Оставить как сейчас'), findsOneWidget);
      await shoot(tester, 'Сейчас и у тебя');
    });
  });

  for (final (name, size, scale, language) in [
    ('узкий экран', narrow, 1.0, 'ru'),
    ('крупный шрифт', phone, 1.6, 'ru'),
    ('немецкий', narrow, 1.3, 'de'),
  ]) {
    testWidgets('no overflow: $name', (tester) async {
      await showWithLedger(tester, const RecordPage(),
          size: size, textScale: scale, language: language);
      await shoot(tester, 'Новая, $name');
      final ledger = demoLedger(russian: language == 'ru');
      await showWithLedger(tester, RecordPage.edit(ledger.transaction('t2')!),
          size: size, textScale: scale, language: language);
      await shoot(tester, 'Изменить, $name');
      await showWithLedger(tester, const RecordPage(account: '0', to: '3'),
          size: size, textScale: scale, language: language);
      await shoot(tester, 'Сумма перевода, $name');
      expect(tester.takeException(), isNull);
    });
  }
}
