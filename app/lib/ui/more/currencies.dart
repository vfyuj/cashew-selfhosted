import 'package:cashew_selfhosted/struct/currencyFunctions.dart';
import 'package:cashew_selfhosted/struct/selfHostedClient.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/ui/entry/entry.dart' show callFailure;
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/more/more.dart' show isAdmin;
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/field.dart';
import 'package:cashew_selfhosted/ui/parts/notice.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

String currencyName(String code) {
  final name = currenciesJSON[code]?['Currency'] as String?;
  return name == null || name.isEmpty ? code.toUpperCase() : name;
}

/// Five significant digits: 1.0834, 158.32, 0.0061412.
String rateText(Ledger ledger, double rate) =>
    (NumberFormat.decimalPattern(ledger.locale)..maximumSignificantDigits = 5)
        .format(rate);

/// Only the currencies this household has accounts in.
class CurrenciesPage extends StatefulWidget {
  const CurrenciesPage({super.key});

  @override
  State<CurrenciesPage> createState() => _CurrenciesPageState();
}

class _CurrenciesPageState extends State<CurrenciesPage> {
  @override
  void initState() {
    super.initState();
    getExchangeRates().then((_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _open(String code) async {
    await showUiSheet<void>(context,
        title: currencyName(code), builder: (_) => _Currency(code, page: this));
    if (mounted) setState(() {});
  }

  Future<void> _ownRate(String code) async {
    final ledger = Ledger.read(context), main = ledger.mainCurrency;
    final text = await askText(context,
        title: 'ui-for-one'.tr(args: [Ledger.symbolOf(main)]),
        hint: rateText(ledger, ledger.convert(1, main, code)),
        action: 'ui-save'.tr(),
        exact: true,
        keyboard: const TextInputType.numberWithOptions(decimal: true));
    if (text == null || !mounted) return;
    final rate = double.tryParse(
        text.replaceAll(RegExp(r'\s'), '').replaceAll(',', '.'));
    if (rate == null || rate <= 0 || !rate.isFinite) {
      uiToast(context, 'ui-not-a-rate'.tr());
      return;
    }
    // The server keeps every rate against the dollar.
    await _tell(await selfHostedSetRateOverride(
        code, rate * getCurrencyExchangeRate(main)));
  }

  Future<void> _serverRate(String code) async =>
      _tell(await selfHostedClearRateOverride(code));

  Future<void> _tell(ServerCallResult result) async {
    if (result == ServerCallResult.ok) await getExchangeRates();
    if (!mounted) return;
    uiToast(context,
        result == ServerCallResult.ok ? 'ui-saved'.tr() : callFailure(result));
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context), main = ledger.mainCurrency;
    final others = {
      for (final w in ledger.walletsByPk.values) w.currency ?? 'usd'
    }.where((c) => c != main).toList();
    final at = serverRatesFetchedAt?.toLocal();
    Widget disc(String code, Color color) =>
        UiIconDisc(letter: Ledger.symbolOf(code), color: color);
    return UiLayer(
      title: 'ui-currencies'.tr(),
      child: Column(children: [
        UiBox(title: 'ui-currency-main'.tr(), children: [
          UiRow(
            leading: disc(main, UiColors.mint),
            title: currencyName(main),
            subtitle: 'ui-as-account'.tr(
                args: [ledger.walletsByPk[ledger.mainWalletPk]?.name ?? '']),
            onTap: () => _open(main),
          ),
        ]),
        if (others.isNotEmpty)
          UiBox(
            title: 'ui-for-one'.tr(args: [Ledger.symbolOf(main)]),
            trailing: at == null ? null : ledger.dayOf(at),
            children: [
              for (final code in others)
                UiRow(
                  leading: disc(code, UiColors.peach),
                  title: currencyName(code),
                  // "Dollar" alone is the name of two dozen currencies.
                  subtitle: [
                    code.toUpperCase(),
                    if (serverRateOverrides.containsKey(code.toLowerCase()))
                      'ui-rate-own'.tr()
                  ].join(', '),
                  trailing: Text(
                      rateText(ledger, ledger.convert(1, main, code)),
                      style: UiText.bodyBold),
                  onTap: () => _open(code),
                ),
            ],
          ),
      ]),
    );
  }
}

class _Currency extends StatefulWidget {
  const _Currency(this.code, {required this.page});

  final String code;
  final _CurrenciesPageState page;

  @override
  State<_Currency> createState() => _CurrencyState();
}

class _CurrencyState extends State<_Currency> {
  Map<String, dynamic> get _all => Map<String, dynamic>.from(
      appStateSettings['currencyDecimals'] as Map? ?? const {});

  Future<void> _digits(int? digits) async {
    final all = _all;
    digits == null ? all.remove(widget.code) : all[widget.code] = digits;
    await uiSetting(widget.page.context,
        () => updateSettings('currencyDecimals', all, updateGlobalState: true));
    if (mounted) setState(() {});
  }

  void _leaveFor(VoidCallback action) {
    Navigator.pop(context);
    action();
  }

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context), code = widget.code;
    final own = _all[code];
    final shown = ledger.digitsOf(code);
    final example = NumberFormat.currency(
            locale: ledger.locale,
            symbol: Ledger.symbolOf(code),
            decimalDigits: shown)
        .format(1234.5678);
    final main = code == ledger.mainCurrency;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Text('ui-digits'.tr(), style: UiText.row)),
        Text(example, style: UiText.style(15, color: UiColors.muted)),
      ]),
      const SizedBox(height: 10),
      Wrap(spacing: 6, runSpacing: 6, children: [
        UiChip('ui-digits-by-rate'.tr(),
            selected: own == null, onTap: () => _digits(null)),
        for (final n in const [0, 1, 2, 3])
          UiChip('$n', selected: own == n, onTap: () => _digits(n)),
      ]),
      const SizedBox(height: 10),
      if (main)
        UiRow(
            title: 'ui-change-main-currency'.tr(),
            subtitle: 'ui-change-main-currency-about'.tr(),
            onTap: () => _leaveFor(() => UiGo.accounts(widget.page.context)))
      else if (isAdmin) ...[
        UiRow(
            title: 'ui-set-own-rate'.tr(),
            subtitle: 'ui-for-all-here'.tr(),
            onTap: () => _leaveFor(() => widget.page._ownRate(code))),
        if (serverRateOverrides.containsKey(code.toLowerCase()))
          UiRow(
              title: 'ui-server-rate'.tr(),
              onTap: () => _leaveFor(() => widget.page._serverRate(code))),
      ],
      const SizedBox(height: 10),
      UiAction('ui-done'.tr(), onTap: () => Navigator.pop(context)),
    ]);
  }
}
