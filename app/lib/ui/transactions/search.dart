import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/field.dart';
import 'package:cashew_selfhosted/ui/parts/rows.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:cashew_selfhosted/ui/transactions/filter.dart';
import 'package:cashew_selfhosted/ui/transactions/transactions.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

/// Looks through every transaction by title, category, account and amount.
class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  static const _recentKey = 'recentSearches';
  final _text = TextEditingController();
  List<String> _recent = sharedPreferences.getStringList(_recentKey) ?? [];

  String get _query => _text.text.trim().toLowerCase();

  /// A search is worth remembering once it led somewhere.
  void _remember() {
    final text = _text.text.trim();
    if (text.isEmpty) return;
    _recent = [text, ..._recent.where((x) => x != text)].take(5).toList();
    sharedPreferences.setStringList(_recentKey, _recent);
  }

  static bool _has(Ledger ledger, Transaction t, String query) {
    final amount = t.amount.abs();
    return [
      ledger.titleOf(t),
      ledger.categoryOf(t)?.name ?? '',
      ledger.subcategoryOf(t)?.name ?? '',
      ledger.walletsByPk[t.walletFk]?.name ?? '',
      '$amount',
      '$amount'.replaceAll('.', ','),
      ledger.money(amount, currency: ledger.currencyOf(t.walletFk)),
    ].any((text) =>
        text.toLowerCase().replaceAll(nbsp, ' ').contains(query) ||
        text.replaceAll(nbsp, '').contains(query));
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([_text, transactionFilter]),
        builder: (context, _) {
          final ledger = Ledger.of(context), filter = transactionFilter;
          final chips = filter.chips(ledger, search: true);
          final asked = _query.isNotEmpty || chips.isNotEmpty;
          final found = !asked
              ? const <Transaction>[]
              : [
                  for (final t in ledger.transactions)
                    if ((filter.status != null || !t.skipPaid) &&
                        filter.matches(ledger, t) &&
                        (_query.isEmpty || _has(ledger, t, _query)))
                      t
                ];
          return UiLayer(
            fills: true,
            top: Row(children: [
              Expanded(
                child: UiField(
                  controller: _text,
                  hint: 'ui-find-hint'.tr(),
                  autofocus: true,
                  maxLines: 1,
                  radius: 28,
                  action: TextInputAction.search,
                  onSubmitted: (_) => _remember(),
                ),
              ),
              const SizedBox(width: 6),
              UiPress(
                onTap: () => showFilters(context, filter),
                label: 'ui-filters'.tr(),
                radius: 30,
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                      color: Colors.white, shape: BoxShape.circle),
                  child: FilterIcon(chips.length),
                ),
              ),
            ]),
            child: ListView.builder(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(0, 8, 0, 20),
              itemCount: found.length + 2,
              itemBuilder: (context, i) {
                if (i == 0) return FilterChips(chips);
                if (i == found.length + 1) {
                  return found.isNotEmpty
                      ? const SizedBox(height: 10)
                      : asked
                          ? UiNothing('ui-not-found'.tr(), picture: 'no-search')
                          : _recentBox();
                }
                return _found(ledger, found, i - 1);
              },
            ),
          );
        },
      );

  Widget _recentBox() => _recent.isEmpty
      ? const SizedBox.shrink()
      : UiBox(title: 'ui-recent-searches'.tr(), children: [
          for (final text in _recent)
            UiRow(
              title: text,
              onTap: () => _text.value = TextEditingValue(
                  text: text,
                  selection: TextSelection.collapsed(offset: text.length)),
            ),
        ]);

  /// One box drawn row by row, so that a thousand matches stay cheap.
  Widget _found(Ledger ledger, List<Transaction> found, int i) {
    final first = i == 0, last = i == found.length - 1, t = found[i];
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 8),
      padding: EdgeInsets.fromLTRB(16, first ? 16 : 0, 16, last ? 10 : 0),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(first ? UiShape.boxRadius : 0),
          bottom: Radius.circular(last ? UiShape.boxRadius : 0),
        ),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (first)
          Row(children: [
            Expanded(
              child: Text('ui-found'.tr(args: ['${found.length}']),
                  style: UiText.boxTitle),
            ),
            Text(
                ledger
                    .money(found.fold(0.0, (sum, t) => sum + ledger.inMain(t))),
                style: UiText.style(15, color: UiColors.muted)),
          ]),
        TransactionRow(t, onTap: () {
          _remember();
          UiGo.transaction(context, t);
        }),
      ]),
    );
  }
}
