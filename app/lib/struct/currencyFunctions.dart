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

// assume selected wallets currency
String getCurrencyString(AllWallets allWallets, {String? currencyKey}) {
  String? selectedWalletCurrency =
      allWallets.indexedByPk[appStateSettings["selectedWalletPk"]]?.currency;
  return currencyKey != null
      ? (currenciesJSON[currencyKey]?["Symbol"] ?? "")
      : selectedWalletCurrency == null
          ? ""
          : (currenciesJSON[selectedWalletCurrency]?["Symbol"] ?? "");
}

/// Whether [currencyKey] has a known rate at all.
///
/// Worth asking before showing a converted figure. [getCurrencyExchangeRate]
/// answers 1 for a currency it has never heard of, which is indistinguishable
/// from a currency genuinely at par with the primary one -- so a device that
/// has never reached the server draws rubles as dinars one for one rather than
/// admitting it does not know. Callers that can say "not available" should.
bool isCurrencyExchangeRateKnown(
  String? currencyKey, {
  Map<String, dynamic>? appStateSettingsPassed,
}) {
  if (currencyKey == null || currencyKey == "") return true;
  final settings = appStateSettingsPassed ?? appStateSettings;
  return (selfHostedSession == null && settings["customCurrencyAmounts"]?[currencyKey] != null) ||
      settings["cachedCurrencyExchange"]?[currencyKey] != null;
}

double getCurrencyExchangeRate(
  String? currencyKey, {
  Map<String, dynamic>? appStateSettingsPassed,
}) {
  if (currencyKey == null || currencyKey == "") return 1;
  final settings = appStateSettingsPassed ?? appStateSettings;
  final dynamic pinned = settings["customCurrencyAmounts"]?[currencyKey];
  final dynamic served = settings["cachedCurrencyExchange"]?[currencyKey];

  // Device pins are for legacy data only. The active household reads the
  // deployment's effective rates, including administrator overrides.
  if (selfHostedSession == null && pinned != null) return pinned.toDouble();
  if (served != null) return served.toDouble();
  return 1;
}

double budgetAmountToPrimaryCurrency(AllWallets allWallets, Budget budget) {
  return budget.amount *
      (amountRatioToPrimaryCurrencyGivenPk(allWallets, budget.walletFk));
}

double objectiveAmountToPrimaryCurrency(
    AllWallets allWallets, Objective objective) {
  return objective.amount *
      (amountRatioToPrimaryCurrencyGivenPk(allWallets, objective.walletFk));
}

double categoryBudgetLimitToPrimaryCurrency(
    AllWallets allWallets, CategoryBudgetLimit limit) {
  return limit.amount *
      (amountRatioToPrimaryCurrencyGivenPk(allWallets, limit.walletFk));
}

double envelopeAmountToPrimaryCurrency(
    AllWallets allWallets, CategoryEnvelope envelope) {
  return envelope.amount *
      (amountRatioToPrimaryCurrencyGivenPk(allWallets, envelope.walletFk));
}

// Positive (input)
double getAmountRatioWalletTransferTo(AllWallets allWallets, String walletToPk,
    {String? enteredAmountWalletPk}) {
  return amountRatioFromToCurrency(
        allWallets
            .indexedByPk[
                enteredAmountWalletPk ?? appStateSettings["selectedWalletPk"]]!
            .currency!,
        allWallets.indexedByPk[walletToPk]!.currency!,
      ) ??
      1;
}

// Negative (output)
double getAmountRatioWalletTransferFrom(
    AllWallets allWallets, String walletFromPk,
    {String? enteredAmountWalletPk}) {
  return -1 *
      (amountRatioFromToCurrency(
            allWallets
                .indexedByPk[enteredAmountWalletPk ??
                    appStateSettings["selectedWalletPk"]]!
                .currency!,
            allWallets.indexedByPk[walletFromPk]!.currency!,
          ) ??
          1);
}
