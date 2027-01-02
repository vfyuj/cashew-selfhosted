import 'package:cashew_selfhosted/struct/currencyFunctions.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every member of a household converts with the table of its server, so the
/// same transaction gives the same number everywhere. See docs/server/rates.md.
void main() {
  Map<String, dynamic> served(Map<String, dynamic> rates) =>
      {'cachedCurrencyExchange': rates};

  test('a currency has the rate the server gave', () {
    expect(
        getCurrencyExchangeRate('rub',
            appStateSettingsPassed: served({'rub': 80.4})),
        80.4);
  });

  test('a currency without a rate counts one for one', () {
    for (final key in [null, '', 'zzz']) {
      expect(getCurrencyExchangeRate(key, appStateSettingsPassed: served({})), 1);
    }
  });
}
