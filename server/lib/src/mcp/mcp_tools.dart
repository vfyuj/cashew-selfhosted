import 'dart:math';

import 'budget_data.dart';

/// A bad argument or a refused write, reported to the agent as a tool result
/// with `isError: true` so it can read it and try again.
class ToolError implements Exception {
  final String message;
  ToolError(this.message);
}

/// One MCP tool: its advertised definition and its handler.
class McpTool {
  final String name;
  final String description;
  final Map<String, dynamic> inputSchema;
  final bool writes;
  final bool destructive;
  final Object? Function(BudgetData data, Map<String, dynamic> args, String deviceId) run;

  const McpTool(this.name, this.description, this.inputSchema, this.run,
      {this.writes = false, this.destructive = false});

  Map<String, dynamic> toJson() => {
        'name': name,
        'description': description,
        'inputSchema': inputSchema,
        'annotations': {
          'readOnlyHint': !writes,
          if (writes) 'destructiveHint': destructive,
          'openWorldHint': false,
        },
      };
}

/// Told to the agent once, in `initialize` / `server/discover`.
const mcpInstructions = '''
Cashew is a household budgeting app. This server is the household's copy of its data: wallets (accounts), categories, budgets and transactions. Every change you make reaches the household's phones and browsers within seconds.

- Refer to wallets and categories by their pk. Find a pk with list_wallets / list_categories by matching the name the user said, and ask if more than one matches.
- Amounts you pass are positive; "direction" says expense or income. Amounts you read are signed: expenses negative, income positive, in the wallet's currency.
- Dates are ISO 8601. A bare date (2026-12-04) means midnight in the household's time zone.
- Category "0" holds transfers and balance corrections. Never file a transaction there: record money moving between two wallets (paying a card from a bank account, moving cash) with transfer, set a wallet's balance with correct_wallet_balance, and change or remove either with update_transfer / delete_transfer.
- A new wallet starts at 0. After add_wallet, call correct_wallet_balance to give it its real balance. list_wallets shows each wallet's balance.
- Installment purchases (e.g. a card purchase paid in 6 monthly instalments): call add_transaction once per instalment with upcoming=true, one per month on the card's billing day, amount = total / n (the last one absorbs rounding), name like "Laptop (3/6)", all on the card's wallet. Each month then counts in that month's spending and can be edited or skipped on its own.
- Regular income or bills (an allowance every Friday, rent every month): one add_transaction with type "repetitive" or "subscription", reoccurrence and periodLength, dated on the next due date. The app adds the following one when it is paid.
- Envelopes are a monthly plan per main category. set_envelope sets one month; later months carry it forward until a month sets its own.
- You only see what devices have synced. A change made on a phone that is offline appears here once it reconnects.''';

const _directions = ['expense', 'income'];
const _typeNames = ['upcoming', 'subscription', 'repetitive', 'credit', 'debt'];
const _reoccurrenceNames = ['custom', 'daily', 'weekly', 'monthly', 'yearly'];
const _maxAmount = 999999999999.0;
const _nameLimit = 250;
const _noteLimit = 500;

/// `BudgetReoccurence.monthly`, what the app's add-transaction page starts on
/// and saves for every new transaction, and a new budget's period.
final _monthly = _reoccurrenceNames.indexOf('monthly');

/// The repeating `TransactionSpecialType`s add_transaction can create. Credit
/// and debt (loans) stay in the app.
const _repeatingTypes = ['subscription', 'repetitive'];

/// How often a transaction repeats: `BudgetReoccurence` without `custom`,
/// which only budgets use.
const _repeatNames = ['daily', 'weekly', 'monthly', 'yearly'];

/// The longest period `limitBudgetPeriod` in tables.dart lets a budget have.
const _budgetPeriodLimits = {'daily': 1000, 'weekly': 500, 'monthly': 100, 'yearly': 10};

/// `BudgetTransactionFilters.defaultBudgetTransactionFilters`, which a new
/// budget in addBudgetPage.dart starts with.
const _defaultBudgetTransactionFilters = 5;

/// `defaultWalletHomePageWidgetDisplay`: `[WalletSwitcher, WalletList]`.
const _defaultHomePageWidgetDisplay = [0, 1];

/// The category transfers and balance corrections are filed under. Created by
/// the app in pairs with fixed semantics, so nothing here may touch them.
const _correctionCategoryPk = '0';

final _random = Random.secure();

/// A uuid v4, as the app's `uuid.v4()` makes for every new row.
String _uuid() {
  final b = List<int>.generate(16, (_) => _random.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

// ---------------------------------------------------------------------------
// Argument parsing. Every tool validates before it reads or writes anything.
// ---------------------------------------------------------------------------

String? _string(Map<String, dynamic> args, String key, {bool required = false, int? maxLength}) {
  final value = args[key];
  if (value == null) {
    if (required) throw ToolError('"$key" is required');
    return null;
  }
  if (value is! String) throw ToolError('"$key" must be a string');
  final trimmed = value.trim();
  if (required && trimmed.isEmpty) throw ToolError('"$key" must not be empty');
  if (maxLength != null && trimmed.length > maxLength) {
    throw ToolError('"$key" must be at most $maxLength characters');
  }
  return trimmed;
}

bool? _bool(Map<String, dynamic> args, String key) {
  final value = args[key];
  if (value == null) return null;
  if (value is! bool) throw ToolError('"$key" must be true or false');
  return value;
}

double? _number(Map<String, dynamic> args, String key) {
  final value = args[key];
  if (value == null) return null;
  if (value is! num || !value.isFinite) throw ToolError('"$key" must be a number');
  if (value.abs() >= _maxAmount) throw ToolError('"$key" is too large');
  return value.toDouble();
}

double? _amount(Map<String, dynamic> args, String key, {bool allowZero = false}) {
  final value = _number(args, key);
  if (value != null && (value < 0 || (value == 0 && !allowZero))) {
    throw ToolError('"$key" must be ${allowZero ? 'zero or a positive number' : 'a positive number'}');
  }
  return value;
}

int? _int(Map<String, dynamic> args, String key, {required int min, required int max}) {
  final value = args[key];
  if (value == null) return null;
  if (value is! int || value < min || value > max) throw ToolError('"$key" must be a whole number from $min to $max');
  return value;
}

String? _enum(Map<String, dynamic> args, String key, List<String> allowed) {
  final value = _string(args, key);
  if (value != null && !allowed.contains(value)) throw ToolError('"$key" must be one of ${allowed.join(', ')}');
  return value;
}

/// A `YYYY-MM` month as its first day at local midnight.
DateTime? _month(Map<String, dynamic> args, String key) {
  final value = _string(args, key);
  if (value == null) return null;
  final m = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(value);
  final month = m == null ? 0 : int.parse(m[2]!);
  if (month < 1 || month > 12) throw ToolError('"$key" must look like 2026-12');
  return DateTime(int.parse(m![1]!), month);
}

/// A list of pks, each passed to [check]. Empty means "all", which the app
/// stores as null.
List<String>? _pkList(Map<String, dynamic> args, String key, void Function(String pk) check) {
  final value = args[key];
  if (value == null) return null;
  if (value is! List || value.any((v) => v is! String)) throw ToolError('"$key" must be a list of pks');
  final pks = value.cast<String>().toSet().toList()..forEach(check);
  return pks.isEmpty ? null : pks;
}

String? _colour(Map<String, dynamic> args) {
  final colour = _string(args, 'colour');
  if (colour != null && !RegExp(r'^0x[0-9a-f]{8}$').hasMatch(colour)) {
    throw ToolError('"colour" must look like 0xff4caf50 (ARGB hex)');
  }
  return colour;
}

/// An ISO 8601 date or date-time. Without an offset it is the server's local
/// time, which `TZ` sets to the household's zone (DEPLOYMENT.md). Truncated to
/// whole seconds, as a device would store it.
int? _date(Map<String, dynamic> args, String key) {
  final value = _string(args, key);
  if (value == null) return null;
  final parsed = DateTime.tryParse(value);
  if (parsed == null) throw ToolError('"$key" must be an ISO 8601 date such as 2026-12-04 or 2026-12-04T18:30');
  return BudgetData.wholeSeconds(parsed.millisecondsSinceEpoch);
}

/// Epoch milliseconds as ISO 8601 in the server's zone, with its offset, so the
/// agent sees the same wall-clock time the household does.
String? _iso(Object? ms) {
  if (ms is! int) return null;
  final t = DateTime.fromMillisecondsSinceEpoch(ms);
  final offset = t.timeZoneOffset;
  final sign = offset.isNegative ? '-' : '+';
  final minutes = offset.inMinutes.abs();
  final hh = (minutes ~/ 60).toString().padLeft(2, '0');
  final mm = (minutes % 60).toString().padLeft(2, '0');
  return '${t.toIso8601String().split('.').first}$sign$hh:$mm';
}

// ---------------------------------------------------------------------------
// Reading
// ---------------------------------------------------------------------------

Map<String, Map<String, dynamic>> _byPk(List<StoredRow> rows) => {for (final r in rows) r.pk: r.payload!};

List<StoredRow> _sortedByOrder(List<StoredRow> rows) =>
    rows..sort((a, b) => ((a.payload!['order'] as int?) ?? 0).compareTo((b.payload!['order'] as int?) ?? 0));

/// Each wallet's balance: the sum of its paid transactions, transfers and
/// corrections included -- `watchTotalOfWalletNoConversion` in tables.dart.
Map<String, num> _balances(BudgetData data) => {
      for (final r in data.db.select(
        r"SELECT json_extract(payload, '$.walletFk') AS wallet, SUM(json_extract(payload, '$.amount')) AS total "
        'FROM sync_records WHERE dataset_id = ? AND table_name = ? AND deleted = 0 '
        r"AND json_extract(payload, '$.paid') = 1 GROUP BY wallet",
        [data.datasetId, transactionTable],
      ))
        if (r['wallet'] is String) r['wallet'] as String: r['total'] as num,
    };

/// [value] rounded to [wallet]'s decimals, so a sum of doubles reads as money.
double _money(num value, Map<String, dynamic> wallet) =>
    double.parse(value.toStringAsFixed((wallet['decimals'] as int?) ?? 2));

Object? _listWallets(BudgetData data, Map<String, dynamic> args, String _) {
  final balances = _balances(data);
  return {
    'wallets': [
      for (final row in _sortedByOrder(data.live(walletTable)))
        {
          'pk': row.pk,
          'name': row.payload!['name'],
          'currency': row.payload!['currency'],
          'decimals': row.payload!['decimals'],
          'balance': _money(balances[row.pk] ?? 0, row.payload!),
          'source': row.isSeed ? 'default' : 'feed',
        },
    ],
  };
}

Object? _listCategories(BudgetData data, Map<String, dynamic> args, String _) => {
      'categories': [
        for (final row in _sortedByOrder(data.live(categoryTable)))
          {
            'pk': row.pk,
            'name': row.payload!['name'],
            'income': row.payload!['income'],
            'mainCategoryPk': row.payload!['mainCategoryPk'],
            'colour': row.payload!['colour'],
            'iconName': row.payload!['iconName'],
            'source': row.isSeed ? 'default' : 'feed',
            if (row.pk == _correctionCategoryPk)
              'note': 'transfers and balance corrections; write them with transfer / correct_wallet_balance',
          },
      ],
    };

Object? _listBudgets(BudgetData data, Map<String, dynamic> args, String _) {
  final includeArchived = _bool(args, 'includeArchived') ?? false;
  final now = DateTime.now();
  final month = _month(args, 'month') ?? DateTime(now.year, now.month);

  final categories = _byPk(data.live(categoryTable));
  // Same rule as struct/categoryEnvelopes.dart: a month with no row of its own
  // carries forward the nearest earlier month that has one.
  final plan = <String, Map<String, dynamic>>{};
  for (final row in data.live(envelopeTable)) {
    final p = row.payload!;
    final start = p['periodStart'] as int;
    if (start > month.millisecondsSinceEpoch) continue;
    final current = plan[p['categoryFk']];
    if (current == null || (current['periodStart'] as int) < start) plan[p['categoryFk'] as String] = p;
  }

  return {
    'budgets': [
      for (final row in _sortedByOrder(data.live(budgetTable)))
        if (includeArchived || row.payload!['archived'] != true)
          {
            'pk': row.pk,
            'name': row.payload!['name'],
            'amount': row.payload!['amount'],
            'walletPk': row.payload!['walletFk'],
            'income': row.payload!['income'],
            'startDate': _iso(row.payload!['startDate']),
            'endDate': _iso(row.payload!['endDate']),
            'periodLength': row.payload!['periodLength'],
            'reoccurrence': _nameAt(_reoccurrenceNames, row.payload!['reoccurrence']),
            'categoryPks': row.payload!['categoryFks'],
            'walletPks': row.payload!['walletFks'],
            'archived': row.payload!['archived'],
          },
    ],
    'month': '${month.year}-${month.month.toString().padLeft(2, '0')}',
    'envelopes': [
      for (final MapEntry(key: categoryPk, value: p) in plan.entries)
        if (categories.containsKey(categoryPk))
          {
            'categoryPk': categoryPk,
            'categoryName': categories[categoryPk]!['name'],
            'income': categories[categoryPk]!['income'],
            'amount': p['amount'],
            'walletPk': p['walletFk'],
            'setInMonth': _iso(p['periodStart'])!.substring(0, 7),
          },
    ],
  };
}

String? _nameAt(List<String> names, Object? index) =>
    index is int && index >= 0 && index < names.length ? names[index] : null;

/// Transactions in `[from, to)` (either end optional), narrowed in SQL on the
/// indexed fields and in Dart on the rest.
List<Map<String, dynamic>> _transactions(BudgetData data, {int? from, int? to, String? walletPk}) {
  final where = <String>[];
  final args = <Object?>[];
  if (from != null) {
    where.add(r"json_extract(payload, '$.dateCreated') >= ?");
    args.add(from);
  }
  if (to != null) {
    where.add(r"json_extract(payload, '$.dateCreated') < ?");
    args.add(to);
  }
  if (walletPk != null) {
    where.add(r"json_extract(payload, '$.walletFk') = ?");
    args.add(walletPk);
  }
  return [
    for (final row in data.live(transactionTable, where: where.isEmpty ? '1' : where.join(' AND '), args: args))
      row.payload!,
  ];
}

Map<String, dynamic> _transactionOut(
        Map<String, dynamic> t, Map<String, Map<String, dynamic>> categories, Map<String, Map<String, dynamic>> wallets) =>
    {
      'pk': t['transactionPk'],
      'date': _iso(t['dateCreated']),
      'name': t['name'],
      'note': t['note'],
      'amount': t['amount'],
      'currency': wallets[t['walletFk']]?['currency'],
      'direction': t['income'] == true ? 'income' : 'expense',
      'categoryPk': t['categoryFk'],
      'categoryName': categories[t['categoryFk']]?['name'],
      'subCategoryPk': t['subCategoryFk'],
      'subCategoryName': categories[t['subCategoryFk']]?['name'],
      'walletPk': t['walletFk'],
      'walletName': wallets[t['walletFk']]?['name'],
      'paid': t['paid'],
      'type': _nameAt(_typeNames, t['type']),
      if (t['pairedTransactionFk'] != null || t['categoryFk'] == _correctionCategoryPk) 'transfer': true,
    };

Object? _queryTransactions(BudgetData data, Map<String, dynamic> args, String _) {
  final from = _date(args, 'from');
  final to = _date(args, 'to');
  final walletPk = _string(args, 'walletPk');
  final categoryPk = _string(args, 'categoryPk');
  final text = _string(args, 'text')?.toLowerCase();
  final direction = _enum(args, 'direction', _directions);
  final includeUnpaid = _bool(args, 'includeUnpaid') ?? true;
  final limit = _int(args, 'limit', min: 1, max: 500) ?? 100;

  final categories = _byPk(data.live(categoryTable));
  final wallets = _byPk(data.live(walletTable));
  final matches = _transactions(data, from: from, to: to, walletPk: walletPk).where((t) {
    if (categoryPk != null && t['categoryFk'] != categoryPk && t['subCategoryFk'] != categoryPk) return false;
    if (direction != null && (t['income'] == true) != (direction == 'income')) return false;
    if (!includeUnpaid && t['paid'] != true) return false;
    if (text != null &&
        !'${t['name']}'.toLowerCase().contains(text) &&
        !'${t['note']}'.toLowerCase().contains(text)) {
      return false;
    }
    return true;
  }).toList()
    ..sort((a, b) => (b['dateCreated'] as int).compareTo(a['dateCreated'] as int));

  return {
    'total': matches.length,
    'transactions': [for (final t in matches.take(limit)) _transactionOut(t, categories, wallets)],
  };
}

Object? _spendingSummary(BudgetData data, Map<String, dynamic> args, String _) {
  final from = _date(args, 'from');
  final to = _date(args, 'to');
  if (from == null || to == null) throw ToolError('"from" and "to" are required');
  final groupBy = _enum(args, 'groupBy', ['category', 'wallet']) ?? 'category';

  final categories = _byPk(data.live(categoryTable));
  final wallets = _byPk(data.live(walletTable));
  // group -> currency -> totals. Per currency because nothing here converts:
  // the app's rates are per device, and a sum across currencies is meaningless.
  final groups = <String, Map<String, Map<String, num>>>{};
  for (final t in _transactions(data, from: from, to: to)) {
    if (t['paid'] != true || t['categoryFk'] == _correctionCategoryPk || t['pairedTransactionFk'] != null) continue;
    final key = (groupBy == 'category' ? t['categoryFk'] : t['walletFk']) as String;
    final currency = (wallets[t['walletFk']]?['currency'] as String?) ?? 'unknown';
    final totals = groups.putIfAbsent(key, () => {}).putIfAbsent(currency, () => {'expense': 0, 'income': 0, 'count': 0});
    final amount = (t['amount'] as num).abs();
    totals[t['income'] == true ? 'income' : 'expense'] = totals[t['income'] == true ? 'income' : 'expense']! + amount;
    totals['count'] = totals['count']! + 1;
  }
  final names = groupBy == 'category' ? categories : wallets;
  return {
    'from': _iso(from),
    'to': _iso(to),
    'groupBy': groupBy,
    'note': 'paid transactions only; transfers and balance corrections excluded; amounts per currency, unconverted',
    'groups': [
      for (final MapEntry(key: pk, value: byCurrency) in groups.entries)
        {
          'pk': pk,
          'name': names[pk]?['name'],
          'totals': [
            for (final MapEntry(key: currency, value: totals) in byCurrency.entries) {'currency': currency, ...totals},
          ],
        },
    ],
  };
}

// ---------------------------------------------------------------------------
// Writing. Every write is built here as the row the app itself would have
// saved, then goes through BudgetData.write -- the /sync/push code.
// ---------------------------------------------------------------------------

/// A live row or a refusal naming what was missing.
Map<String, dynamic> _require(BudgetData data, String table, String pk, String what) {
  final row = data.find(table, pk);
  if (row == null || !row.isLive) throw ToolError('no $what with pk "$pk"; list them first');
  return row.payload!;
}

/// The (categoryFk, subCategoryFk) a transaction should carry, enforcing the
/// app's invariant that categoryFk names a MAIN category. A transaction that
/// breaks it is deleted locally by `deleteWanderingTransactions` on every
/// device while the feed keeps it. Like `createOrUpdateTransaction`, a
/// subcategory given as the category is swapped into place.
(String, String?) _resolveCategory(BudgetData data, String categoryPk, String? subCategoryPk) {
  if (categoryPk == _correctionCategoryPk || subCategoryPk == _correctionCategoryPk) {
    throw ToolError('category "0" is for transfers and balance corrections; pick another category');
  }
  final category = _require(data, categoryTable, categoryPk, 'category');
  final parent = category['mainCategoryPk'] as String?;
  if (parent != null) {
    if (subCategoryPk != null && subCategoryPk != categoryPk) {
      throw ToolError('"$categoryPk" is a subcategory; pass its main category "$parent" as categoryPk');
    }
    _require(data, categoryTable, parent, 'main category');
    return (parent, categoryPk);
  }
  if (subCategoryPk != null) {
    final sub = _require(data, categoryTable, subCategoryPk, 'subcategory');
    if (sub['mainCategoryPk'] != categoryPk) {
      throw ToolError('"$subCategoryPk" is not a subcategory of "$categoryPk"');
    }
  }
  return (categoryPk, subCategoryPk);
}

/// Pushes the app's default row for a category the household has never used,
/// alongside the transaction that now needs it -- what the app does whenever it
/// files a transaction against a category. Named in English: the server does
/// not know a device's language.
List<Map<String, dynamic>> _seedPushes(BudgetData data, Iterable<String?> categoryPks, int modifiedAt) => [
      for (final pk in categoryPks.whereType<String>().toSet())
        if (data.find(categoryTable, pk) case final row? when row.isSeed)
          BudgetData.upsert(categoryTable, pk, {...row.payload!, 'dateCreated': modifiedAt}, modifiedAt),
    ];

/// The signed amount the app stores: income positive, expense negative.
double _signed(double amount, bool income) => income ? amount : -amount;

Map<String, dynamic> _written(String pk, ({int appliedCount, int conflictCount}) result,
    [Map<String, dynamic> extra = const {}]) {
  if (result.appliedCount == 0 || result.conflictCount > 0) {
    throw ToolError('the change lost to a newer edit from a device; read it again and retry');
  }
  return {'pk': pk, ...extra, 'ok': true};
}

/// A new transaction as the app saves one, in Drift's toJson order. Every
/// field without a parameter is what the app leaves it at for a new row;
/// `dateTimeModified` is stamped by [BudgetData.upsert].
Map<String, dynamic> _newTransaction({
  required String pk,
  String? pairedPk,
  required String name,
  required double amount,
  required String note,
  required String categoryPk,
  String? subCategoryPk,
  required String walletPk,
  required int date,
  required bool income,
  int? periodLength,
  int? reoccurrence,
  int? endDate,
  int? type,
  required bool paid,
  required bool skipPaid,
}) =>
    {
      'transactionPk': pk,
      'pairedTransactionFk': pairedPk,
      'name': name,
      'amount': amount,
      'note': note,
      'categoryFk': categoryPk,
      'subCategoryFk': subCategoryPk,
      'walletFk': walletPk,
      'dateCreated': date,
      'dateTimeModified': null,
      'originalDateDue': null,
      'income': income,
      'periodLength': periodLength,
      'reoccurrence': reoccurrence,
      'endDate': endDate,
      'upcomingTransactionNotification': null,
      'type': type,
      'paid': paid,
      'createdAnotherFutureTransaction': null,
      'skipPaid': skipPaid,
      'methodAdded': null,
      'transactionOwnerEmail': null,
      'transactionOriginalOwnerEmail': null,
      'sharedKey': null,
      'sharedOldKey': null,
      'sharedStatus': null,
      'sharedDateUpdated': null,
      'sharedReferenceBudgetPk': null,
      'objectiveFk': null,
      'objectiveLoanFk': null,
      'budgetFksExclude': null,
    };

Object? _addTransaction(BudgetData data, Map<String, dynamic> args, String deviceId) {
  final name = _string(args, 'name', required: true, maxLength: _nameLimit)!;
  final amount = _amount(args, 'amount');
  if (amount == null) throw ToolError('"amount" is required');
  final direction = _enum(args, 'direction', _directions);
  final walletPk = _string(args, 'walletPk', required: true)!;
  final note = _string(args, 'note', maxLength: _noteLimit) ?? '';
  final upcoming = _bool(args, 'upcoming') ?? false;
  final repeating = _enum(args, 'type', _repeatingTypes);
  final periodLength = _int(args, 'periodLength', min: 1, max: 1000);
  final reoccurrence = _enum(args, 'reoccurrence', _repeatNames);
  final endDate = _date(args, 'endDate');
  if (repeating != null && upcoming) {
    throw ToolError('"upcoming" and "type" do not combine; a repeating transaction is already unpaid until it is due');
  }
  if (repeating == null && (periodLength != null || reoccurrence != null || endDate != null)) {
    throw ToolError('"periodLength", "reoccurrence" and "endDate" need type "subscription" or "repetitive"');
  }
  final date = _date(args, 'date');
  final (categoryPk, subCategoryPk) =
      _resolveCategory(data, _string(args, 'categoryPk', required: true)!, _string(args, 'subCategoryPk'));
  _require(data, walletTable, walletPk, 'wallet');

  final income = direction == null
      ? data.find(categoryTable, categoryPk)!.payload!['income'] == true
      : direction == 'income';
  final now = DateTime.now().millisecondsSinceEpoch;
  final pk = _uuid();
  final modifiedAt = BudgetData.modifiedAtFor(null, now);
  final type = repeating ?? (upcoming ? 'upcoming' : null);
  // Field for field what createTransaction() in addTransactionPage.dart
  // builds for a new transaction.
  final payload = _newTransaction(
    pk: pk,
    name: name,
    amount: _signed(amount, income),
    note: note,
    categoryPk: categoryPk,
    subCategoryPk: subCategoryPk,
    walletPk: walletPk,
    date: date ?? BudgetData.wholeSeconds(now),
    income: income,
    periodLength: periodLength ?? 1,
    reoccurrence: reoccurrence == null ? _monthly : _reoccurrenceNames.indexOf(reoccurrence),
    endDate: endDate,
    type: type == null ? null : _typeNames.indexOf(type),
    // An ordinary transaction is paid; upcoming and repeating ones wait for
    // their date.
    paid: type == null,
    skipPaid: type == null,
  );
  return _written(
    pk,
    data.write(deviceId, [
      ..._seedPushes(data, [categoryPk, subCategoryPk], modifiedAt),
      BudgetData.upsert(transactionTable, pk, payload, modifiedAt),
    ]),
  );
}

/// A transaction an agent may change: live, and not one half of a transfer or
/// a balance correction, which the app creates in pairs.
StoredRow _editableTransaction(BudgetData data, Map<String, dynamic> args) {
  final pk = _string(args, 'pk', required: true)!;
  final row = data.find(transactionTable, pk);
  if (row == null || !row.isLive) throw ToolError('no transaction with pk "$pk"');
  if (row.payload!['pairedTransactionFk'] != null || row.payload!['categoryFk'] == _correctionCategoryPk) {
    throw ToolError('"$pk" is a transfer or balance correction; use update_transfer or delete_transfer');
  }
  return row;
}

Object? _updateTransaction(BudgetData data, Map<String, dynamic> args, String deviceId) {
  final row = _editableTransaction(data, args);
  final t = row.payload!;
  final name = _string(args, 'name', required: args.containsKey('name'), maxLength: _nameLimit);
  final amount = _amount(args, 'amount');
  final direction = _enum(args, 'direction', _directions);
  final walletPk = _string(args, 'walletPk');
  final note = _string(args, 'note', maxLength: _noteLimit);
  final date = _date(args, 'date');
  final paid = _bool(args, 'paid');

  var categoryPk = t['categoryFk'] as String;
  var subCategoryPk = t['subCategoryFk'] as String?;
  if (args.containsKey('categoryPk') || args.containsKey('subCategoryPk')) {
    final newCategory = _string(args, 'categoryPk') ?? categoryPk;
    // A new main category drops the old subcategory unless one is given; an
    // explicit null clears it.
    final newSub = args.containsKey('subCategoryPk')
        ? _string(args, 'subCategoryPk')
        : (newCategory == categoryPk ? subCategoryPk : null);
    (categoryPk, subCategoryPk) = _resolveCategory(data, newCategory, newSub);
  }
  if (walletPk != null) _require(data, walletTable, walletPk, 'wallet');

  // createOrUpdateTransaction pins these: a credit (lent) is always an
  // expense, a debt (borrowed) always income.
  final income = switch (t['type']) {
    3 => false,
    4 => true,
    _ => direction == null ? t['income'] == true : direction == 'income',
  };
  final modifiedAt = BudgetData.modifiedAtFor(row, DateTime.now().millisecondsSinceEpoch);
  final payload = {
    ...t,
    if (name != null) 'name': name,
    'amount': _signed(amount ?? (t['amount'] as num).abs().toDouble(), income),
    'income': income,
    if (note != null) 'note': note,
    'categoryFk': categoryPk,
    'subCategoryFk': subCategoryPk,
    if (walletPk != null) 'walletFk': walletPk,
    if (date != null) 'dateCreated': date,
    if (paid != null) 'paid': paid,
  };
  return _written(
    row.pk,
    data.write(deviceId, [
      ..._seedPushes(data, [categoryPk, subCategoryPk], modifiedAt),
      BudgetData.upsert(transactionTable, row.pk, payload, modifiedAt),
    ]),
  );
}

Object? _deleteTransaction(BudgetData data, Map<String, dynamic> args, String deviceId) {
  final row = _editableTransaction(data, args);
  // The same tombstone the app's deleteTransaction() records: a device deletes
  // its copy unless it has edited it more recently.
  final modifiedAt = BudgetData.modifiedAtFor(row, DateTime.now().millisecondsSinceEpoch);
  return _written(row.pk, data.write(deviceId, [BudgetData.delete(transactionTable, row.pk, modifiedAt)]));
}

Object? _addCategory(BudgetData data, Map<String, dynamic> args, String deviceId) {
  final name = _string(args, 'name', required: true, maxLength: _nameLimit)!;
  final mainCategoryPk = _string(args, 'mainCategoryPk');
  var colour = _colour(args);
  final iconName = _string(args, 'iconName');
  var income = _bool(args, 'income');
  final all = data.live(categoryTable);
  if (mainCategoryPk != null) {
    if (mainCategoryPk == _correctionCategoryPk) throw ToolError('category "0" cannot have subcategories');
    final parent = _require(data, categoryTable, mainCategoryPk, 'category');
    if (parent['mainCategoryPk'] != null) throw ToolError('"$mainCategoryPk" is itself a subcategory');
    // As createOrUpdateCategory does: a subcategory takes its parent's colour,
    // and its direction.
    income = parent['income'] == true;
    colour = parent['colour'] as String?;
  }
  if (income == null) throw ToolError('"income" is required for a main category');

  final now = DateTime.now().millisecondsSinceEpoch;
  final pk = _uuid();
  final modifiedAt = BudgetData.modifiedAtFor(null, now);
  // addCategoryPage.dart: order is the number of siblings, so it goes last.
  final siblings = all.where((r) => r.payload!['mainCategoryPk'] == mainCategoryPk).length;
  final payload = <String, dynamic>{
    'categoryPk': pk,
    'name': name,
    'colour': colour,
    'iconName': iconName,
    'emojiIconName': null,
    'dateCreated': BudgetData.wholeSeconds(now),
    'dateTimeModified': modifiedAt,
    'order': siblings,
    'income': income,
    'methodAdded': null,
    'mainCategoryPk': mainCategoryPk,
  };
  return _written(pk, data.write(deviceId, [BudgetData.upsert(categoryTable, pk, payload, modifiedAt)]));
}

Object? _addWallet(BudgetData data, Map<String, dynamic> args, String deviceId) {
  final name = _string(args, 'name', required: true, maxLength: _nameLimit)!;
  final currency = _string(args, 'currency', required: true)!.toLowerCase();
  // shortcut: shape check only, the app's currency list is not on the server;
  // upgrade if agents start inventing codes.
  if (!RegExp(r'^[a-z0-9]{2,10}$').hasMatch(currency)) throw ToolError('"currency" must be a code such as try or usd');
  final decimals = _int(args, 'decimals', min: 0, max: 10) ?? 2;

  final now = DateTime.now().millisecondsSinceEpoch;
  final pk = _uuid();
  final modifiedAt = BudgetData.modifiedAtFor(null, now);
  final highest = data
      .live(walletTable)
      .map((r) => (r.payload!['order'] as int?) ?? 0)
      .fold<int>(-1, max);
  // addWalletPage.dart's new wallet, in Drift's toJson order.
  final payload = <String, dynamic>{
    'walletPk': pk,
    'name': name,
    'colour': null,
    'iconName': null,
    'dateCreated': BudgetData.wholeSeconds(now),
    'dateTimeModified': modifiedAt,
    'order': highest + 1,
    'currency': currency,
    'currencyFormat': null,
    'decimals': decimals,
    'homePageWidgetDisplay': _defaultHomePageWidgetDisplay,
  };
  return _written(pk, data.write(deviceId, [BudgetData.upsert(walletTable, pk, payload, modifiedAt)]));
}

Object? _updateWallet(BudgetData data, Map<String, dynamic> args, String deviceId) {
  final pk = _string(args, 'pk', required: true)!;
  final row = data.find(walletTable, pk);
  if (row == null || !row.isLive) throw ToolError('no wallet with pk "$pk"');
  if (row.isSeed) {
    throw ToolError('the default wallet has never synced from a device, so its currency is unknown here and '
        'writing it would erase it; edit it once in the app first');
  }
  final name = _string(args, 'name', required: args.containsKey('name'), maxLength: _nameLimit);
  final decimals = _int(args, 'decimals', min: 0, max: 10);
  // addWalletPage.dart re-saves the whole row; only these two change here.
  final payload = {...row.payload!, if (name != null) 'name': name, if (decimals != null) 'decimals': decimals};
  final modifiedAt = BudgetData.modifiedAtFor(row, DateTime.now().millisecondsSinceEpoch);
  return _written(pk, data.write(deviceId, [BudgetData.upsert(walletTable, pk, payload, modifiedAt)]));
}

Object? _updateCategory(BudgetData data, Map<String, dynamic> args, String deviceId) {
  final pk = _string(args, 'pk', required: true)!;
  if (pk == _correctionCategoryPk) throw ToolError('category "0" holds transfers and balance corrections; change it in the app');
  final row = data.find(categoryTable, pk);
  if (row == null || !row.isLive) throw ToolError('no category with pk "$pk"');
  final category = row.payload!;
  final name = _string(args, 'name', required: args.containsKey('name'), maxLength: _nameLimit);
  final colour = _colour(args);
  final iconName = _string(args, 'iconName');
  if (colour != null && category['mainCategoryPk'] != null) {
    throw ToolError('a subcategory takes its main category\'s colour; change "${category['mainCategoryPk']}" instead');
  }

  final now = DateTime.now().millisecondsSinceEpoch;
  final modifiedAt = BudgetData.modifiedAtFor(row, now);
  final payload = {
    ...category,
    // A default never pushed before is stamped like _seedPushes stamps it.
    if (row.isSeed) 'dateCreated': modifiedAt,
    if (name != null) 'name': name,
    if (colour != null) 'colour': colour,
    // Picking an icon in addCategoryPage.dart clears the emoji.
    if (iconName != null) ...{'iconName': iconName, 'emojiIconName': null},
  };
  // createOrUpdateCategory cascades a main category's new colour to its
  // subcategories.
  final subcategories = colour == null || colour == category['colour']
      ? const <StoredRow>[]
      : data.live(categoryTable, where: r"json_extract(payload, '$.mainCategoryPk') = ?", args: [pk]);
  return _written(
    pk,
    data.write(deviceId, [
      BudgetData.upsert(categoryTable, pk, payload, modifiedAt),
      for (final sub in subcategories)
        BudgetData.upsert(categoryTable, sub.pk, {...sub.payload!, 'colour': colour}, BudgetData.modifiedAtFor(sub, now)),
    ]),
  );
}

// ---------------------------------------------------------------------------
// Transfers and balance corrections: category "0" rows, built as
// addWalletPage.dart builds them.
// ---------------------------------------------------------------------------

/// Category "0" as initializeBalanceCorrectionCategory() in addWalletPage.dart
/// creates it the first time a device needs it. The feed has it only once some
/// device has filed a correction, so it travels with the first one made here,
/// named in English like the seeded defaults (DECISION 3).
List<Map<String, dynamic>> _correctionCategoryPush(BudgetData data, int now) {
  final row = data.find(categoryTable, _correctionCategoryPk);
  if (row != null && row.isLive) return const [];
  return [
    BudgetData.upsert(
      categoryTable,
      _correctionCategoryPk,
      {
        'categoryPk': _correctionCategoryPk,
        'name': 'Balance Correction',
        'colour': '0xff607d8b', // Colors.blueGrey
        'iconName': 'charts.png',
        'emojiIconName': null,
        'dateCreated': BudgetData.wholeSeconds(now),
        'dateTimeModified': null,
        'order': data.live(categoryTable).length,
        'income': false,
        'methodAdded': null,
        'mainCategoryPk': null,
      },
      BudgetData.modifiedAtFor(row, now),
    ),
  ];
}

/// createOrUpdateTransaction files a category "0" row at second 30 of its
/// minute when negative and 31 when positive, which keeps a transfer's two
/// sides together and in order. A device applying a pulled row does not, so
/// the row has to arrive that way.
int _correctionTime(int ms, double amount) {
  final t = DateTime.fromMillisecondsSinceEpoch(ms);
  return DateTime(t.year, t.month, t.day, t.hour, t.minute, amount < 0 ? 30 : 31).millisecondsSinceEpoch;
}

/// One category "0" row as createCorrectionTransaction() saves it: signed
/// [amount], paid unless [upcoming], never skipped.
Map<String, dynamic> _correction({
  required String pk,
  String? pairedPk,
  required String name,
  required double amount,
  required String note,
  required String walletPk,
  required int date,
  bool upcoming = false,
}) =>
    _newTransaction(
      pk: pk,
      pairedPk: pairedPk,
      name: name,
      amount: amount,
      note: note,
      categoryPk: _correctionCategoryPk,
      walletPk: walletPk,
      date: _correctionTime(date, amount),
      income: amount > 0,
      type: upcoming ? _typeNames.indexOf('upcoming') : null,
      paid: !upcoming,
      skipPaid: false,
    );

/// The app converts a transfer between currencies with each device's own
/// rates (getAmountRatioWalletTransferTo/From); the server has none.
void _requireSameCurrency(Map<String, dynamic> a, Map<String, dynamic> b) {
  if (a['currency'] == null || b['currency'] == null) {
    throw ToolError('a wallet whose currency is unknown here (the default wallet, until a device syncs it) cannot '
        'take part in a transfer; edit that wallet once in the app first');
  }
  if (a['currency'] != b['currency']) {
    throw ToolError('the wallets have different currencies; record a transfer between them in the app');
  }
}

Object? _correctWalletBalance(BudgetData data, Map<String, dynamic> args, String deviceId) {
  final walletPk = _string(args, 'walletPk', required: true)!;
  final newBalance = _number(args, 'newBalance');
  final difference = _number(args, 'difference');
  if ((newBalance == null) == (difference == null)) throw ToolError('give exactly one of "newBalance" or "difference"');
  final title = _string(args, 'title', maxLength: _nameLimit) ?? '';
  final date = _date(args, 'date');
  final wallet = _require(data, walletTable, walletPk, 'wallet');

  final current = _balances(data)[walletPk] ?? 0;
  final change = _money(difference ?? newBalance! - current, wallet);
  if (change == 0) throw ToolError('the wallet is already at that balance');
  final total = _money(current + change, wallet);
  final currency = (wallet['currency'] as String?)?.toUpperCase();
  final now = DateTime.now().millisecondsSinceEpoch;
  final pk = _uuid();
  // correctWalletBalance(): the difference, noted with the new total.
  final payload = _correction(
    pk: pk,
    name: title,
    amount: change,
    note: 'Updated Total Balance\n${wallet['name']}: '
        '${total.toStringAsFixed((wallet['decimals'] as int?) ?? 2)}${currency == null ? '' : ' $currency'}',
    walletPk: walletPk,
    date: date ?? BudgetData.wholeSeconds(now),
  );
  return _written(
    pk,
    data.write(deviceId, [
      ..._correctionCategoryPush(data, now),
      BudgetData.upsert(transactionTable, pk, payload, BudgetData.modifiedAtFor(null, now)),
    ]),
    {'difference': change, 'balance': total},
  );
}

Object? _transfer(BudgetData data, Map<String, dynamic> args, String deviceId) {
  final fromPk = _string(args, 'fromWalletPk', required: true)!;
  final toPk = _string(args, 'toWalletPk', required: true)!;
  final amount = _amount(args, 'amount');
  if (amount == null) throw ToolError('"amount" is required');
  final date = _date(args, 'date');
  final title = _string(args, 'title', maxLength: _nameLimit);
  final upcoming = _bool(args, 'upcoming') ?? false;
  if (fromPk == toPk) throw ToolError('pick two different wallets');
  final from = _require(data, walletTable, fromPk, 'wallet');
  final to = _require(data, walletTable, toPk, 'wallet');
  _requireSameCurrency(from, to);

  final now = DateTime.now().millisecondsSinceEpoch;
  final at = date ?? BudgetData.wholeSeconds(now);
  final modifiedAt = BudgetData.modifiedAtFor(null, now);
  final note = 'Transferred Balance\n${from['name']} → ${to['name']}';
  final inPk = _uuid();
  final outPk = _uuid();
  // TransferBalancePopup.transferBalance: the receiving side a second later,
  // then the paying side, pointing at it.
  return _written(
    outPk,
    data.write(deviceId, [
      ..._correctionCategoryPush(data, now),
      BudgetData.upsert(
          transactionTable,
          inPk,
          _correction(
              pk: inPk,
              name: title == null || title.isEmpty ? '${to['name']} Transfer In' : title,
              amount: amount,
              note: note,
              walletPk: toPk,
              date: at + 1000,
              upcoming: upcoming),
          modifiedAt),
      BudgetData.upsert(
          transactionTable,
          outPk,
          _correction(
              pk: outPk,
              pairedPk: inPk,
              name: title == null || title.isEmpty ? '${from['name']} Transfer Out' : title,
              amount: -amount,
              note: note,
              walletPk: fromPk,
              date: at,
              upcoming: upcoming),
          modifiedAt),
    ]),
    {'pairedPk': inPk},
  );
}

/// A category "0" or paired row, and its other side if it has one. Found as
/// getCloselyRelatedBalanceCorrectionTransaction in tables.dart finds it: the
/// pairing either way, then -- for transfers older app versions saved unpaired
/// -- a category "0" row of the opposite direction within a second.
(StoredRow, StoredRow?) _transferRows(BudgetData data, Map<String, dynamic> args) {
  final pk = _string(args, 'pk', required: true)!;
  final row = data.find(transactionTable, pk);
  if (row == null || !row.isLive) throw ToolError('no transaction with pk "$pk"');
  final t = row.payload!;
  final pairedPk = t['pairedTransactionFk'] as String?;
  if (pairedPk == null && t['categoryFk'] != _correctionCategoryPk) {
    throw ToolError('"$pk" is not a transfer or balance correction; use update_transaction or delete_transaction');
  }
  final paired = pairedPk == null ? null : data.find(transactionTable, pairedPk);
  if (paired != null && paired.isLive) return (row, paired);
  final pointing = data.live(transactionTable, where: r"json_extract(payload, '$.pairedTransactionFk') = ?", args: [pk]);
  if (pointing.isNotEmpty) return (row, pointing.first);
  if (pairedPk != null) return (row, null);
  final at = t['dateCreated'] as int;
  final near = data.live(
    transactionTable,
    where: r"json_extract(payload, '$.categoryFk') = ? AND json_extract(payload, '$.dateCreated') BETWEEN ? AND ? AND pk != ?",
    args: [_correctionCategoryPk, at - 1000, at + 1000, pk],
  ).where((r) => r.payload!['income'] != t['income'] && r.payload!['type'] == t['type']);
  return (row, near.firstOrNull);
}

Object? _updateTransfer(BudgetData data, Map<String, dynamic> args, String deviceId) {
  final (row, partner) = _transferRows(data, args);
  if (partner == null) {
    throw ToolError('"${row.pk}" is a balance correction, not a transfer; delete it with delete_transfer and '
        'correct the balance again');
  }
  final amount = _amount(args, 'amount');
  final date = _date(args, 'date');
  final paid = _bool(args, 'paid');
  final name = _string(args, 'name', required: args.containsKey('name'), maxLength: _nameLimit);
  final note = _string(args, 'note', maxLength: _noteLimit);
  if (amount != null) {
    _requireSameCurrency(_require(data, walletTable, row.payload!['walletFk'] as String, 'wallet'),
        _require(data, walletTable, partner.payload!['walletFk'] as String, 'wallet'));
  }

  final now = DateTime.now().millisecondsSinceEpoch;
  // updateCloselyRelatedBalanceTransfer: amount, date and paid follow to the
  // other side; name and note belong to the side that was edited.
  Map<String, dynamic> edited(StoredRow side, {required bool named}) {
    final t = side.payload!;
    final signed = amount == null ? (t['amount'] as num).toDouble() : _signed(amount, t['income'] == true);
    return BudgetData.upsert(
      transactionTable,
      side.pk,
      {
        ...t,
        if (named && name != null) 'name': name,
        if (named && note != null) 'note': note,
        'amount': signed,
        if (date != null) 'dateCreated': _correctionTime(date, signed),
        if (paid != null) 'paid': paid,
      },
      BudgetData.modifiedAtFor(side, now),
    );
  }

  return _written(row.pk, data.write(deviceId, [edited(row, named: true), edited(partner, named: false)]),
      {'pairedPk': partner.pk});
}

Object? _deleteTransfer(BudgetData data, Map<String, dynamic> args, String deviceId) {
  final (row, partner) = _transferRows(data, args);
  final now = DateTime.now().millisecondsSinceEpoch;
  return _written(
    row.pk,
    data.write(deviceId, [
      BudgetData.delete(transactionTable, row.pk, BudgetData.modifiedAtFor(row, now)),
      if (partner != null) BudgetData.delete(transactionTable, partner.pk, BudgetData.modifiedAtFor(partner, now)),
    ]),
    {if (partner != null) 'pairedPk': partner.pk},
  );
}

// ---------------------------------------------------------------------------
// Envelopes and budgets
// ---------------------------------------------------------------------------

Object? _setEnvelope(BudgetData data, Map<String, dynamic> args, String deviceId) {
  final categoryPk = _string(args, 'categoryPk', required: true)!;
  final month = _month(args, 'month');
  if (month == null) throw ToolError('"month" is required');
  final amount = _amount(args, 'amount', allowZero: true);
  if (amount == null) throw ToolError('"amount" is required');
  final walletPk = _string(args, 'walletPk', required: true)!;
  // isEnvelopeEligible in struct/categoryEnvelopes.dart.
  if (categoryPk == _correctionCategoryPk) throw ToolError('category "0" holds transfers and corrections and has no envelope');
  final category = _require(data, categoryTable, categoryPk, 'category');
  if (category['mainCategoryPk'] != null) {
    throw ToolError('envelopes belong to main categories; "$categoryPk" is a subcategory of "${category['mainCategoryPk']}"');
  }
  _require(data, walletTable, walletPk, 'wallet');

  // envelopePkFor(): one row per category and month, so two writers of the
  // same month converge on it.
  final pk = '$categoryPk:${month.year}-${month.month.toString().padLeft(2, '0')}';
  final modifiedAt = BudgetData.modifiedAtFor(data.find(envelopeTable, pk), DateTime.now().millisecondsSinceEpoch);
  // newCategoryEnvelope(), in Drift's toJson order.
  final payload = <String, dynamic>{
    'envelopePk': pk,
    'categoryFk': categoryPk,
    'periodStart': month.millisecondsSinceEpoch,
    'amount': amount,
    'dateTimeModified': null,
    'walletFk': walletPk,
  };
  return _written(pk, data.write(deviceId, [BudgetData.upsert(envelopeTable, pk, payload, modifiedAt)]));
}

/// [budget] with the fields in [args] applied, checked as addBudgetPage.dart
/// and limitBudgetPeriod() in tables.dart check them.
Map<String, dynamic> _budgetWith(BudgetData data, Map<String, dynamic> args, Map<String, dynamic> budget) {
  final name = _string(args, 'name', required: args.containsKey('name'), maxLength: _nameLimit);
  final amount = _amount(args, 'amount');
  final walletPk = _string(args, 'walletPk');
  if (walletPk != null) _require(data, walletTable, walletPk, 'wallet');
  final storedReoccurrence = _nameAt(_reoccurrenceNames, budget['reoccurrence']) ?? 'monthly';
  final reoccurrence = _enum(args, 'reoccurrence', _reoccurrenceNames) ?? storedReoccurrence;
  final periodLength = _int(args, 'periodLength', min: 1, max: 1000) ?? (budget['periodLength'] as int? ?? 1);
  final limit = _budgetPeriodLimits[reoccurrence];
  if (limit != null && periodLength > limit) throw ToolError('a $reoccurrence budget can span at most $limit periods');

  var startDate = _date(args, 'startDate') ?? budget['startDate'] as int;
  // limitBudgetPeriod() keeps only the day.
  final day = DateTime.fromMillisecondsSinceEpoch(startDate);
  startDate = DateTime(day.year, day.month, day.day).millisecondsSinceEpoch;
  final givenEnd = _date(args, 'endDate');
  final int endDate;
  if (reoccurrence == 'custom') {
    final end = givenEnd ?? (storedReoccurrence == 'custom' ? budget['endDate'] as int : null);
    if (end == null) throw ToolError('a custom budget needs "endDate"');
    if (end <= startDate) throw ToolError('"endDate" must be after "startDate"');
    endDate = end;
  } else {
    if (givenEnd != null) throw ToolError('"endDate" is only for reoccurrence "custom"');
    endDate = budget['endDate'] as int;
  }

  return {
    ...budget,
    if (name != null) 'name': name,
    if (amount != null) 'amount': amount,
    'startDate': startDate,
    'endDate': endDate,
    if (args.containsKey('walletPks'))
      'walletFks': _pkList(args, 'walletPks', (pk) => _require(data, walletTable, pk, 'wallet')),
    if (args.containsKey('categoryPks'))
      'categoryFks': _pkList(args, 'categoryPks', (pk) {
        if (pk == _correctionCategoryPk) throw ToolError('category "0" holds transfers and corrections; leave it out');
        if (_require(data, categoryTable, pk, 'category')['mainCategoryPk'] != null) {
          throw ToolError('"$pk" is a subcategory; budgets take main categories');
        }
      }),
    'periodLength': periodLength,
    'reoccurrence': _reoccurrenceNames.indexOf(reoccurrence),
    if (walletPk != null) 'walletFk': walletPk,
  };
}

Object? _addBudget(BudgetData data, Map<String, dynamic> args, String deviceId) {
  _string(args, 'name', required: true);
  if (_amount(args, 'amount') == null) throw ToolError('"amount" is required');
  final walletPk = _string(args, 'walletPk', required: true)!;
  final now = DateTime.now();
  final nowMs = now.millisecondsSinceEpoch;
  final pk = _uuid();
  // createBudget() in addBudgetPage.dart for a new budget, in Drift's toJson
  // order; _budgetWith fills in what the agent gave.
  final budget = <String, dynamic>{
    'budgetPk': pk,
    'name': null,
    'amount': null,
    'colour': null,
    // A new budget starts on the first of this month; endDate is only read for
    // a custom one, and the page saves "now" for the rest.
    'startDate': DateTime(now.year, now.month).millisecondsSinceEpoch,
    'endDate': BudgetData.wholeSeconds(nowMs),
    'walletFks': null,
    'categoryFks': null,
    'categoryFksExclude': null,
    'income': false,
    'archived': false,
    'addedTransactionsOnly': false,
    'periodLength': 1,
    'reoccurrence': _monthly,
    'dateCreated': BudgetData.wholeSeconds(nowMs),
    'dateTimeModified': null,
    'pinned': true,
    'order': data.live(budgetTable).length,
    'walletFk': walletPk,
    'budgetTransactionFilters': [_defaultBudgetTransactionFilters],
    'memberTransactionFilters': null,
    'sharedKey': null,
    'sharedOwnerMember': null,
    'sharedDateUpdated': null,
    'sharedMembers': null,
    'sharedAllMembersEver': null,
    'isAbsoluteSpendingLimit': false,
  };
  final payload = _budgetWith(data, args, budget);
  return _written(
      pk, data.write(deviceId, [BudgetData.upsert(budgetTable, pk, payload, BudgetData.modifiedAtFor(null, nowMs))]));
}

Object? _updateBudget(BudgetData data, Map<String, dynamic> args, String deviceId) {
  final pk = _string(args, 'pk', required: true)!;
  final row = data.find(budgetTable, pk);
  if (row == null || !row.isLive) throw ToolError('no budget with pk "$pk"');
  final payload = _budgetWith(data, args, row.payload!);
  final modifiedAt = BudgetData.modifiedAtFor(row, DateTime.now().millisecondsSinceEpoch);
  return _written(pk, data.write(deviceId, [BudgetData.upsert(budgetTable, pk, payload, modifiedAt)]));
}

// ---------------------------------------------------------------------------
// Definitions
// ---------------------------------------------------------------------------

Map<String, dynamic> _object(Map<String, dynamic> properties, {List<String> required = const []}) => {
      'type': 'object',
      'properties': properties,
      if (required.isNotEmpty) 'required': required,
      'additionalProperties': false,
    };

const _stringProp = {'type': 'string'};
const _boolProp = {'type': 'boolean'};
Map<String, dynamic> _desc(Map<String, dynamic> base, String description) => {...base, 'description': description};

final _transactionFields = {
  'name': _desc(_stringProp, 'What it was, e.g. "Migros"'),
  'amount': _desc({'type': 'number', 'exclusiveMinimum': 0}, 'Positive amount in the wallet\'s currency'),
  'direction': _desc({'type': 'string', 'enum': _directions}, 'Defaults to the category\'s direction'),
  'categoryPk': _desc(_stringProp, 'A main category pk from list_categories (a subcategory pk is moved into subCategoryPk)'),
  'subCategoryPk': _desc({'type': ['string', 'null']}, 'A subcategory of categoryPk'),
  'walletPk': _desc(_stringProp, 'A wallet pk from list_wallets'),
  'date': _desc(_stringProp, 'ISO 8601; defaults to now'),
  'note': _stringProp,
};

final _budgetFields = {
  'name': _stringProp,
  'amount': _desc({'type': 'number', 'exclusiveMinimum': 0}, 'Limit per period'),
  'walletPk': _desc(_stringProp, 'The wallet whose currency the amount is in'),
  'reoccurrence': _desc({'type': 'string', 'enum': _reoccurrenceNames}, 'Default monthly; custom needs endDate'),
  'periodLength': _desc({'type': 'integer', 'minimum': 1}, 'Every this many periods; default 1'),
  'startDate': _desc(_stringProp, 'ISO 8601 date the first period starts; default the first of this month'),
  'endDate': _desc(_stringProp, 'ISO 8601; custom budgets only'),
  'categoryPks': _desc({'type': 'array', 'items': _stringProp}, 'Main categories it counts; default all'),
  'walletPks': _desc({'type': 'array', 'items': _stringProp}, 'Wallets it counts; default all'),
};

final List<McpTool> mcpTools = [
  McpTool(
      'list_wallets',
      'List the household\'s wallets (accounts) with their currency and balance: the sum of their paid '
          'transactions, in the wallet\'s currency.',
      _object({}),
      _listWallets),
  McpTool('list_categories', 'List categories and subcategories. income=true categories are for income.',
      _object({}), _listCategories),
  McpTool(
    'list_budgets',
    'List budgets, and each category\'s monthly envelope (plan) for a month.',
    _object({
      'month': _desc(_stringProp, 'YYYY-MM; defaults to the current month'),
      'includeArchived': _boolProp,
    }),
    _listBudgets,
  ),
  McpTool(
    'query_transactions',
    'Find transactions, newest first. Amounts are signed: expenses negative.',
    _object({
      'from': _desc(_stringProp, 'ISO 8601, inclusive'),
      'to': _desc(_stringProp, 'ISO 8601, exclusive'),
      'walletPk': _stringProp,
      'categoryPk': _desc(_stringProp, 'Matches the category or the subcategory'),
      'text': _desc(_stringProp, 'Case-insensitive match on name or note'),
      'direction': {'type': 'string', 'enum': _directions},
      'includeUnpaid': _desc(_boolProp, 'Include upcoming/unpaid ones; default true'),
      'limit': {'type': 'integer', 'minimum': 1, 'maximum': 500},
    }),
    _queryTransactions,
  ),
  McpTool(
    'spending_summary',
    'Totals of paid transactions in [from, to), grouped by category or wallet, per currency.',
    _object({
      'from': _desc(_stringProp, 'ISO 8601, inclusive'),
      'to': _desc(_stringProp, 'ISO 8601, exclusive'),
      'groupBy': {'type': 'string', 'enum': ['category', 'wallet']},
    }, required: ['from', 'to']),
    _spendingSummary,
  ),
  McpTool(
    'add_transaction',
    'Record a transaction. upcoming=true records a future, not-yet-paid one (see the instalment recipe); '
        'type "subscription" or "repetitive" records one that repeats from its date.',
    _object({
      ..._transactionFields,
      'upcoming': _boolProp,
      'type': _desc({'type': 'string', 'enum': _repeatingTypes},
          'Makes it repeat. Unpaid until due; once paid, the app adds the next one'),
      'periodLength': _desc({'type': 'integer', 'minimum': 1}, 'With type: every this many periods; default 1'),
      'reoccurrence': _desc({'type': 'string', 'enum': _repeatNames}, 'With type: the period; default monthly'),
      'endDate': _desc(_stringProp, 'With type: ISO 8601; stop repeating after it'),
    }, required: ['name', 'amount', 'categoryPk', 'walletPk']),
    _addTransaction,
    writes: true,
  ),
  McpTool(
    'update_transaction',
    'Change fields of a transaction. Only the fields given change.',
    _object({'pk': _stringProp, ..._transactionFields, 'paid': _boolProp}, required: ['pk']),
    _updateTransaction,
    writes: true,
  ),
  McpTool('delete_transaction', 'Delete a transaction on every device.', _object({'pk': _stringProp}, required: ['pk']),
      _deleteTransaction,
      writes: true, destructive: true),
  McpTool(
    'add_category',
    'Create a category, or a subcategory when mainCategoryPk is given.',
    _object({
      'name': _stringProp,
      'income': _desc(_boolProp, 'Required for a main category; a subcategory follows its parent'),
      'mainCategoryPk': _stringProp,
      'colour': _desc(_stringProp, 'ARGB hex like 0xff4caf50'),
      'iconName': _desc(_stringProp, 'An app icon file name like "groceries.png"'),
    }, required: ['name']),
    _addCategory,
    writes: true,
  ),
  McpTool(
    'add_wallet',
    'Create a wallet (account).',
    _object({
      'name': _stringProp,
      'currency': _desc(_stringProp, 'Currency code, e.g. try, usd, eur'),
      'decimals': {'type': 'integer', 'minimum': 0, 'maximum': 10},
    }, required: ['name', 'currency']),
    _addWallet,
    writes: true,
  ),
  McpTool(
    'update_wallet',
    'Rename a wallet or change its decimals. The currency cannot change here.',
    _object({'pk': _stringProp, 'name': _stringProp, 'decimals': {'type': 'integer', 'minimum': 0, 'maximum': 10}},
        required: ['pk']),
    _updateWallet,
    writes: true,
  ),
  McpTool(
    'update_category',
    'Rename a category or change its colour or icon. A main category\'s new colour carries to its subcategories.',
    _object({
      'pk': _stringProp,
      'name': _stringProp,
      'colour': _desc(_stringProp, 'ARGB hex like 0xff4caf50; main categories only'),
      'iconName': _desc(_stringProp, 'An app icon file name like "groceries.png"'),
    }, required: ['pk']),
    _updateCategory,
    writes: true,
  ),
  McpTool(
    'correct_wallet_balance',
    'Set a wallet\'s balance, as the app\'s Correct Balance does: records the difference as a balance correction. '
        'Give newBalance (the balance it should show) or difference (signed). Returns the difference and new balance.',
    _object({
      'walletPk': _stringProp,
      'newBalance': _desc({'type': 'number'}, 'Balance after the correction; may be negative (a card owing money)'),
      'difference': _desc({'type': 'number'}, 'Signed amount to add to the balance'),
      'date': _desc(_stringProp, 'ISO 8601; defaults to now'),
      'title': _desc(_stringProp, 'Optional name for the correction'),
    }, required: ['walletPk']),
    _correctWalletBalance,
    writes: true,
  ),
  McpTool(
    'transfer',
    'Move money between two wallets of the same currency, e.g. paying a card from a bank account. Records the '
        'app\'s transfer pair; returns pk (the paying side) and pairedPk (the receiving side).',
    _object({
      'fromWalletPk': _stringProp,
      'toWalletPk': _stringProp,
      'amount': _desc({'type': 'number', 'exclusiveMinimum': 0}, 'Positive amount'),
      'date': _desc(_stringProp, 'ISO 8601; defaults to now'),
      'title': _desc(_stringProp, 'Defaults to "<wallet> Transfer In/Out"'),
      'upcoming': _desc(_boolProp, 'A scheduled transfer, unpaid until its date (e.g. a card payment on its due date)'),
    }, required: ['fromWalletPk', 'toWalletPk', 'amount']),
    _transfer,
    writes: true,
  ),
  McpTool(
    'update_transfer',
    'Change a transfer given the pk of either side. amount, date and paid change both sides; name and note only '
        'the side given.',
    _object({
      'pk': _stringProp,
      'amount': _desc({'type': 'number', 'exclusiveMinimum': 0}, 'Positive amount'),
      'date': _desc(_stringProp, 'ISO 8601'),
      'paid': _boolProp,
      'name': _stringProp,
      'note': _stringProp,
    }, required: ['pk']),
    _updateTransfer,
    writes: true,
  ),
  McpTool(
    'delete_transfer',
    'Delete a transfer (both sides, given the pk of either) or a balance correction, on every device.',
    _object({'pk': _stringProp}, required: ['pk']),
    _deleteTransfer,
    writes: true,
    destructive: true,
  ),
  McpTool(
    'set_envelope',
    'Set a main category\'s envelope (planned amount) for one month. Later months carry it forward until one '
        'sets its own.',
    _object({
      'categoryPk': _desc(_stringProp, 'A main category pk'),
      'month': _desc(_stringProp, 'YYYY-MM'),
      'amount': _desc({'type': 'number', 'minimum': 0}, 'Planned amount; 0 plans nothing'),
      'walletPk': _desc(_stringProp, 'The wallet whose currency the amount is in'),
    }, required: ['categoryPk', 'month', 'amount', 'walletPk']),
    _setEnvelope,
    writes: true,
  ),
  McpTool(
    'add_budget',
    'Create a budget: a spending limit per period, over all categories and wallets unless narrowed.',
    _object(_budgetFields, required: ['name', 'amount', 'walletPk']),
    _addBudget,
    writes: true,
  ),
  McpTool(
    'update_budget',
    'Change fields of a budget. Only the fields given change; an empty list means all.',
    _object({'pk': _stringProp, ..._budgetFields}, required: ['pk']),
    _updateBudget,
    writes: true,
  ),
];
