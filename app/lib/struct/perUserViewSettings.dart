import 'settings.dart';

const profileSections = [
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
];
final syncedViewSettingKeys = <String>{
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
  'firstDayOfWeek',
  'futureTransactionDaysHomePage',
  'lineGraphDisplayType',
  'lineGraphReferenceBudgetPk',
  'lineGraphStartDate',
  'pieChartTotal',
  for (final group in [
    'PieChart',
    'NetWorth',
    'AllSpendingSummary',
    'OverdueUpcoming',
    'CreditDebts'
  ])
    for (final key in [
      'selectedPeriodCycleType',
      'cyclePeriodLength',
      'cycleReoccurrence',
      'cycleStartDate',
      'customPeriodStartDate',
      'customPeriodEndDate',
      'customPeriodPastDays'
    ])
      '$key$group',
  'locale',
  'theme',
  'accentColor',
  'accentSystemColor',
  'materialYou',
  'forceFullDarkBackground',
  'use24HourFormat',
  'customNumberFormat',
  'numberFormatDelimiter',
  'numberFormatDecimal',
  'numberFormatCurrencyFirst',
  'hiddenWalletPks',
  'homePageOrder',
  'homePageOrderFullScreen',
  'selectedWalletPk',
  'username',
  'netWorthAllWallets',
  'pieChartAllWallets',
  'allSpendingSummaryAllWallets',
  'enableGreetingMessage',
  'walletFilter2',
  'walletFilter3',
  'walletFilter4',
  'walletOrder',
  'mainWalletPlace',
  'currencyDecimals',
  'alwaysShowDecimals',
  'homeBlocks',
  'homeBlocksWide',
  for (final section in profileSections) ...[
    'show$section',
    'show${section}FullScreen'
  ],
};
const automationKeys = {
  'automaticallyPayUpcoming',
  'automaticallyPayRepetitive',
  'automaticallyPaySubscriptions'
};

Set<String> get hiddenWalletPks =>
    (appStateSettings['hiddenWalletPks'] as List? ?? [])
        .whereType<String>()
        .toSet();

bool isWalletHiddenForCurrentUser(String walletPk) =>
    hiddenWalletPks.contains(walletPk);

Future<void> setWalletHiddenForCurrentUser(String walletPk, bool hidden) async {
  final next = hiddenWalletPks;
  if (hidden) {
    next.add(walletPk);
  } else {
    next.remove(walletPk);
  }
  await updateSettings('hiddenWalletPks', next.toList(),
      updateGlobalState: false, pagesNeedingRefresh: [0]);
}
