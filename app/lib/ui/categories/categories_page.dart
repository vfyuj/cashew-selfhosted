import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/categoryEnvelopes.dart'
    show balanceCorrectionCategoryPk;
import 'package:cashew_selfhosted/struct/ledgerActions.dart';
import 'package:cashew_selfhosted/ui/categories/category_actions.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/menu.dart';
import 'package:cashew_selfhosted/ui/parts/notice.dart';
import 'package:cashew_selfhosted/ui/parts/rows.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/record/draft.dart' show uiCount;
import 'package:cashew_selfhosted/ui/shell.dart';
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

  /// The order just made by hand, until it is saved.
  List<TransactionCategory>? _moved;

  Future<void> _move(
      Ledger ledger, List<TransactionCategory> shown, int from, int to) async {
    final next = [...shown];
    next.insert(to, next.removeAt(from));
    setState(() => _moved = next);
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
    final shown = _moved ?? ledger.mainCategories(income: _income);
    final archive = ledger.categories.any((c) => _isArchived(ledger, c));
    return UiLayer(
      white: true,
      title: 'ui-categories'.tr(),
      rare: [
        if (archive)
          UiRare(Icons.archive_outlined,
              text: 'ui-archive'.tr(),
              label: 'ui-archive'.tr(),
              onTap: _showArchive),
      ],
      dock: UiSegments(
        labels: ['ui-expenses'.tr(), 'ui-income'.tr()],
        index: _income ? 1 : 0,
        color: _income ? UiColors.mint : UiColors.peach,
        onChanged: (i) => setState(() {
          _income = i == 1;
          _moved = null;
        }),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NewRow('ui-new-category'.tr(),
              onTap: () => UiGo.newCategory(context, income: _income)),
          if (shown.isEmpty) UiNothing('ui-no-categories'.tr()),
          UiReorder(
            onMove: (from, to) => _move(ledger, shown, from, to),
            children: [
              for (final (i, c) in shown.indexed)
                Row(key: ValueKey(c.categoryPk), children: [
                  Expanded(
                    child: UiRow(
                      leading: CategoryDisc(c),
                      title: c.name,
                      subtitle: switch (ledger.subcategoriesOf(c).length) {
                        0 => null,
                        final n => uiCount('ui-subcategories-n', n),
                      },
                      onTap: () => UiGo.category(context, c),
                    ),
                  ),
                  RowDots(c.name,
                      onTap: () => showUiMenu(
                          context, c.name, CategoryActions(context, c).menu)),
                  UiGrip(i),
                ]),
            ],
          ),
        ],
      ),
    );
  }

  bool _isArchived(Ledger ledger, TransactionCategory c) =>
      c.mainCategoryPk == null &&
      c.income == _income &&
      c.categoryPk != balanceCorrectionCategoryPk &&
      ledger.archivedCategories.containsKey(c.categoryPk);

  void _showArchive() => showUiSheet<void>(
        context,
        title: 'ui-archive'.tr(),
        builder: (sheet) {
          final ledger = Ledger.of(sheet);
          return Column(children: [
            for (final c in ledger.categories)
              if (_isArchived(ledger, c))
                UiRow(
                  leading: CategoryDisc(c),
                  title: c.name,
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
