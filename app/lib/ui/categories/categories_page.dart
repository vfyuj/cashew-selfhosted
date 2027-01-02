import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/categoryEnvelopes.dart'
    show balanceCorrectionCategoryPk;
import 'package:cashew_selfhosted/struct/ledgerActions.dart';
import 'package:cashew_selfhosted/ui/categories/category_actions.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/notice.dart';
import 'package:cashew_selfhosted/ui/parts/rows.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/record/draft.dart' show uiCount;
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:cashew_selfhosted/ui/parts/wide.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

/// Categories of one direction in the order they have everywhere.
class CategoriesPage extends StatefulWidget {
  const CategoriesPage({super.key, this.income = false});

  final bool income;

  @override
  State<CategoriesPage> createState() => _CategoriesPageState();
}

class _CategoriesPageState extends State<CategoriesPage> {
  late bool _income = widget.income;

  /// The order just made by hand on one side, until it is saved.
  (bool, List<TransactionCategory>)? _moved;

  Future<void> _move(Ledger ledger, bool income,
      List<TransactionCategory> shown, int from, int to) async {
    final next = [...shown];
    next.insert(to, next.removeAt(from));
    setState(() => _moved = (income, next));
    final places = {for (final c in shown) c.categoryPk};
    final moved = next.iterator;
    await uiCommit(
        context,
        () => orderCategories([
              // The others keep the places they had between these.
              for (final c in ledger.categories)
                if (c.mainCategoryPk == null)
                  places.contains(c.categoryPk)
                      ? (moved..moveNext()).current
                      : c,
            ]));
    if (mounted) setState(() => _moved = null);
  }

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context);
    // The switch of the phone becomes two columns.
    final page = UiPlace.of(context) == UiPlace.page;
    final archive = ledger.categories
        .any((c) => (page || c.income == _income) && _isArchived(ledger, c));
    return UiLayer(
      white: true,
      title: 'ui-categories'.tr(),
      rare: [
        if (archive)
          UiRare(Icons.archive_outlined,
              text: 'ui-archive'.tr(),
              label: 'ui-archive'.tr(),
              onTap: () => _showArchive(both: page)),
      ],
      dock: page
          ? null
          : UiSegments(
              labels: ['ui-expenses'.tr(), 'ui-income'.tr()],
              index: _income ? 1 : 0,
              color: _income ? UiColors.mint : UiColors.peach,
              onChanged: (i) => setState(() => _income = i == 1),
            ),
      child: page
          ? UiMasonry(children: [
              for (final income in const [false, true])
                UiBox(
                    title: (income ? 'ui-income' : 'ui-expenses').tr(),
                    children: [
                      LayoutBuilder(
                          builder: (context, box) => _list(ledger, income,
                              icons: box.maxWidth >=
                                  MediaQuery.textScalerOf(context).scale(410))),
                    ]),
            ])
          : _list(ledger, _income, icons: false),
    );
  }

  /// The actions of a row in the order of their icons. Editing is the tap on
  /// the row itself.
  static const _slots = [
    [Icons.merge_rounded],
    [Icons.subdirectory_arrow_right_rounded],
    [Icons.swap_vert_rounded],
    [Icons.archive_outlined],
    [Icons.delete_outline_rounded],
  ];

  Widget _list(Ledger ledger, bool income, {required bool icons}) {
    final shown = _moved?.$1 == income
        ? _moved!.$2
        : ledger.mainCategories(income: income);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NewRow('ui-new-category'.tr(),
            onTap: () => UiGo.newCategory(context, income: income)),
        if (shown.isEmpty) UiNothing('ui-no-categories'.tr()),
        UiReorder(
          onMove: (from, to) => _move(ledger, income, shown, from, to),
          children: [
            for (final (i, c) in shown.indexed)
              Row(key: ValueKey(c.categoryPk), children: [
                Expanded(
                  child: UiRow(
                    leading: CategoryDisc(c),
                    title: c.name,
                    subtitle: _count(ledger, c),
                    onTap: () => UiGo.category(context, c),
                  ),
                ),
                RowActions(c.name, CategoryActions(context, c).menu,
                    slots: _slots, icons: icons),
                UiGrip(i),
              ]),
          ],
        ),
        // It has no place of its own in the order and cannot be deleted.
        if (ledger.correctionCategory case final c? when !income)
          UiRow(
            leading: CategoryDisc(c),
            title: c.name,
            subtitle: _count(ledger, c),
            onTap: () => UiGo.category(context, c),
          ),
      ],
    );
  }

  String _count(Ledger ledger, TransactionCategory c) =>
      uiCount('ui-n-transactions', ledger.transactionsIn(c.categoryPk));

  bool _isArchived(Ledger ledger, TransactionCategory c) =>
      c.mainCategoryPk == null &&
      c.categoryPk != balanceCorrectionCategoryPk &&
      ledger.archivedCategories.containsKey(c.categoryPk);

  void _showArchive({required bool both}) => showUiSheet<void>(
        context,
        title: 'ui-archive'.tr(),
        builder: (sheet) {
          final ledger = Ledger.of(sheet);
          return Column(children: [
            for (final c in ledger.categories)
              if ((both || c.income == _income) && _isArchived(ledger, c))
                UiRow(
                  leading: CategoryDisc(c),
                  title: c.name,
                  subtitle: _count(ledger, c),
                  trailing: UiChip('ui-return'.tr(), onTap: () {
                    Navigator.pop(sheet);
                    returnCategory(context, c);
                  }),
                  onTap: () {
                    Navigator.pop(sheet);
                    UiGo.category(context, c);
                  },
                ),
          ]);
        },
      );
}
