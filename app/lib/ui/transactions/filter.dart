import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/ledgerActions.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/date_wheel.dart';
import 'package:cashew_selfhosted/ui/parts/field.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/record/draft.dart' show RecordKind;
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

enum PaymentStatus { paid, unpaid, skipped }

/// What the list and the search are narrowed to. One filter serves both.
class TransactionFilter extends ChangeNotifier {
  RecordKind? kind;
  String? account;
  Set<String> categories = {}, subcategories = {};
  PaymentStatus? status;
  double min = 0, max = 0;
  DateTime? from, to;

  bool get hasPeriod => from != null || to != null;

  void change(VoidCallback edit) {
    edit();
    notifyListeners();
  }

  void reset() => change(() {
        kind = account = status = from = to = null;
        min = max = 0;
        categories = {};
        subcategories = {};
      });

  void setKind(Ledger ledger, RecordKind? next) => change(() {
        kind = next;
        // Chosen categories of the other direction would hide everything.
        categories.removeWhere((pk) =>
            next == RecordKind.transfer ||
            ledger.categoriesByPk[pk]?.income != (next == RecordKind.income));
        _dropOrphans(ledger);
      });

  void toggleCategory(Ledger ledger, String pk) => change(() {
        if (!categories.remove(pk)) categories.add(pk);
        _dropOrphans(ledger);
      });

  void _dropOrphans(Ledger ledger) => subcategories.removeWhere(
      (pk) => !categories.contains(ledger.categoriesByPk[pk]?.mainCategoryPk));

  bool inPeriod(DateTime date) =>
      (from == null || !date.isBefore(DateUtils.dateOnly(from!))) &&
      (to == null || date.isBefore(DateTime(to!.year, to!.month, to!.day + 1)));

  bool matches(Ledger ledger, Transaction t) {
    final sum = ledger.inMain(t).abs();
    // Subcategories narrow only the category they belong to.
    final narrowed = subcategories
        .any((pk) => ledger.categoriesByPk[pk]?.mainCategoryPk == t.categoryFk);
    return switch (kind) {
          null => true,
          RecordKind.transfer =>
            ledger.isCorrection(t) || ledger.pairOf(t) != null,
          final kind =>
            !ledger.isCorrection(t) && t.income == (kind == RecordKind.income),
        } &&
        (account == null || t.walletFk == account) &&
        (categories.isEmpty || categories.contains(t.categoryFk)) &&
        (!narrowed || subcategories.contains(t.subCategoryFk)) &&
        (min <= 0 || sum >= min - .004) &&
        (max <= 0 || sum <= max + .004) &&
        inPeriod(t.dateCreated) &&
        switch (status) {
          null => true,
          PaymentStatus.paid => !isDue(t) && !t.skipPaid,
          PaymentStatus.unpaid => isDue(t),
          PaymentStatus.skipped => t.skipPaid,
        };
  }

  String period(Ledger ledger) => from != null && to != null
      ? '${ledger.dayOf(from!)} – ${ledger.dayOf(to!)}'
      : from != null
          ? 'ui-range-from'.tr(args: [ledger.dayInside(from!)])
          : 'ui-range-to'.tr(args: [ledger.dayInside(to!)]);

  /// Everything that is on, with what a tap takes off. The page shows expenses,
  /// income and the period in places of their own, so only the search repeats
  /// them.
  List<(String, VoidCallback)> chips(Ledger ledger, {bool search = false}) => [
        if (kind != null && (search || kind == RecordKind.transfer))
          (
            kindName(kind!),
            () => setKind(ledger, null),
          ),
        if (hasPeriod && search)
          (period(ledger), () => change(() => from = to = null)),
        if (min > 0 || max > 0)
          (
            [
              if (min > 0) '${'ui-from-sum'.tr()} ${ledger.money(min)}',
              if (max > 0) '${'ui-to-sum'.tr()} ${ledger.money(max)}',
            ].join(' '),
            () => change(() => min = max = 0)
          ),
        if (account != null)
          (
            ledger.walletsByPk[account]?.name ?? '',
            () => change(() => account = null)
          ),
        for (final pk in categories)
          (
            ledger.categoriesByPk[pk]?.name ?? '',
            () => toggleCategory(ledger, pk)
          ),
        for (final pk in subcategories)
          (
            ledger.categoriesByPk[pk]?.name ?? '',
            () => change(() => subcategories.remove(pk))
          ),
        if (status != null)
          (statusName(status!), () => change(() => status = null)),
      ];

  static String kindName(RecordKind kind) => switch (kind) {
        RecordKind.expense => 'ui-expenses'.tr(),
        RecordKind.income => 'ui-income'.tr(),
        RecordKind.transfer => 'ui-transfers'.tr(),
      };
  static String statusName(PaymentStatus status) =>
      'ui-status-${status.name}'.tr();
}

/// The filters that are on, each with a cross.
class FilterChips extends StatelessWidget {
  const FilterChips(this.chips, {super.key});

  final List<(String, VoidCallback)> chips;

  @override
  Widget build(BuildContext context) => chips.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          child: Wrap(spacing: 6, runSpacing: 6, children: [
            for (final (name, off) in chips)
              UiPress(
                onTap: off,
                label: '$name. ${'ui-remove'.tr()}',
                child: Container(
                  constraints: const BoxConstraints(minHeight: 40),
                  padding: const EdgeInsets.fromLTRB(14, 6, 10, 6),
                  decoration: BoxDecoration(
                      color: Colors.black,
                      borderRadius: BorderRadius.circular(20)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Flexible(
                        child: Text(name,
                            style: UiText.style(15, color: Colors.white))),
                    const SizedBox(width: 6),
                    const Icon(Icons.close_rounded,
                        size: 18, color: Colors.white),
                  ]),
                ),
              ),
          ]),
        );
}

Future<void> showFilters(BuildContext context, TransactionFilter filter) =>
    showUiSheet<void>(
      context,
      title: 'ui-filters'.tr(),
      builder: (sheet) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilterForm(filter),
          const SizedBox(height: 20),
          UiAction('ui-show'.tr(), onTap: () => Navigator.pop(sheet)),
          const SizedBox(height: 4),
          UiQuietAction('ui-reset'.tr(), onTap: () {
            filter.reset();
            Navigator.pop(sheet);
          }),
        ],
      ),
    );

/// The two filters in everyday use, always open on a wide page.
class FilterBox extends StatelessWidget {
  const FilterBox(this.filter, {super.key});

  final TransactionFilter filter;

  @override
  Widget build(BuildContext context) => UiBox(children: [
        FilterForm(filter, short: true),
        const SizedBox(height: 8),
      ]);
}

/// Every filter at once. Changes apply as they are made.
class FilterForm extends StatefulWidget {
  const FilterForm(this.filter, {super.key, this.short = false});

  final TransactionFilter filter;

  /// Only the accounts and the categories.
  final bool short;

  @override
  State<FilterForm> createState() => _FilterFormState();
}

class _FilterFormState extends State<FilterForm> {
  late final _min = TextEditingController(text: _text(widget.filter.min));
  late final _max = TextEditingController(text: _text(widget.filter.max));

  static String _text(double x) =>
      x <= 0 ? '' : NumberFormat('0.########', uiLanguage).format(x);
  static double _sum(String text) =>
      double.tryParse(text.replaceAll(',', '.').replaceAll(' ', '')) ?? 0;

  @override
  void dispose() {
    _min.dispose();
    _max.dispose();
    super.dispose();
  }

  Widget _title(String text, {bool first = false}) => Padding(
        padding: EdgeInsets.fromLTRB(2, first ? 0 : 18, 2, 10),
        child:
            Semantics(header: true, child: Text(text, style: UiText.boxTitle)),
      );

  Widget _chips(List<(String, bool, VoidCallback)> chips) =>
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final (name, on, tap) in chips)
          UiChip(name, selected: on, onTap: tap),
      ]);

  Widget _pictures(List<TransactionCategory> categories,
          bool Function(String) isOn, ValueChanged<String> onTap) =>
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final c in categories)
          UiPress(
            onTap: () => onTap(c.categoryPk),
            selected: isOn(c.categoryPk),
            radius: 24,
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.fromLTRB(8, 6, 14, 6),
              decoration: BoxDecoration(
                color: isOn(c.categoryPk) ? Colors.black : UiColors.page,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                UiPicture(asset: c.iconName, emoji: c.emojiIconName, size: 28),
                const SizedBox(width: 7),
                Flexible(
                  child: Text(c.name,
                      style: UiText.style(15,
                          color: isOn(c.categoryPk)
                              ? Colors.white
                              : Colors.black)),
                ),
              ]),
            ),
          ),
      ]);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.filter,
        builder: (context, _) {
          final ledger = Ledger.of(context), filter = widget.filter;
          final shown = [
            for (final c in ledger.categories)
              if (c.mainCategoryPk == null &&
                  c.categoryPk != '0' &&
                  c.income == (filter.kind == RecordKind.income))
                c
          ]..sort((a, b) => _archived(ledger, a) - _archived(ledger, b));
          final subs = [
            for (final c in shown)
              if (filter.categories.contains(c.categoryPk))
                ...ledger.subcategoriesOf(c)
          ];
          Future<void> pick(bool start) async {
            final now = start ? filter.from : filter.to;
            final day = await pickUiDate(context,
                title: 'ui-range'.tr(),
                initial: now ?? DateUtils.dateOnly(ledger.now),
                now: ledger.now);
            if (day == null) return;
            filter.change(() {
              start ? filter.from = day : filter.to = day;
              final (a, b) = (filter.from, filter.to);
              if (a != null && b != null && b.isBefore(a)) {
                filter
                  ..from = b
                  ..to = a;
              }
            });
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!widget.short) ...[
                _title('ui-kind'.tr()),
                _chips([
                  for (final kind in RecordKind.values)
                    (
                      TransactionFilter.kindName(kind),
                      filter.kind == kind,
                      () => filter.setKind(
                          ledger, filter.kind == kind ? null : kind)
                    )
                ]),
                _title('ui-range'.tr()),
                _chips([
                  (
                    'ui-range-from'.tr(args: [
                      filter.from == null ? '…' : ledger.dayInside(filter.from!)
                    ]),
                    filter.from != null,
                    () => pick(true)
                  ),
                  (
                    'ui-range-to'.tr(args: [
                      filter.to == null ? '…' : ledger.dayInside(filter.to!)
                    ]),
                    filter.to != null,
                    () => pick(false)
                  ),
                ]),
                _title(
                    '${'ui-amount'.tr()}, ${Ledger.symbolOf(ledger.mainCurrency)}'),
                Row(children: [
                  for (final (i, (hint, text)) in [
                    ('ui-from-sum'.tr(), _min),
                    ('ui-to-sum'.tr(), _max),
                  ].indexed) ...[
                    if (i > 0) const SizedBox(width: 6),
                    Expanded(
                      child: UiField(
                        controller: text,
                        hint: hint,
                        color: UiColors.page,
                        maxLines: 1,
                        keyboard: const TextInputType.numberWithOptions(
                            decimal: true),
                        onChanged: (value) => filter.change(() => i == 0
                            ? filter.min = _sum(value)
                            : filter.max = _sum(value)),
                      ),
                    ),
                  ],
                ]),
              ],
              _title('ui-account'.tr(), first: widget.short),
              _chips([
                for (final w in ledger.allAccounts)
                  (
                    w.name,
                    filter.account == w.walletPk,
                    () => filter.change(() => filter.account =
                        filter.account == w.walletPk ? null : w.walletPk)
                  )
              ]),
              if (filter.kind != RecordKind.transfer) ...[
                _title('ui-categories'.tr()),
                _pictures(shown, filter.categories.contains,
                    (pk) => filter.toggleCategory(ledger, pk)),
              ],
              if (subs.isNotEmpty) ...[
                _title('ui-subcategories'.tr()),
                _pictures(
                    subs,
                    filter.subcategories.contains,
                    (pk) => filter.change(() {
                          if (!filter.subcategories.remove(pk)) {
                            filter.subcategories.add(pk);
                          }
                        })),
              ],
              if (!widget.short) ...[
                _title('ui-payment'.tr()),
                _chips([
                  for (final status in PaymentStatus.values)
                    (
                      TransactionFilter.statusName(status),
                      filter.status == status,
                      () => filter.change(() => filter.status =
                          filter.status == status ? null : status)
                    )
                ]),
              ],
            ],
          );
        },
      );

  static int _archived(Ledger ledger, TransactionCategory c) =>
      ledger.archivedCategories.containsKey(c.categoryPk) ? 1 : 0;
}
