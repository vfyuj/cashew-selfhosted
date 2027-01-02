import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/categoryEnvelopes.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/ledgerActions.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/calculator.dart';
import 'package:drift/drift.dart' show Value;
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/foundation.dart';

enum RecordKind { expense, income, transfer }

enum Regularity { once, repeating, subscription }

/// How often something repeats.
@immutable
class Every {
  const Every(this.number, this.unit, [this.end]);

  final int number;
  final BudgetReoccurence unit;
  final DateTime? end;

  /// "Every month", "Every 2 weeks".
  String get label => number == 1
      ? 'ui-every-${unit.name}'.tr()
      : uiCount('ui-every-n-${unit.name}', number);
}

/// Picks the word form for [n]. The translation holds the forms a language
/// has, separated by `|`: one|many, or one|few|many.
String uiCount(String key, int n) {
  final forms = key.tr().split('|');
  final form = switch (forms.length) {
    1 => forms[0],
    2 =>
      Intl.pluralLogic(n, locale: uiLanguage, one: forms[0], other: forms[1]),
    _ => Intl.pluralLogic(n,
        locale: uiLanguage,
        one: forms[0],
        few: forms[1],
        many: forms[2],
        other: forms[2]),
  };
  return form.replaceAll('{}', '$n');
}

/// What the form holds before it is saved, and the rules for turning it into
/// rows. Nothing here draws anything.
class RecordDraft {
  RecordDraft({
    required this.kind,
    required this.walletPk,
    required this.date,
    this.toWalletPk,
  });

  /// Opens a stored transaction; for a transfer both of its sides.
  factory RecordDraft.edit(Ledger ledger, Transaction t) {
    final pair = ledger.pairOf(t);
    final out = pair != null && t.amount > 0 ? pair : t;
    final into = pair == null ? null : (identical(out, t) ? pair : t);
    final draft = RecordDraft(
      kind: pair != null
          ? RecordKind.transfer
          : t.income
              ? RecordKind.income
              : RecordKind.expense,
      walletPk: out.walletFk,
      toWalletPk: into?.walletFk,
      date: out.dateCreated,
    )
      ..original = out
      ..originalPair = into
      ..categoryPk = pair == null ? t.categoryFk : null
      ..subcategoryPk = t.subCategoryFk
      ..title = out.name
      ..regularity = switch (out.type) {
        TransactionSpecialType.repetitive => Regularity.repeating,
        TransactionSpecialType.subscription => Regularity.subscription,
        _ => Regularity.once,
      }
      ..loanPk = out.objectiveLoanFk
      ..goalPk = out.objectiveFk ?? into?.objectiveFk
      ..isLoan = out.objectiveLoanFk != null ||
          out.type == TransactionSpecialType.credit ||
          out.type == TransactionSpecialType.debt
      ..files = [
        for (final side in [out, if (into != null) into])
          for (final a in ledger.attachments[side.transactionPk] ?? const [])
            a.file
      ];
    if (isRepeating(out)) {
      draft.every = Every(out.periodLength ?? 1,
          out.reoccurrence ?? BudgetReoccurence.monthly, out.endDate);
    }
    draft.input = CalculatorInput.of(out.amount.abs(),
        decimals: draft.inputDigits(ledger));
    if (into != null && draft.isExchange(ledger) && out.amount != 0) {
      final received = into.amount.abs();
      if ((draft.sums(ledger).$2 - received).abs() > .011) {
        draft.ownRate = received / out.amount.abs();
      }
    }
    draft._opened = draft._fingerprint;
    return draft;
  }

  RecordKind kind;
  String? categoryPk, subcategoryPk;
  String walletPk;
  String? toWalletPk;
  CalculatorInput input = const CalculatorInput('');
  DateTime date;
  Regularity regularity = Regularity.once;
  Every every = const Every(1, BudgetReoccurence.monthly);

  /// Lent or borrowed money: a loan of its own, or part of [loanPk].
  bool isLoan = false;
  String? loanPk;

  /// The goal this money counts towards.
  String? goalPk;
  String title = '';

  /// Names of files that are already on the server.
  List<String> files = [];

  /// Between currencies: the amount is typed in the account the money goes to.
  bool typedInTarget = false;

  /// What the bank gave for one unit, when it differs from the usual rate.
  double? ownRate;

  Transaction? original, originalPair;
  Object? _opened;

  /// Fixed for the life of the form, so that trying again after a lost answer
  /// writes the same rows and never a second copy.
  final String _key = uuid.v4(), _pairKey = uuid.v4();

  bool get isEdit => original != null;
  bool get isTransfer => kind == RecordKind.transfer;
  bool get isIncome => kind == RecordKind.income;

  List<Object?> get _print => [
        kind,
        categoryPk,
        subcategoryPk,
        walletPk,
        toWalletPk,
        input.text,
        date,
        regularity,
        every.number,
        every.unit,
        every.end,
        isLoan,
        loanPk,
        goalPk,
        title.trim(),
        files.join('\n'),
        typedInTarget,
        ownRate,
      ];
  String get _fingerprint => _print.join('\u0000');

  /// Something would be lost by leaving.
  bool get isChanged =>
      isEdit ? _fingerprint != _opened : input.value(decimals: 8) > 0;

  /// The same transaction again, today.
  void duplicate(DateTime now) {
    original = null;
    originalPair = null;
    date = now;
    regularity = Regularity.once;
    // A receipt belongs to one purchase, and a file to one transaction.
    files = [];
  }

  // --- Money -----------------------------------------------------------------

  bool isExchange(Ledger ledger) =>
      isTransfer &&
      ledger.currencyOf(walletPk) != ledger.currencyOf(toWalletPk ?? walletPk);

  String typedCurrency(Ledger ledger) =>
      ledger.currencyOf(isTransfer && typedInTarget ? toWalletPk! : walletPk);

  /// People may still type cents where the app usually hides them.
  int inputDigits(Ledger ledger) {
    final digits = ledger.digitsOf(typedCurrency(ledger));
    return digits < 2 ? 2 : digits;
  }

  /// Units of the target currency for one unit of the source.
  double usualRate(Ledger ledger) => ledger.convert(1,
      ledger.currencyOf(walletPk), ledger.currencyOf(toWalletPk ?? walletPk));

  /// What leaves the first account and what reaches the second.
  (double, double) sums(Ledger ledger) {
    final typed = input.value(decimals: inputDigits(ledger));
    if (!isExchange(ledger)) return (typed, typed);
    final rate = ownRate ?? usualRate(ledger);
    final other = ledger.currencyOf(typedInTarget ? walletPk : toWalletPk!);
    final digits = ledger.digitsOf(other);
    double round(double x) => double.parse(x
        .toStringAsFixed(ownRate == null ? digits : (digits < 2 ? 2 : digits)));
    return typedInTarget
        ? (round(rate == 0 ? 0 : typed / rate), typed)
        : (typed, round(typed * rate));
  }

  double amount(Ledger ledger) {
    final (out, into) = sums(ledger);
    return typedInTarget ? into : out;
  }

  /// Keeps the typed sum and takes the bank's other sum as it was.
  void setOtherSum(Ledger ledger, double other) {
    final typed = input.value(decimals: inputDigits(ledger));
    if (typed <= 0 || other <= 0) return;
    final usual = usualRate(ledger);
    ownRate = null;
    final (out, into) = sums(ledger);
    if (((typedInTarget ? out : into) - other).abs() < .006) return;
    ownRate = typedInTarget ? typed / other : other / typed;
    if (ownRate == usual) ownRate = null;
  }

  /// Changes the currency the amount is typed in, without changing the amount.
  void typeIn(Ledger ledger, {required bool target}) {
    if (target == typedInTarget) return;
    final (out, into) = sums(ledger);
    typedInTarget = target;
    input =
        CalculatorInput.of(target ? into : out, decimals: inputDigits(ledger));
  }

  /// Another pair of accounts has another rate.
  void setAccounts(Ledger ledger, {String? from, String? to}) {
    typeIn(ledger, target: false);
    ownRate = null;
    final oldFrom = walletPk, oldTo = toWalletPk;
    walletPk = from ?? walletPk;
    toWalletPk = to ?? toWalletPk;
    if (walletPk == toWalletPk) {
      if (from != null) {
        toWalletPk = oldFrom;
      } else {
        walletPk = oldTo!;
      }
    }
  }

  // --- Saving ----------------------------------------------------------------

  bool isFuture(DateTime now) =>
      date.isAfter(DateTime(now.year, now.month, now.day, 23, 59, 59));

  bool canSave(Ledger ledger) {
    final (out, into) = sums(ledger);
    return out > 0 &&
        into > 0 &&
        (isTransfer
            ? toWalletPk != null && toWalletPk != walletPk
            : categoryPk != null);
  }

  /// The rows this form stands for. A transfer has its receiving side first,
  /// because the other one points at it.
  List<Transaction> rows(Ledger ledger) {
    final (out, into) = sums(ledger);
    final (type, paid) = _state(ledger.now);
    final repeats = regularity != Regularity.once;
    Transaction row(String key, Transaction? old,
            {required String wallet,
            required double amount,
            required String category,
            String? subcategory,
            String? pair,
            String? loan,
            String? goal}) =>
        (old ??
                Transaction(
                  transactionPk: key,
                  name: '',
                  amount: 0,
                  note: '',
                  categoryFk: category,
                  walletFk: wallet,
                  dateCreated: date,
                  originalDateDue: date,
                  income: false,
                  paid: paid,
                  skipPaid: false,
                  createdAnotherFutureTransaction: false,
                ))
            .copyWith(
          name: title.trim(),
          amount: amount,
          income: amount > 0,
          walletFk: wallet,
          categoryFk: category,
          subCategoryFk: Value(subcategory),
          dateCreated: date,
          type: Value(type),
          paid: paid,
          periodLength: Value(repeats ? every.number : null),
          reoccurrence: Value(repeats ? every.unit : null),
          endDate: Value(repeats ? every.end : null),
          pairedTransactionFk: Value(pair),
          objectiveLoanFk: Value(loan),
          objectiveFk: Value(goal),
        );
    if (!isTransfer) {
      return [
        row(_keyOf(original, _key), original,
            wallet: walletPk,
            amount: isIncome ? out : -out,
            category: categoryPk!,
            subcategory: subcategoryPk,
            loan: isLoan ? loanPk : null,
            goal: goalPk),
      ];
    }
    final outKey = _keyOf(original, _key),
        intoKey = _keyOf(originalPair, _pairKey);
    // Whichever side held the link keeps it.
    final outPoints = original?.pairedTransactionFk != null || !isEdit;
    // Saving counts what arrives, spending what leaves.
    final saves = ledger.goal(goalPk)?.income ?? true;
    final sides = [
      row(intoKey, originalPair,
          wallet: toWalletPk!,
          amount: into,
          category: balanceCorrectionCategoryPk,
          pair: outPoints ? null : outKey,
          loan: originalPair?.objectiveLoanFk,
          goal: saves ? goalPk : null),
      row(outKey, original,
          wallet: walletPk,
          amount: -out,
          category: balanceCorrectionCategoryPk,
          pair: outPoints ? intoKey : null,
          loan: original?.objectiveLoanFk,
          goal: saves ? null : goalPk),
    ];
    return outPoints ? sides : sides.reversed.toList();
  }

  String _keyOf(Transaction? old, String fresh) => old?.transactionPk ?? fresh;

  /// The type and whether the money has already moved.
  (TransactionSpecialType?, bool) _state(DateTime now) {
    final old = original;
    if (isLoan && loanPk == null && !isTransfer) {
      final type = isIncome
          ? TransactionSpecialType.debt
          : TransactionSpecialType.credit;
      // For such a loan "paid" means that it is still open.
      return (type, old?.type == type ? old!.paid : true);
    }
    final stillDue = old != null && isDue(old);
    final paid = !isFuture(now) && !stillDue;
    return (
      switch (regularity) {
        Regularity.repeating => TransactionSpecialType.repetitive,
        Regularity.subscription => TransactionSpecialType.subscription,
        Regularity.once => paid
            ? old?.type == TransactionSpecialType.upcoming
                ? TransactionSpecialType.upcoming
                : null
            : TransactionSpecialType.upcoming,
      },
      paid,
    );
  }

  /// Whether saving also has to plan the next occurrence: the first one is
  /// being recorded as already paid.
  bool _startsRepeating(List<Transaction> rows) =>
      regularity != Regularity.once &&
      rows.first.paid &&
      (original == null ||
          !isRepeating(original!) ||
          original!.createdAnotherFutureTransaction != true);

  /// Saves everything as one command and returns the keys of what was written.
  Future<Set<String>> save(Ledger ledger) async {
    final rows = this.rows(ledger);
    final startsRepeating = _startsRepeating(rows);
    final dropped = <String>[];
    await database.transaction(() async {
      if (isTransfer) {
        await ensureCorrectionCategory('balance-correction'.tr());
      }
      for (final row in rows) {
        await database.createOrUpdateTransaction(
            startsRepeating ? row.copyWith(paid: false) : row);
      }
      final main = rows.last;
      if (startsRepeating) {
        final stored =
            await database.tryGetTransactionFromPk(main.transactionPk);
        await payDue(stored!, on: date);
      }
      // A transfer keeps its files with the side the money leaves.
      final holder = isTransfer
          ? rows.firstWhere((t) => t.amount < 0).transactionPk
          : main.transactionPk;
      for (final row in rows) {
        dropped.addAll(await setAttachments(
            row.transactionPk, row.transactionPk == holder ? files : const []));
      }
    });
    await deleteUnusedFiles(dropped.toSet().difference(files.toSet()));
    return {for (final row in rows) row.transactionPk};
  }
}
