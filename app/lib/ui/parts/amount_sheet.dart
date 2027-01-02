import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/calculator.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

/// The typed expression, large, and its result under it.
class AmountDisplay extends StatelessWidget {
  const AmountDisplay(this.input, this.currency,
      {super.key, required this.decimals});

  final CalculatorInput input;
  final String currency;
  final int decimals;

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context);
    final symbol = Ledger.symbolOf(currency);
    final text = input.text;
    final shown = input.isExpression
        ? text
        : '${text.isEmpty ? '0' : _grouped(text, ledger.locale)}$nbsp$symbol';
    return Semantics(
      liveRegion: true,
      label: ledger.money(input.value(decimals: decimals), currency: currency),
      excludeSemantics: true,
      child: MediaQuery.withNoTextScaling(
        child: Column(children: [
          SizedBox(
            height: 64,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(shown,
                  style: UiText.style(64,
                      height: 1,
                      tracking: -.04,
                      color: text.isEmpty ? const Color(0xff9a9a9a) : null)),
            ),
          ),
          SizedBox(
            height: 22,
            child: input.isExpression
                ? Text(
                    '= ${ledger.money(input.value(decimals: decimals), currency: currency)}',
                    style: UiText.style(14, color: UiColors.muted))
                : null,
          ),
        ]),
      ),
    );
  }

  static String _grouped(String text, String locale) {
    if (text.startsWith('−')) return '−${_grouped(text.substring(1), locale)}';
    final parts = text.split(CalculatorInput.separator);
    final whole = NumberFormat.decimalPattern(locale)
        .format(int.tryParse(parts[0]) ?? 0)
        .replaceAll(RegExp('[ \u202f]'), nbsp);
    return [whole, ...parts.skip(1)].join(CalculatorInput.separator);
  }
}

/// Asks for one sum. [note] says what it means while it is being typed. With
/// several [currencies] the person also chooses the one it is in, and the sum
/// is converted when they change their mind. Null means it was dismissed.
Future<(double, String)?> askAmount(
  BuildContext context, {
  String? title,
  double initial = 0,
  bool signed = false,
  required String currency,
  List<String> currencies = const [],
  Color color = UiColors.mint,
  String Function(double amount, String currency)? note,
  String? action,
}) {
  var chosen = currency;
  final ledger = Ledger.read(context);
  int decimals() => ledger.digitsOf(chosen) < 2 ? 2 : ledger.digitsOf(chosen);
  var input = CalculatorInput.of(initial,
      decimals: decimals(), signed: signed);
  return showUiSheet<(double, String)>(
    context,
    title: title,
    builder: (_) => StatefulBuilder(builder: (context, setState) {
      void done() => Navigator.pop(
          context, (input.value(decimals: decimals()), chosen));
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 10),
          AmountDisplay(input, chosen, decimals: decimals()),
          if (note != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(note(input.value(decimals: decimals()), chosen),
                  textAlign: TextAlign.center,
                  style: UiText.style(14, color: UiColors.muted)),
            ),
          if (currencies.length > 1)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final c in currencies)
                    UiChip(Ledger.symbolOf(c),
                        selected: c == chosen,
                        onTap: () => setState(() {
                              final value = input.value(decimals: decimals());
                              final converted = ledger.convert(value, chosen, c);
                              chosen = c;
                              input = CalculatorInput.of(converted,
                                  decimals: ledger.digitsOf(c),
                                  signed: signed);
                            })),
                ],
              ),
            ),
          const SizedBox(height: 8),
          UiKeypad(
            input: input,
            color: color,
            decimals: decimals(),
            onChanged: (next) => setState(() => input = next),
            onDone: done,
          ),
          const SizedBox(height: 10),
          UiAction(action ?? 'done'.tr(), onTap: done),
        ],
      );
    }),
  );
}
