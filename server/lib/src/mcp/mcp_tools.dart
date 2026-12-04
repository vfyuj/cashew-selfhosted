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
- Category "0" holds transfers and balance corrections. Do not file transactions there; they cannot be edited or deleted here.
- Installment purchases (e.g. a card purchase paid in 6 monthly instalments): call add_transaction once per instalment with upcoming=true, one per month on the card's billing day, amount = total / n (the last one absorbs rounding), name like "Laptop (3/6)", all on the card's wallet. Each month then counts in that month's spending and can be edited or skipped on its own.
- You only see what devices have synced. A change made on a phone that is offline appears here once it reconnects.''';

const _directions = ['expense', 'income'];
const _typeNames = ['upcoming', 'subscription', 'repetitive', 'credit', 'debt'];
const _reoccurrenceNames = ['custom', 'daily', 'weekly', 'monthly', 'yearly'];
const _maxAmount = 999999999999.0;
const _nameLimit = 250;
const _noteLimit = 500;

/// `BudgetReoccurence.monthly`, what the app's add-transaction page starts on
/// and saves for every new transaction.
const _monthly = 3;

/// `TransactionSpecialType.upcoming`.
const _upcoming = 0;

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

double? _amount(Map<String, dynamic> args, String key) {
  final value = args[key];
  if (value == null) return null;
  if (value is! num || !value.isFinite || value <= 0) throw ToolError('"$key" must be a positive number');
  if (value >= _maxAmount) throw ToolError('"$key" is too large');
  return value.toDouble();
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

Object? _listWallets(BudgetData data, Map<String, dynamic> args, String _) => {
      'wallets': [
        for (final row in _sortedByOrder(data.live(walletTable)))
          {
            'pk': row.pk,
            'name': row.payload!['name'],
            'currency': row.payload!['currency'],
            'decimals': row.payload!['decimals'],
            'source': row.isSeed ? 'default' : 'feed',
          },
      ],
    };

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
            if (row.pk == _correctionCategoryPk) 'note': 'transfers and balance corrections; read-only here',
          },
      ],
    };

Object? _listBudgets(BudgetData data, Map<String, dynamic> args, String _) {
  final includeArchived = _bool(args, 'includeArchived') ?? false;
  final monthArg = _string(args, 'month');
  final now = DateTime.now();
  final DateTime month;
  if (monthArg == null) {
    month = DateTime(now.year, now.month);
  } else {
    final m = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(monthArg);
    if (m == null) throw ToolError('"month" must look like 2026-12');
    month = DateTime(int.parse(m[1]!), int.parse(m[2]!));
  }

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

Map<String, dynamic> _written(String pk, ({int appliedCount, int conflictCount}) result) {
  if (result.appliedCount == 0) {
    throw ToolError('the change lost to a newer edit from a device; read it again and retry');
  }
  return {'pk': pk, 'ok': true};
}

Object? _addTransaction(BudgetData data, Map<String, dynamic> args, String deviceId) {
  final name = _string(args, 'name', required: true, maxLength: _nameLimit)!;
  final amount = _amount(args, 'amount');
  if (amount == null) throw ToolError('"amount" is required');
  final direction = _enum(args, 'direction', _directions);
  final walletPk = _string(args, 'walletPk', required: true)!;
  final note = _string(args, 'note', maxLength: _noteLimit) ?? '';
  final upcoming = _bool(args, 'upcoming') ?? false;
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
  // Field for field what createTransaction() in addTransactionPage.dart
  // builds for a new transaction, in Drift's toJson order.
  final payload = <String, dynamic>{
    'transactionPk': pk,
    'pairedTransactionFk': null,
    'name': name,
    'amount': _signed(amount, income),
    'note': note,
    'categoryFk': categoryPk,
    'subCategoryFk': subCategoryPk,
    'walletFk': walletPk,
    'dateCreated': date ?? BudgetData.wholeSeconds(now),
    'dateTimeModified': modifiedAt,
    'originalDateDue': null,
    'income': income,
    'periodLength': 1,
    'reoccurrence': _monthly,
    'endDate': null,
    'upcomingTransactionNotification': null,
    'type': upcoming ? _upcoming : null,
    'paid': !upcoming,
    'createdAnotherFutureTransaction': null,
    'skipPaid': !upcoming,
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
    throw ToolError('"$pk" is a transfer or balance correction; change it in the app');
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
  var colour = _string(args, 'colour');
  final iconName = _string(args, 'iconName');
  if (colour != null && !RegExp(r'^0x[0-9a-f]{8}$').hasMatch(colour)) {
    throw ToolError('"colour" must look like 0xff4caf50 (ARGB hex)');
  }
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

final List<McpTool> mcpTools = [
  McpTool('list_wallets', 'List the household\'s wallets (accounts) with their currency.', _object({}), _listWallets),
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
    'Record a transaction. upcoming=true records a future, not-yet-paid one (see the instalment recipe).',
    _object({..._transactionFields, 'upcoming': _boolProp},
        required: ['name', 'amount', 'categoryPk', 'walletPk']),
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
];
