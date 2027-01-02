import 'dart:async';
import 'dart:math';

import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/categoryEnvelopes.dart';
import 'package:cashew_selfhosted/struct/currencyFunctions.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/ledgerActions.dart';
import 'package:cashew_selfhosted/struct/perUserViewSettings.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

const nbsp = '\u00a0';

/// The language on screen, for word forms chosen where there is no context.
String uiLanguage = 'en';

/// Everything the household has confirmed, as one value. Screens read it with
/// `Ledger.of(context)` and compute what they show; nothing here writes.
///
/// The whole ledger is already in memory (see docs/server/ledger.md), so one
/// snapshot is cheaper and simpler than a live query per figure, and two
/// figures on one screen can never come from different moments.
class Ledger {
  Ledger({
    required this.now,
    required this.locale,
    required List<TransactionWallet> wallets,
    required List<TransactionCategory> categories,
    required List<Transaction> transactions,
    this.archivedWallets = const {},
    this.archivedCategories = const {},
    this.envelopes = const [],
    this.objectives = const [],
    this.attachments = const {},
  })  : walletsByPk = {for (final w in wallets) w.walletPk: w},
        categoriesByPk = {for (final c in categories) c.categoryPk: c},
        // Newest first. The key settles ties, so equal dates never swap.
        transactions = [...transactions]..sort((a, b) {
            final byDate = b.dateCreated.compareTo(a.dateCreated);
            return byDate != 0
                ? byDate
                : b.transactionPk.compareTo(a.transactionPk);
          }) {
    final order = (appStateSettings['walletOrder'] as List? ?? []).cast<String>();
    int place(TransactionWallet w) {
      if (w.walletPk == _main) return -1;
      final at = order.indexOf(w.walletPk);
      return at < 0 ? order.length + w.order : at;
    }

    final chosen = appStateSettings['selectedWalletPk'] as String? ?? '0';
    final live = [
      for (final w in wallets)
        if (!archivedWallets.contains(w.walletPk)) w
    ]..sort((a, b) => place(a).compareTo(place(b)));
    // Somebody else may have archived or deleted this person's main account.
    _main = live.any((w) => w.walletPk == chosen)
        ? chosen
        : live.firstOrNull?.walletPk ?? chosen;
    final sorted = [...wallets]..sort((a, b) => place(a).compareTo(place(b)));
    allAccounts = sorted;
    accounts = [
      for (final w in sorted)
        if (!archivedWallets.contains(w.walletPk)) w
    ];
    this.categories = [...categories]
      ..sort((a, b) => a.order != b.order
          ? a.order.compareTo(b.order)
          : a.categoryPk.compareTo(b.categoryPk));
  }

  final DateTime now;
  final String locale;
  final Map<String, TransactionWallet> walletsByPk;
  final Map<String, TransactionCategory> categoriesByPk;
  final List<Transaction> transactions;
  final Set<String> archivedWallets;

  /// The first month without an envelope, for each archived category.
  final Map<String, DateTime> archivedCategories;
  final List<CategoryEnvelope> envelopes;
  final List<Objective> objectives;
  final Map<String, List<Attachment>> attachments;

  String? _main;

  /// Every account with the primary one first, and the same without the archive.
  late final List<TransactionWallet> allAccounts, accounts;
  late final List<TransactionCategory> categories;

  static Ledger of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<UiLedger>()!.ledger;

  /// For a tap handler: the current ledger without listening to it.
  static Ledger read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<UiLedger>()!.ledger;

  // --- Accounts and money ------------------------------------------------

  String get mainWalletPk => _main!;
  String get mainCurrency => currencyOf(mainWalletPk);
  String currencyOf(String walletPk) => walletsByPk[walletPk]?.currency ?? 'usd';

  /// The cards on the home page of this person.
  List<TransactionWallet> get homeAccounts => [
        for (final w in accounts)
          if (!isWalletHiddenForCurrentUser(w.walletPk)) w
      ];

  late final Map<String, double> _balances = () {
    final sums = <String, double>{};
    for (final t in transactions) {
      if (t.paid) sums[t.walletFk] = (sums[t.walletFk] ?? 0) + t.amount;
    }
    return sums;
  }();

  double balanceOf(String walletPk) => _tidy(_balances[walletPk] ?? 0);

  double convert(double amount, String from, String to) =>
      from == to ? amount : amount * (amountRatioFromToCurrency(from, to) ?? 1);

  /// A transaction's amount in the primary currency.
  double inMain(Transaction t) =>
      convert(t.amount, currencyOf(t.walletFk), mainCurrency);

  late final double netWorth = _tidy(walletsByPk.values.fold(
      0.0,
      (sum, w) =>
          sum +
          convert(balanceOf(w.walletPk), currencyOf(w.walletPk), mainCurrency)));

  /// Net worth at the end of each of the last [months] months; the last value
  /// is now. Earlier ones use today's rates: old rates are not stored.
  List<(DateTime, double)> netWorthHistory(int months) {
    final result = <(DateTime, double)>[(now, netWorth)];
    var total = netWorth, i = 0;
    final paid = transactions.where((t) => t.paid).toList();
    for (var back = 0; back < months - 1; back++) {
      final start = DateTime(now.year, now.month - back);
      while (i < paid.length && !paid[i].dateCreated.isBefore(start)) {
        total -= inMain(paid[i++]);
      }
      result.add((DateTime(start.year, start.month - 1), _tidy(total)));
    }
    return result.reversed.toList();
  }

  /// Sums of doubles end in noise such as 1e-13. Nobody keeps money that fine.
  static double _tidy(double x) => double.parse(x.toStringAsFixed(10));

  /// How many digits a currency shows: the person's choice, or by its rate.
  int digitsOf(String currency) {
    final own = (appStateSettings['currencyDecimals'] as Map?)?[currency];
    if (own is int) return own;
    final perEuro = amountRatioFromToCurrency('eur', currency) ?? 1;
    if (perEuro >= 20) return 0;
    if (perEuro >= .01) return 2;
    return min(8, 2 - (log(perEuro) / ln10).floor());
  }

  static String symbolOf(String currency) =>
      (currenciesJSON[currency]?['Symbol'] as String?) ?? currency.toUpperCase();

  late final Set<String> _currencies = {
    for (final w in walletsByPk.values) w.currency ?? 'usd'
  };

  /// Two dozen currencies are written "$". Here another account has the same
  /// sign in another currency, so the sign alone is not enough.
  bool _sharesSign(String currency) => _currencies
      .any((c) => c != currency && symbolOf(c) == symbolOf(currency));

  /// A currency on its own: its sign, or its code when the sign is shared.
  String signOf(String currency) =>
      _sharesSign(currency) ? currency.toUpperCase() : symbolOf(currency);

  /// `≈ 920 €`: a sum of another currency in the primary one, at today's rate
  /// like every total. Null when there is nothing to add.
  String? inMainText(double amount, String currency) {
    if (currency == mainCurrency ||
        !hasExchangeRate(currency) ||
        !hasExchangeRate(mainCurrency)) return null;
    final digits = _roughDigits(mainCurrency);
    final sum = double.parse(convert(amount.abs(), currency, mainCurrency)
        .toStringAsFixed(digits));
    return sum == 0 ? null : '≈$nbsp${money(sum, digits: digits)}';
  }

  /// A converted sum is only about right, so its last digit is never worth less
  /// than half a US cent, whatever the currency shows elsewhere.
  int _roughDigits(String currency) {
    final halfCent = convert(.005, 'usd', currency);
    return min(digitsOf(currency), max(0, (-log(halfCent) / ln10).floor()));
  }

  /// `1 863 €`, `−36,40 €`. Digits after the point appear only when needed,
  /// unless the person asked for them always. A shared sign gets the code of
  /// the currency: `5 $ CAD`.
  String money(double amount,
      {String? currency, bool plus = false, int? digits}) {
    final code = currency ?? mainCurrency;
    digits ??= digitsOf(code);
    final value = double.parse(amount.toStringAsFixed(digits));
    final shown =
        value % 1 != 0 || appStateSettings['alwaysShowDecimals'] == true
            ? digits
            : 0;
    var symbol = symbolOf(code);
    final pattern = NumberFormat.currency(
        locale: locale, symbol: symbol, decimalDigits: shown);
    var text = pattern.format(value.abs());
    // "zł5" and "CHF5" need the space that "€5" does not.
    if (text.startsWith(symbol) &&
        RegExp(r'[\p{L}.]$', unicode: true).hasMatch(symbol)) {
      text = '$symbol$nbsp${text.substring(symbol.length).trimLeft()}';
    }
    return '${value < 0 ? '−' : plus && value > 0 ? '+' : ''}'
        '${text.replaceAll(RegExp('[ \u202f]'), nbsp)}'
        '${_sharesSign(code) ? '$nbsp${code.toUpperCase()}' : ''}';
  }

  String moneyOf(Transaction t, {bool plus = true}) =>
      money(t.amount, currency: currencyOf(t.walletFk), plus: plus);

  // --- Names, pictures, dates ---------------------------------------------

  TransactionCategory? categoryOf(Transaction t) => categoriesByPk[t.categoryFk];
  TransactionCategory? subcategoryOf(Transaction t) =>
      categoriesByPk[t.subCategoryFk];

  /// Holds transfers and fixed balances, and is in no total. Absent until the
  /// first of them.
  TransactionCategory? get correctionCategory =>
      categoriesByPk[balanceCorrectionCategoryPk];

  /// What can be chosen in one direction, without the archive. The category of
  /// corrections belongs to neither, see [correctionCategory].
  List<TransactionCategory> mainCategories({required bool income}) => [
        for (final c in categories)
          if (c.mainCategoryPk == null &&
              c.income == income &&
              c.categoryPk != balanceCorrectionCategoryPk &&
              !archivedCategories.containsKey(c.categoryPk))
            c
      ];

  List<TransactionCategory> subcategoriesOf(TransactionCategory main) => [
        for (final c in categories)
          if (c.mainCategoryPk == main.categoryPk &&
              !archivedCategories.containsKey(c.categoryPk))
            c
      ];

  late final Map<String, int> _counts = () {
    final counts = <String, int>{};
    for (final t in transactions) {
      for (final pk in [t.categoryFk, t.subCategoryFk]) {
        if (pk != null) counts[pk] = (counts[pk] ?? 0) + 1;
      }
    }
    return counts;
  }();

  /// How many transactions a category or a subcategory holds, planned ones too.
  int transactionsIn(String categoryPk) => _counts[categoryPk] ?? 0;

  bool isCorrection(Transaction t) =>
      t.categoryFk == balanceCorrectionCategoryPk;

  late final Map<String, Transaction> _byPk = {
    for (final t in transactions) t.transactionPk: t
  };
  late final Map<String, Transaction> _pairs = {
    for (final t in transactions)
      if (t.pairedTransactionFk != null &&
          _byPk[t.pairedTransactionFk] != null) ...{
        t.transactionPk: _byPk[t.pairedTransactionFk]!,
        t.pairedTransactionFk!: t,
      }
  };

  Transaction? transaction(String? pk) => _byPk[pk];

  /// The other half of a transfer, by the stored link only.
  Transaction? pairOf(Transaction t) => _pairs[t.transactionPk];

  /// Money that only changes its account. A side of a transfer that has a
  /// category is spending or income like any other.
  bool isPlainTransfer(Transaction t) => isCorrection(t) && pairOf(t) != null;

  String titleOf(Transaction t) {
    if (t.name.trim().isNotEmpty) return t.name.trim();
    if (isPlainTransfer(t)) return 'transfer'.tr();
    return (subcategoryOf(t) ?? categoryOf(t))?.name ?? '';
  }

  UiTone toneOf(TransactionCategory? category) {
    final main = categoriesByPk[category?.mainCategoryPk] ?? category;
    return UiTone.parse(main?.colour);
  }

  UiTone accountTone(TransactionWallet account) {
    final tone = UiTone.parse(account.colour);
    return account.walletPk == mainWalletPk ? tone.asMain : tone;
  }

  String dayOf(DateTime date) {
    final day = DateTime(date.year, date.month, date.day);
    final days = DateTime.utc(now.year, now.month, now.day)
        .difference(DateTime.utc(day.year, day.month, day.day))
        .inDays;
    if (days == 0) return 'today'.tr();
    if (days == 1) return 'yesterday'.tr();
    return date.year == now.year
        ? DateFormat.MMMMd(locale).format(date)
        : DateFormat.yMMMMd(locale).format(date);
  }

  /// The same inside a phrase: "to today", but still "to January 5".
  String dayInside(DateTime date) {
    final day = dayOf(date);
    return day == 'today'.tr() || day == 'yesterday'.tr()
        ? day.toLowerCase()
        : day;
  }

  String monthName(DateTime month) {
    final name = DateFormat.LLLL(locale).format(month);
    return name.characters.first.toUpperCase() +
        name.characters.skip(1).string;
  }

  /// "January", or "January 2025" in another year.
  String monthTitle(DateTime month) =>
      '${monthName(month)}${month.year == now.year ? '' : ' ${month.year}'}';

  // --- Plans and spending ------------------------------------------------

  late final EnvelopePlan plan = buildEnvelopePlan(
    categories,
    envelopes,
    allWallets: AllWallets(list: allAccounts, indexedByPk: walletsByPk),
    archivedFrom: archivedCategories,
  );

  final Map<DateTime, Map<(String, bool), double>> _months = {};

  Map<(String, bool), double> _month(DateTime month) =>
      _months[envelopePeriodStart(month)] ??= flow(
          envelopePeriodStart(month), DateTime(month.year, month.month + 1));

  /// Paid money per main category and direction (true is income) from [from]
  /// up to, not including, [to], in the primary currency. Transfers without a
  /// category and corrections are neither.
  Map<(String, bool), double> flow(DateTime from, DateTime to) {
    final result = <(String, bool), double>{};
    for (final t in within(from, to)) {
      if (!t.paid || isCorrection(t)) continue;
      final key = (t.categoryFk, t.income);
      result[key] = (result[key] ?? 0) + inMain(t);
    }
    return result;
  }

  /// Spent, or received when the category is income.
  double usedIn(TransactionCategory category, DateTime month) => _tidy(
      (_month(month)[(category.categoryPk, category.income)] ?? 0).abs());

  double totalIn(DateTime month, {required bool income}) =>
      _tidy(_month(month)
          .entries
          .where((e) => e.key.$2 == income)
          .fold(0.0, (sum, e) => sum + e.value)
          .abs());

  /// The envelopes of a month. An archived one shows while it was in use.
  List<TransactionCategory> envelopesIn(DateTime month,
          {required bool income}) =>
      plan.categoriesFor(
        income: income,
        periodStart: month,
        usedCategoryPks: {
          for (final (pk, direction) in _month(month).keys)
            if (direction == income) pk
        },
      );

  /// Transactions from [from] up to, not including, [to]; newest first.
  Iterable<Transaction> within(DateTime from, DateTime to) => transactions
      .skipWhile((t) => !t.dateCreated.isBefore(to))
      .takeWhile((t) => !t.dateCreated.isBefore(from));

  /// What happened: everything except payments still to come, and skipped ones.
  late final List<Transaction> recorded = [
    for (final t in transactions)
      if (!isDue(t) && !t.skipPaid) t
  ];

  /// Scheduled payments, the nearest first.
  late final List<Transaction> due = [
    for (final t in transactions.reversed)
      // One row for a transfer: the side the money leaves.
      if (isDue(t) && !(pairOf(t) != null && t.amount > 0)) t
  ];

  bool isOverdue(Transaction t) =>
      t.dateCreated.isBefore(DateTime(now.year, now.month, now.day));

  // --- Loans ---------------------------------------------------------------

  late final Map<String, Objective> _objectivesByPk = {
    for (final o in objectives) o.objectivePk: o
  };

  /// The loan a transaction belongs to.
  Objective? loanOf(Transaction t) => _objectivesByPk[t.objectiveLoanFk];
  Objective? goal(String? pk) => _objectivesByPk[pk];

  /// What a transaction did to its loan: gave the money, or brought some back.
  String loanWord(Transaction t) {
    final lent =
        loans.where((l) => l.key == t.objectiveLoanFk).firstOrNull?.lent;
    return (t.income == lent
            ? (t.income ? 'ui-loan-returned' : 'ui-loan-paid')
            : (t.income ? 'ui-borrowed' : 'ui-lent'))
        .tr();
  }

  /// Every loan, in its own currency. Money lent by this household has
  /// [LoanLine.lent].
  late final List<LoanLine> loans = () {
    final sums = <String, (double, double)>{};
    for (final t in transactions) {
      final loan = loanOf(t);
      if (!t.paid || loan == null) continue;
      final sum =
          convert(t.amount, currencyOf(t.walletFk), currencyOf(loan.walletFk));
      final (plus, minus) = sums[loan.objectivePk] ?? (0.0, 0.0);
      sums[loan.objectivePk] =
          sum > 0 ? (plus + sum, minus) : (plus, minus - sum);
    }
    return [
      for (final o in objectives)
        if (o.type == ObjectiveType.loan)
          () {
            final currency = currencyOf(o.walletFk);
            final (plus, minus) = sums[o.objectivePk] ?? (0.0, 0.0);
            final (given, back) = o.income ? (minus, plus) : (plus, minus);
            final left = _tidy(o.amount + given - back);
            final rounded =
                double.parse(left.toStringAsFixed(digitsOf(currency)));
            // More came back than was given. A loan without a fixed sum is now
            // the other way round; a fixed one is simply repaid.
            final turned = rounded < 0 && o.amount == 0;
            final open = turned ? -left : max(0.0, left);
            return LoanLine(
              loan: o,
              currency: currency,
              lent: turned ? !o.income : o.income,
              left: open,
              leftInMain: convert(open, currency, mainCurrency),
              total: _tidy(turned ? back : o.amount + given),
              closed: o.archived ||
                  sums.containsKey(o.objectivePk) && rounded <= 0 && !turned,
            );
          }(),
      for (final t in transactions)
        if (t.type == TransactionSpecialType.credit ||
            t.type == TransactionSpecialType.debt)
          LoanLine(
            single: t,
            currency: currencyOf(t.walletFk),
            lent: t.type == TransactionSpecialType.credit,
            left: t.paid ? t.amount.abs() : 0,
            leftInMain: t.paid ? inMain(t).abs() : 0,
            total: t.amount.abs(),
            closed: !t.paid,
          ),
    ];
  }();

  // --- Goals ---------------------------------------------------------------

  /// Every goal, in its own currency.
  late final List<GoalLine> goals = () {
    final sums = <String, double>{};
    for (final t in transactions) {
      final goal = _objectivesByPk[t.objectiveFk];
      if (!t.paid || goal == null) continue;
      sums[goal.objectivePk] = (sums[goal.objectivePk] ?? 0) +
          convert(t.amount, currencyOf(t.walletFk), currencyOf(goal.walletFk));
    }
    return [
      for (final o in objectives)
        if (o.type == ObjectiveType.goal)
          GoalLine(
            goal: o,
            currency: currencyOf(o.walletFk),
            done: _tidy((sums[o.objectivePk] ?? 0) * (o.income ? 1 : -1)),
          ),
    ];
  }();
}

/// One loan: an objective with its own payments, or a single transaction.
class LoanLine {
  const LoanLine({
    this.loan,
    this.single,
    required this.currency,
    required this.lent,
    required this.left,
    required this.leftInMain,
    required this.total,
    required this.closed,
  });

  final Objective? loan;
  final Transaction? single;
  final String currency;
  final bool lent, closed;
  final double left, leftInMain, total;

  String get key => loan?.objectivePk ?? single!.transactionPk;
  double get back => total - left;

  /// Closed by hand with something still on it.
  bool get forgiven => closed && loan != null && loan!.archived && left > 0;
}

/// A goal: money to put aside, or money to spend on one thing.
class GoalLine {
  const GoalLine(
      {required this.goal, required this.currency, required this.done});

  final Objective goal;
  final String currency;
  final double done;

  double get total => goal.amount.abs();
  double get left => total > done ? total - done : 0;
  double get part => total == 0 ? 0 : (done / total).clamp(0, 1).toDouble();
  bool get reached => total > 0 && left <= 0;
}

class UiLedger extends InheritedWidget {
  const UiLedger({super.key, required this.ledger, required super.child});

  final Ledger ledger;

  @override
  bool updateShouldNotify(UiLedger old) => old.ledger != ledger;
}

/// Keeps [UiLedger] equal to the database, the settings and today's date. It
/// sits above the navigator, so every route sees the same snapshot.
class WatchLedger extends StatefulWidget {
  const WatchLedger({super.key, required this.child});

  final Widget child;

  @override
  State<WatchLedger> createState() => _WatchLedgerState();
}

class _WatchLedgerState extends State<WatchLedger> {
  final _sources = <StreamSubscription>[];
  List<TransactionWallet>? _wallets;
  List<TransactionCategory>? _categories;
  List<Transaction>? _transactions;
  List<CategoryEnvelope>? _envelopes;
  List<Objective>? _objectives;
  List<ArchivedCategory>? _archivedCategories;
  List<ArchivedWallet>? _archivedWallets;
  List<Attachment>? _attachments;
  Ledger? _ledger;
  Timer? _batch;

  @override
  void initState() {
    super.initState();
    void watch<T>(Stream<T> stream, void Function(T) keep) =>
        _sources.add(stream.listen((value) {
          keep(value);
          // One command can touch several tables. Draw it once.
          _batch ??= Timer(Duration.zero, () {
            _batch = null;
            setState(() => _ledger = null);
          });
        }));
    final db = database;
    watch(db.select(db.wallets).watch(), (x) => _wallets = x);
    watch(db.select(db.categories).watch(), (x) => _categories = x);
    watch(db.select(db.transactions).watch(), (x) => _transactions = x);
    watch(db.select(db.categoryEnvelopes).watch(), (x) => _envelopes = x);
    watch(db.select(db.objectives).watch(), (x) => _objectives = x);
    watch(db.select(db.archivedCategories).watch(),
        (x) => _archivedCategories = x);
    watch(db.select(db.archivedWallets).watch(), (x) => _archivedWallets = x);
    watch(db.select(db.attachments).watch(), (x) => _attachments = x);
  }

  @override
  void didUpdateWidget(WatchLedger old) {
    super.didUpdateWidget(old);
    // The app was rebuilt: a setting, a rate or the day has changed.
    _ledger = null;
  }

  @override
  void dispose() {
    _batch?.cancel();
    for (final source in _sources) {
      source.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final locale = context.locale.toString();
    uiLanguage = locale;
    if (_ledger == null || _ledger!.locale != locale) {
      if (_wallets == null ||
          _categories == null ||
          _transactions == null ||
          _envelopes == null ||
          _objectives == null ||
          _archivedCategories == null ||
          _archivedWallets == null ||
          _attachments == null) {
        return const ColoredBox(color: UiColors.base);
      }
      final files = <String, List<Attachment>>{};
      for (final a in _attachments!) {
        (files[a.transactionFk] ??= []).add(a);
      }
      _ledger = Ledger(
        now: DateTime.now(),
        locale: locale,
        wallets: _wallets!,
        categories: _categories!,
        transactions: _transactions!,
        envelopes: _envelopes!,
        objectives: _objectives!,
        archivedCategories: {
          for (final c in _archivedCategories!) c.categoryPk: c.archivedFrom
        },
        archivedWallets: {for (final w in _archivedWallets!) w.walletPk},
        attachments: files,
      );
      // For the parts of the app that read the setting, not the ledger.
      appStateSettings['selectedWalletPk'] = _ledger!.mainWalletPk;
    }
    return UiLedger(ledger: _ledger!, child: widget.child);
  }
}
