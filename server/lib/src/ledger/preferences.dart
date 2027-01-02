import 'dart:convert';
import 'package:sqlite3/sqlite3.dart';
import 'store.dart';

const listKeys = {
  'hiddenWalletPks',
  'homePageOrder',
  'homePageOrderFullScreen',
  'walletFilter2',
  'walletFilter3',
  'walletFilter4',
  'walletOrder',
  'homeBlocks',
  'homeBlocksWide'
};
const homeBlocks = {
  'recent',
  'envelopes',
  'upcoming',
  'cashFlow',
  'loans',
  'netWorth',
  'heatMap'
};
const sections = {
  'WalletSwitcher',
  'WalletList',
  'PinnedBudgets',
  'Envelopes',
  'Objectives',
  'AllSpendingSummary',
  'PlannedVsActual',
  'NetWorth',
  'OverdueUpcoming',
  'ObjectiveLoans',
  'CreditDebt',
  'SpendingGraph',
  'PieChart',
  'HeatMap',
  'TransactionsList',
  'UsernameWelcomeBanner'
};
bool validPreference(String name, dynamic value) {
  if (name == 'homeBlocks' || name == 'homeBlocksWide') {
    return value is List &&
        value.every(homeBlocks.contains) &&
        value.toSet().length == value.length;
  }
  if (name == 'currencyDecimals') {
    return value is Map &&
        value.entries.every((e) =>
            (e.key as String).length <= 20 &&
            e.value is int &&
            e.value >= 0 &&
            e.value <= 12);
  }
  // Where the main account stood before it was made the main one.
  if (name == 'mainWalletPlace')
    return value == null || value is int && value >= 0;
  if (listKeys.contains(name))
    return value is List &&
        value.every((v) => v is String) &&
        value.toSet().length == value.length;
  if (name == 'theme')
    return {'light', 'dark', 'black', 'system'}.contains(value);
  if (name == 'locale')
    return {'System', 'ru', 'en', 'de', 'es', 'fr', 'pt', 'uk', 'zh'}
        .contains(value);
  if (name == 'use24HourFormat')
    return {'system', '12-hour', '24-hour'}.contains(value);
  if (name == 'accentColor')
    return value is String &&
        RegExp(r'^(#|0x)?[a-fA-F0-9]{6,8}$').hasMatch(value);
  if (name == 'username') return value is String && value.length <= 120;
  if ({'selectedWalletPk', 'numberFormatDelimiter', 'numberFormatDecimal'}
      .contains(name)) return value is String;
  if (name == 'firstDayOfWeek')
    return value is int && value >= -1 && value <= 6;
  if (name == 'futureTransactionDaysHomePage')
    return value is int && value >= 0;
  if (name == 'lineGraphDisplayType')
    return value is int && value >= 0 && value <= 3;
  if (name == 'lineGraphReferenceBudgetPk')
    return value == null || value is String;
  if (name == 'lineGraphStartDate')
    return value is String && DateTime.tryParse(value) != null;
  if (name == 'pieChartTotal')
    return value == 'outgoing' || value == 'incoming';
  for (final group in [
    'PieChart',
    'NetWorth',
    'AllSpendingSummary',
    'OverdueUpcoming',
    'CreditDebts'
  ]) {
    if (!name.endsWith(group)) continue;
    final key = name.substring(0, name.length - group.length);
    switch (key) {
      case 'selectedPeriodCycleType':
        return value is int && value >= 0 && value <= 3;
      case 'cycleReoccurrence':
        return value is int && value >= 0 && value <= 4;
      case 'customPeriodPastDays':
      case 'cyclePeriodLength':
        return value is int && value > 0;
      case 'customPeriodEndDate':
        if (value == null || value == 'null') return true;
        return value is String && DateTime.tryParse(value) != null;
      case 'cycleStartDate':
      case 'customPeriodStartDate':
        return value is String && DateTime.tryParse(value) != null;
    }
  }
  if (value is! bool) return false;
  return {
        'accentSystemColor',
        'pieChartIncomeAndExpenseOnly',
        'homePageTransactionsListIncomeAndExpenseOnly',
        'walletsListCurrencyBreakdown',
        'showCumulativeSpending',
        'ignorePastAmountSpent',
        'netTotalsColorful',
        'showAllSubcategories',
        'outlinedIcons',
        'showPastSpendingTrajectory',
        'showCompressedViewBudgetGraph',
        'showTotalSpentForEnvelope',
        'showTotalSpentForBudget',
        'showTotalSpentForObjective',
        'materialYou',
        'forceFullDarkBackground',
        'customNumberFormat',
        'numberFormatCurrencyFirst',
        'pieChartAllWallets',
        'netWorthAllWallets',
        'allSpendingSummaryAllWallets',
        'enableGreetingMessage',
        'alwaysShowDecimals'
      }.contains(name) ||
      sections.any((s) => name == 'show$s' || name == 'show${s}FullScreen');
}

Json preferences(Database db, int user, int dataset) {
  final rows = db.select(
      'SELECT name,value,version FROM preferences WHERE user_id=? AND dataset_id=?',
      [user, dataset]);
  return {
    'values': {
      for (final r in rows)
        r['name'] as String: jsonDecode(r['value'] as String)
    },
    'versions': {for (final r in rows) r['name'] as String: r['version']}
  };
}

Json patchPreferences(Database db, int user, int dataset, Json body) =>
    atomic(db, () {
      final changed = body['values'];
      final versions = body['versions'];
      if (changed is! Json || versions is! Json || changed.isEmpty)
        throw LedgerError('invalid_preferences');
      final current = preferences(db, user, dataset);
      for (final e in changed.entries) {
        if (!validPreference(e.key, e.value))
          throw LedgerError('invalid_preference');
        final previous = current['versions'][e.key] ?? 0;
        if (versions[e.key] != previous) throw LedgerError('conflict', 409);
        db.execute(
            'INSERT OR REPLACE INTO preferences(user_id,dataset_id,name,value,version) VALUES(?,?,?,?,?)',
            [user, dataset, e.key, jsonEncode(e.value), previous + 1]);
      }
      return preferences(db, user, dataset);
    });
