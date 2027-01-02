import 'package:cashew_selfhosted/struct/selfHostedClient.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'dart:convert';
import 'package:cashew_selfhosted/database/tables.dart';
import 'package:flutter/services.dart';

Map<String, dynamic> currenciesJSON = {};

loadCurrencyJSON() async {
  currenciesJSON = await json.decode(
      await rootBundle.loadString('assets/static/generated/currencies.json'));
}

/// Which currencies an administrator has pinned by hand, deployment-wide.
///
/// Mirrored from the last `GET /rates` purely so the rates screen can show
/// which values were set rather than fetched. Never consulted when converting:
/// the server has already folded overrides into the table it served, so the
/// conversion path has one source and cannot disagree with itself.
Map<String, double> serverRateOverrides = {};

/// When the server fetched the rates this device holds.
DateTime? serverRatesFetchedAt;

/// Refreshes the currency table.
///
/// **Signed in, the table comes from this deployment's own server**, so every
/// member of a household converts the same transaction the same way. It did not
/// used to: each device fetched the feed itself into device-local settings, and
/// two devices that last launched on different days disagreed about every figure
/// that crossed a currency. See docs/server/rates.md.
///
/// Never throws and never blocks anything. A failure leaves the previously
/// stored table exactly where it was -- stale rates draw slightly old numbers,
/// while no rates at all would draw badly wrong ones (see
/// [getCurrencyExchangeRate]).
Future<bool> getExchangeRates() async {
  if (selfHostedSession != null) {
    final owner = selfHostedSession;
    final ServerExchangeRates? served = await selfHostedFetchRates();
    if (!identical(owner, selfHostedSession)) return false;
    if (served != null && served.rates.isNotEmpty) {
      serverRateOverrides = served.overrides;
      serverRatesFetchedAt = served.fetchedAt;
      await _storeExchangeRates(served.rates);
      return true;
    }
    // Deliberately no fall-through to the published feed here. Reaching past
    // an unreachable server to the CDN is how devices drift apart again: two
    // of them would be back to holding independently-fetched tables, which is
    // the bug this endpoint exists to remove. Keep the last served table.
    print("Could not reach the server for exchange rates; keeping the stored table");
    return false;
  }

  return false;
}

/// Writes a fetched table into settings, redrawing only when it changed.
///
/// An empty table is refused rather than stored: [getCurrencyExchangeRate]
/// treats a missing currency as a rate of 1, so blanking the table would show
/// every foreign amount at par instead of admitting it does not know.
Future<void> _storeExchangeRates(Map<String, double> rates) async {
  if (rates.isEmpty) return;
  final Map<dynamic, dynamic> stored = appStateSettings["cachedCurrencyExchange"];
  // Redraw when the numbers actually moved. Previously this only refreshed the
  // UI when the table had been empty, so a rate that changed under a running
  // app was stored but not shown until something else forced a rebuild.
  final bool changed = json.encode(stored) != json.encode(rates);
  await updateSettings(
    "cachedCurrencyExchange",
    rates,
    updateGlobalState: changed,
  );
}

double amountRatioToPrimaryCurrencyGivenPk(
  AllWallets allWallets,
  String walletPk, {
  Map<String, dynamic>? appStateSettingsPassed,
}) {
  if (allWallets.indexedByPk[walletPk] == null) return 1;
  return amountRatioToPrimaryCurrency(
    allWallets,
    allWallets.indexedByPk[walletPk]?.currency,
    appStateSettingsPassed: appStateSettingsPassed,
  );
}

double amountRatioToPrimaryCurrency(
  AllWallets allWallets,
  String? walletCurrency, {
  Map<String, dynamic>? appStateSettingsPassed,
}) {
  if (walletCurrency == null) {
    return 1;
  }
  if (allWallets
          .indexedByPk[
              (appStateSettingsPassed ?? appStateSettings)["selectedWalletPk"]]
          ?.currency ==
      walletCurrency) {
    return 1;
  }
  if (allWallets.indexedByPk[
          (appStateSettingsPassed ?? appStateSettings)["selectedWalletPk"]] ==
      null) {
    return 1;
  }

  double exchangeRateFromUSDToTarget = getCurrencyExchangeRate(
    allWallets
        .indexedByPk[
            (appStateSettingsPassed ?? appStateSettings)["selectedWalletPk"]]
        ?.currency,
    appStateSettingsPassed: appStateSettingsPassed,
  );
  double exchangeRateFromCurrentToUSD = 1 /
      getCurrencyExchangeRate(
        walletCurrency,
        appStateSettingsPassed: appStateSettingsPassed,
      );
  return exchangeRateFromUSDToTarget * exchangeRateFromCurrentToUSD;
}

double? amountRatioFromToCurrency(
    String walletCurrencyBefore, String walletCurrencyAfter) {
  double exchangeRateFromUSDToTarget =
      getCurrencyExchangeRate(walletCurrencyAfter);
  double exchangeRateFromCurrentToUSD =
      1 / getCurrencyExchangeRate(walletCurrencyBefore);
  return exchangeRateFromUSDToTarget * exchangeRateFromCurrentToUSD;
}

double getCurrencyExchangeRate(
  String? currencyKey, {
  Map<String, dynamic>? appStateSettingsPassed,
}) {
  if (currencyKey == null || currencyKey == "") return 1;
  final settings = appStateSettingsPassed ?? appStateSettings;
  final dynamic served = settings["cachedCurrencyExchange"]?[currencyKey];
  if (served != null) return served.toDouble();
  return 1;
}

/// Whether a sum in this currency can be converted at all. Without a rate the
/// functions above count one for one.
bool hasExchangeRate(String currency) =>
    currency == 'usd' ||
    appStateSettings["cachedCurrencyExchange"]?[currency] != null;

double envelopeAmountToPrimaryCurrency(
    AllWallets allWallets, CategoryEnvelope envelope) {
  return envelope.amount *
      (amountRatioToPrimaryCurrencyGivenPk(allWallets, envelope.walletFk));
}
