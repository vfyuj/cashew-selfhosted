import 'dart:convert';
import 'dart:io';

import 'package:cashew_selfhosted/struct/currencyFunctions.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/month_strip.dart';
import 'package:cashew_selfhosted/ui/transactions/many.dart';
import 'package:cashew_selfhosted/ui/transactions/transactions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'demo_household.dart';
import 'shots.dart';

/// The settings and rates the invented household lives with.
void demoSettings([Map<String, dynamic> own = const {}]) {
  currenciesJSON = json.decode(
      File('assets/static/generated/currencies.json').readAsStringSync());
  appStateSettings = {
    'selectedWalletPk': '0',
    'cachedCurrencyExchange': {
      'eur': 1 / 1.1,
      'usd': 1.0,
      'rsd': 106.4,
      'btc': .00001
    },
    'homeBlocks': ['recent'],
    'firstDayOfWeek': 1,
    ...own,
  };
}

Ledger demoLedger({bool russian = true, DateTime? now, bool empty = false}) {
  final demo = DemoHousehold(russian: russian);
  return Ledger(
    now: now ?? demoNow,
    locale: russian ? 'ru' : 'en',
    wallets: empty ? demo.wallets.take(1).toList() : demo.wallets,
    categories: demo.categories,
    transactions: empty ? [] : demo.transactions,
    envelopes: empty ? [] : demo.envelopes,
    objectives: empty ? [] : demo.objectives,
    archivedCategories: {
      for (final c in demo.archived) c.categoryPk: c.archivedFrom
    },
  );
}

/// Shows [child] with the household above the navigator, as in the app.
Future<void> showWithLedger(
  WidgetTester tester,
  Widget child, {
  Ledger? ledger,
  Size size = phone,
  String language = 'ru',
  double textScale = 1,
}) {
  uiLanguage = language;
  shownMonth.value = null;
  transactionFilter.reset();
  selectedTransactions.value = const {};
  return showUi(
      tester,
      child,
      size: size,
      locale: Locale(language),
      textScale: textScale,
      wrap: (_, page) => UiLedger(
          ledger: ledger ?? demoLedger(russian: language == 'ru'),
          child: page!),
    );
}
