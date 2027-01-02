import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/currencyFunctions.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/defaultCategories.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/widgets.dart';

/// Adds the categories of a new household, leaving the ones it already has.
Future<void> createDefaultCategories() async {
  for (final category in defaultCategories()) {
    if (await database.getCategoryInstanceOrNull(category.categoryPk) == null) {
      await database.createOrUpdateCategory(category);
    }
  }
}

/// The first account of a new household, in the currency of the device's
/// country.
TransactionWallet defaultWallet() {
  final country = WidgetsBinding.instance.platformDispatcher.locale.countryCode;
  return TransactionWallet(
    walletPk: "0",
    name: "default-account-name".tr(),
    dateCreated: DateTime.now(),
    order: 0,
    currency: currenciesJSON.entries
            .where((c) => country != null && c.value["CountryCode"] == country)
            .firstOrNull
            ?.key ??
        'usd',
    decimals: 2,
  );
}
