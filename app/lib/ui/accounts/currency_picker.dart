import 'package:cashew_selfhosted/struct/currencyFunctions.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/field.dart';
import 'package:cashew_selfhosted/ui/parts/rows.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

String currencyName(String code) =>
    '${currenciesJSON[code]?['Currency'] ?? code.toUpperCase()}';

/// Hundreds of currencies with a search. Those of the household come first.
Future<String?> pickCurrency(BuildContext context, String selected) =>
    showUiSheet<String>(context,
        title: 'ui-currency'.tr(), builder: (_) => _Currencies(selected));

class _Currencies extends StatefulWidget {
  const _Currencies(this.selected);

  final String selected;

  @override
  State<_Currencies> createState() => _CurrenciesState();
}

class _CurrenciesState extends State<_Currencies> {
  static const _common = ['eur', 'usd', 'gbp', 'rub', 'uah', 'cny', 'btc'];
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _matches(String code, String query) {
    final info = currenciesJSON[code];
    return code.startsWith(query) ||
        info is Map &&
            [info['Currency'], info['CountryName'], info['Symbol']]
                .any((text) => '${text ?? ''}'.toLowerCase().contains(query));
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final codes = {
      widget.selected,
      for (final w in Ledger.of(context).accounts) w.currency ?? 'usd',
      ..._common,
      ...currenciesJSON.keys.cast<String>(),
    }.where((c) =>
        currenciesJSON[c] is Map && (query.isEmpty || _matches(c, query)));
    final found = codes.toList();
    return Column(children: [
      UiField(
          controller: _search,
          hint: 'ui-currency-hint'.tr(),
          color: UiColors.page,
          maxLines: 1,
          onChanged: (_) => setState(() {})),
      const SizedBox(height: 8),
      SizedBox(
        height: 380,
        child: found.isEmpty
            ? SingleChildScrollView(
                child: UiNothing('ui-nothing-found'.tr(), picture: 'no-search'))
            : ListView.builder(
                itemCount: found.length,
                itemBuilder: (context, i) {
                  final code = found[i], symbol = Ledger.symbolOf(code);
                  return UiRow(
                    title: currencyName(code),
                    subtitle: [
                      code.toUpperCase(),
                      if (currenciesJSON[code]['CountryName']
                          case final String country when code != 'eur')
                        country,
                    ].join(', '),
                    trailing: code == widget.selected
                        ? const Icon(Icons.check_rounded)
                        : symbol == code.toUpperCase()
                            ? null
                            : Text(symbol, style: UiText.row),
                    onTap: () => Navigator.pop(context, code),
                  );
                },
              ),
      ),
    ]);
  }
}
