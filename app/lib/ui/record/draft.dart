import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/categoryEnvelopes.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/ledgerActions.dart';
import 'package:cashew_selfhosted/struct/loanActions.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/calculator.dart';
import 'package:drift/drift.dart' show Value;
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/foundation.dart';

enum RecordKind { expense, income, transfer }

/// How often something repeats.
@immutable
class Every {
  const Every(this.number, this.unit, [this.end]);

  final int number;
  final RepeatUnit unit;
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
///
/// Every stored transaction opens the same way. What it was for, which way the
/// money went, its account, its type and its loan are separate choices, and
/// none of them makes it another kind of thing. A transfer is two such
/// transactions that point at each other; only a new one is filled in as a pair.
class RecordDraft {
  RecordDraft({
    required this.kind,
    required this.walletPk,
    required this.date,
    this.toWalletPk,
  });

  /// Opens a stored transaction; of a transfer, the side that was tapped.
  factory RecordDraft.edit(Ledger ledger, Transaction t) {
    final pair = ledger.pairOf(t);
    final draft = RecordDraft(
      kind: t.income ? RecordKind.income : RecordKind.expense,
      walletPk: t.walletFk,
      date: t.dateCreated,
    )
      ..original = t
      ..pair = pair
      .._ahead = _isAhead(t.dateCreated, ledger.now)
      ..categoryPk = t.categoryFk
      ..subcategoryPk = t.subCategoryFk
      ..title = t.name
      ..type = t.type
      ..paid = t.paid
      ..loanPk = t.objectiveLoanFk
      ..goalPk = t.objectiveFk
      // Another category must not move the balance where the direction was not
      // taken from the category in the first place.
      ..directionChosen = pair != null ||
          ledger.isCorrection(t) ||
          ledger.categoryOf(t)?.income != t.income
      ..files = [
        for (final a in ledger.attachments[t.transactionPk] ?? const []) a.file
      ];
    if (isRepeating(t)) {
      draft.every = Every(
          t.periodLength ?? 1, t.reoccurrence ?? RepeatUnit.monthly, t.endDate);
    }
    draft.input =
        CalculatorInput.of(t.amount.abs(), decimals: draft.inputDigits(ledger));
    draft
      .._storedInput = draft.input.text
      .._opened = draft._fingerprint;
    return draft;
  }

  RecordKind kind;

  /// Income or expense was chosen by itself, so a category no longer sets it.
  bool directionChosen = false;

  /// For a new transfer it is optional and belongs to the side the money
  /// leaves, which then counts as spending.
  String? categoryPk, subcategoryPk;
  String walletPk;
  String? toWalletPk;
  CalculatorInput input = const CalculatorInput('');
  DateTime date;

  /// Null is an ordinary transaction.
  TransactionSpecialType? type;
  Every every = const Every(1, RepeatUnit.monthly);

  /// Whether the money has moved. For lent and borrowed money: the loan is open.
  bool paid = true;

  /// It became planned only because of its day, and stops with it.
  bool _plannedByDate = false;

  /// The day is after today.
  bool _ahead = false;

  /// The loan with payments this belongs to.
  String? loanPk;

  /// A loan that is added together with this transaction, under this name.
  String? newLoanName;

  /// A loan kept as one transaction gets payments of its own with this one. Its
  /// name as a loan.
  (Transaction, String)? splits;

  /// The goal this money counts towards.
  String? goalPk;
  String title = '';

  /// Names of files that are already on the server.
  List<String> files = [];

  /// Between currencies: the amount is typed in the account the money goes to.
  bool typedInTarget = false;

  /// What the bank gave for one unit, when it differs from the usual rate.
  double? ownRate;

  /// The stored transaction, and the other side when it is part of a transfer.
  Transaction? original, pair;
  Object? _opened;
  String? _storedInput;

  /// Fixed for the life of the form, so that trying again after a lost answer
  /// writes the same rows and never a second copy.
  final String _key = uuid.v4(), _pairKey = uuid.v4(), _loanKey = uuid.v4();

  bool get isEdit => original != null;

  /// A new transfer. A stored one opens as one of its sides.
  bool get isTransfer => kind == RecordKind.transfer;
  bool get isIncome => kind == RecordKind.income;

  /// Lent or borrowed, and this transaction is the whole loan.
  bool get isSingleLoan =>
      type == TransactionSpecialType.credit ||
      type == TransactionSpecialType.debt;
  bool get inLoan => loanPk != null || newLoanName != null;
  bool get repeats =>
      type == TransactionSpecialType.repetitive ||
      type == TransactionSpecialType.subscription;

  /// Money with a day to be paid on. It counts once it is paid.
  bool get isPlanned => repeats || type == TransactionSpecialType.upcoming;

  List<Object?> get _print => [
        kind,
        categoryPk,
        subcategoryPk,
        walletPk,
        toWalletPk,
        input.text,
        date,
        type,
        paid,
        if (repeats) ...[every.number, every.unit, every.end],
        loanPk,
        newLoanName,
        goalPk,
        title.trim(),
        files.join('\n'),
        typedInTarget,
        ownRate,
      ];
  String get _fingerprint => _print.join('\u0000');

  /// Something would be lost by leaving.
  bool get isChanged =>
      _opened != null ? _fingerprint != _opened : input.value(decimals: 8) > 0;

  /// What the form holds now was filled in by the app, so leaving loses nothing.
  void markFilled() => _opened = _fingerprint;

  // --- Choices that touch each other -------------------------------------------

  /// The types that make sense here. What is part of a loan is not a loan of
  /// its own, and neither is money that only changes its account.
  List<TransactionSpecialType?> get types => [
        null,
        TransactionSpecialType.upcoming,
        if (!isTransfer) TransactionSpecialType.subscription,
        TransactionSpecialType.repetitive,
        if (!isTransfer && pair == null && !inLoan) ...[
          TransactionSpecialType.credit,
          TransactionSpecialType.debt,
        ],
      ];

  void setType(TransactionSpecialType? next) {
    type = next;
    _plannedByDate = false;
    if (next == TransactionSpecialType.credit) kind = RecordKind.expense;
    if (next == TransactionSpecialType.debt) kind = RecordKind.income;
    _updatePaid();
  }

  /// The form still has the type the transaction was stored with. A
  /// subscription and a repeating payment are one schedule.
  bool _keepsType(Transaction was) =>
      was.type == type || repeats && isRepeating(was);

  /// The first of a repeating payment counts at once, unless its day is ahead
  /// or it is stored as not paid yet.
  void _updatePaid() {
    final was = original;
    if (was != null && _keepsType(was)) {
      paid = was.paid && !(_ahead && isPlanned);
    } else if (repeats) {
      paid = !_ahead && (was?.paid ?? true);
    } else {
      paid = type != TransactionSpecialType.upcoming;
    }
  }

  /// Money that has not moved yet cannot be in the balance, so a day ahead
  /// makes an ordinary transaction a planned one.
  void setDate(DateTime day, DateTime now) {
    date = day;
    _ahead = _isAhead(day, now);
    if (_ahead && type == null) {
      setType(TransactionSpecialType.upcoming);
      _plannedByDate = true;
    } else if (!_ahead && _plannedByDate) {
      setType(null);
    } else if (isPlanned) {
      _updatePaid();
    }
  }

  static bool _isAhead(DateTime day, DateTime now) =>
      day.isAfter(DateTime(now.year, now.month, now.day, 23, 59, 59));

  void setIncome(bool income, {bool chosen = true}) {
    kind = income ? RecordKind.income : RecordKind.expense;
    directionChosen = chosen;
    // The same loan seen from the other side.
    if (isSingleLoan) {
      setType(
          income ? TransactionSpecialType.debt : TransactionSpecialType.credit);
    }
  }

  /// A category brings its direction along until that was chosen by itself. In
  /// a loan the loan decides which way the money goes. [income] is the list the
  /// category was taken from.
  void setCategory(TransactionCategory category, String? subcategory,
      {required bool income}) {
    if (isTransfer || !directionChosen && !inLoan && !isSingleLoan) {
      setIncome(income, chosen: false);
    }
    categoryPk = category.categoryPk;
    subcategoryPk = subcategory;
  }

  /// A loan with payments or a new one by name; two nulls take it out.
  void setLoan({String? pk, String? name}) {
    loanPk = pk;
    newLoanName = name;
    splits = null;
    if (!inLoan) return;
    // A payment is not a loan of its own, nor part of a goal.
    goalPk = null;
    if (isSingleLoan) setType(null);
  }

  // --- Money -----------------------------------------------------------------

  bool isExchange(Ledger ledger) =>
      isTransfer &&
      ledger.currencyOf(walletPk) != ledger.currencyOf(toWalletPk ?? walletPk);

  String typedCurrency(Ledger ledger) =>
      ledger.currencyOf(isTransfer && typedInTarget ? toWalletPk! : walletPk);

  /// People may still type cents where the app usually hides them.
  int inputDigits(Ledger ledger) => _digits(ledger, typedCurrency(ledger));

  static int _digits(Ledger ledger, String currency) {
    final digits = ledger.digitsOf(currency);
    return digits < 2 ? 2 : digits;
  }

  static double _round(double x, int digits) =>
      double.parse(x.toStringAsFixed(digits));

  /// Units of the target currency for one unit of the source.
  double usualRate(Ledger ledger) => ledger.convert(1,
      ledger.currencyOf(walletPk), ledger.currencyOf(toWalletPk ?? walletPk));

  /// What leaves the first account and what reaches the second. They differ
  /// between currencies, and in one currency when there was a fee.
  (double, double) sums(Ledger ledger) {
    // A stored sum can be finer than the form shows.
    final typed = isEdit && input.text == _storedInput
        ? original!.amount.abs()
        : input.value(decimals: inputDigits(ledger));
    if (!isTransfer || !isExchange(ledger) && ownRate == null) {
      return (typed, typed);
    }
    final rate = ownRate ?? usualRate(ledger);
    final other = ledger.currencyOf(typedInTarget ? walletPk : toWalletPk!);
    final digits =
        ownRate == null ? ledger.digitsOf(other) : _digits(ledger, other);
    return typedInTarget
        ? (_round(rate == 0 ? 0 : typed / rate, digits), typed)
        : (typed, _round(typed * rate, digits));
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

  /// Back to one account: the sum is what left it.
  void leaveTransfer(Ledger ledger) {
    typeIn(ledger, target: false);
    ownRate = null;
  }

  /// The two accounts of a new transfer. Another pair of currencies has another
  /// rate.
  void setAccounts(Ledger ledger, {String? from, String? to}) {
    final oldFrom = walletPk, oldTo = toWalletPk;
    (String, String) currencies() => (
          ledger.currencyOf(walletPk),
          ledger.currencyOf(toWalletPk ?? walletPk)
        );
    final before = currencies();
    final (out, _) = sums(ledger);
    walletPk = from ?? walletPk;
    toWalletPk = to ?? toWalletPk;
    if (walletPk == toWalletPk) {
      if (from != null) {
        toWalletPk = oldFrom;
      } else {
        walletPk = oldTo!;
      }
    }
    if (currencies() == before) return;
    ownRate = null;
    typedInTarget = false;
    input = CalculatorInput.of(out, decimals: inputDigits(ledger));
  }

  // --- Saving ----------------------------------------------------------------

  bool canSave(Ledger ledger) {
    final (out, into) = sums(ledger);
    return out > 0 &&
        into > 0 &&
        (isTransfer
            ? toWalletPk != null && toWalletPk != walletPk
            : categoryPk != null);
  }

  Transaction _row(String key, Transaction? old,
      {required String wallet,
      required double amount,
      required String category,
      String? subcategory,
      String? pair,
      String? loan,
      String? goal}) {
    final row = (old ??
            Transaction(
              transactionPk: key,
              name: '',
              amount: 0,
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
      pairedTransactionFk: Value(pair),
      objectiveLoanFk: Value(loan),
      objectiveFk: Value(goal),
    );
    return _typed(row, was: old);
  }

  /// Gives [row] the type and the period of the form.
  Transaction _typed(Transaction row, {Transaction? was}) => row.copyWith(
        type: Value(type),
        paid: paid,
        periodLength: Value(repeats ? every.number : null),
        reoccurrence: Value(repeats ? every.unit : null),
        endDate: Value(repeats ? every.end : null),
        // With another type it starts over: nothing is skipped or planned yet.
        skipPaid: was != null && _keepsType(was) && was.skipPaid,
        createdAnotherFutureTransaction: Value(was != null &&
            _keepsType(was) &&
            (was.createdAnotherFutureTransaction ?? false)),
      );

  /// The rows this form stands for, the transaction itself last. A new transfer
  /// has its receiving side first, because the other one points at it. Of a
  /// stored one the other side follows when it has to; with [both] it also takes
  /// the changed sum, day and category.
  List<Transaction> rows(Ledger ledger, {bool both = false}) {
    final (out, into) = sums(ledger);
    if (isTransfer) {
      // Saving counts what arrives, spending what leaves.
      final saves = ledger.goal(goalPk)?.income ?? true;
      return [
        _row(_pairKey, null,
            wallet: toWalletPk!,
            amount: into,
            category: balanceCorrectionCategoryPk,
            goal: saves ? goalPk : null),
        _row(_key, null,
            wallet: walletPk,
            amount: -out,
            category: categoryPk ?? balanceCorrectionCategoryPk,
            subcategory: subcategoryPk,
            pair: _pairKey,
            goal: saves ? null : goalPk),
      ];
    }
    final row = _row(original?.transactionPk ?? _key, original,
        wallet: walletPk,
        amount: isIncome ? out : -out,
        category: categoryPk!,
        subcategory: subcategoryPk,
        pair: original?.pairedTransactionFk,
        loan: newLoanName != null ? _loanKey : loanPk,
        goal: goalPk);
    final other = pair == null ? null : _other(ledger, row, both: both);
    return [if (other != null && other != pair) other, row];
  }

  /// The side that is not open. Its account, title, loan and goal are its own.
  Transaction _other(Ledger ledger, Transaction row, {required bool both}) {
    final was = original!, old = pair!;
    var other = old;
    // How a transfer repeats and whether the money has moved is one for both.
    if (row.type != was.type ||
        row.paid != was.paid ||
        row.periodLength != was.periodLength ||
        row.reoccurrence != was.reoccurrence ||
        row.endDate != was.endDate) {
      other = _typed(other, was: old);
    }
    // A planned transfer happens on one day.
    if (row.dateCreated != was.dateCreated && (both || !row.paid)) {
      other = other.copyWith(dateCreated: row.dateCreated);
    }
    if (both && row.amount.abs() != was.amount.abs()) {
      final to = ledger.currencyOf(old.walletFk);
      final sum = _round(
          ledger.convert(row.amount.abs(), ledger.currencyOf(row.walletFk), to),
          _digits(ledger, to));
      other = other.copyWith(amount: old.income ? sum : -sum);
    }
    if (both &&
        (row.categoryFk != was.categoryFk ||
            row.subCategoryFk != was.subCategoryFk)) {
      other = other.copyWith(
          categoryFk: row.categoryFk, subCategoryFk: Value(row.subCategoryFk));
    }
    // What leaves one account reaches the other.
    if (row.income != was.income && row.income == other.income) {
      other = other.copyWith(income: !other.income, amount: -other.amount);
    }
    return other;
  }

  /// The other side of a transfer when only this one is saved and when both
  /// are. Null when there is nothing to ask about.
  (Transaction, Transaction)? otherChange(Ledger ledger) {
    if (pair == null) return null;
    final row = rows(ledger).last;
    final alone = _other(ledger, row, both: false),
        together = _other(ledger, row, both: true);
    return alone == together ? null : (alone, together);
  }

  /// Money that goes out is lent, money that comes in is borrowed. The sum is
  /// this transaction itself.
  Objective _newLoan() => Objective(
        objectivePk: _loanKey,
        type: ObjectiveType.loan,
        name: newLoanName!,
        amount: 0,
        order: 0,
        iconName: 'loan.png',
        dateCreated: date,
        income: !isIncome,
        archived: false,
        walletFk: walletPk,
      );

  /// Saving also plans the next payment: this one is paid already.
  bool get _startsRepeating =>
      repeats && paid && !(isEdit && isRepeating(original!));

  /// Saves everything as one command and returns the keys of what was written.
  Future<Set<String>> save(Ledger ledger, {bool both = false}) async {
    final rows = this.rows(ledger, both: both);
    final dropped = <String>[];
    await database.transaction(() async {
      if (rows.any((t) => t.categoryFk == balanceCorrectionCategoryPk)) {
        await ensureCorrectionCategory('balance-correction'.tr());
      }
      if (splits case (final single, final name)?) {
        await splitSingleLoan(single, name: name);
      }
      if (newLoanName != null) await saveObjective(_newLoan(), isNew: true);
      for (final row in rows) {
        await database.createOrUpdateTransaction(row);
      }
      if (_startsRepeating) await startRepeating(rows.last);
      dropped.addAll(await setAttachments(rows.last.transactionPk, files));
    });
    await deleteUnusedFiles(dropped.toSet().difference(files.toSet()));
    return {for (final row in rows) row.transactionPk};
  }
}
