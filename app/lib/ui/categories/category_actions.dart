import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/ledgerActions.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/menu.dart';
import 'package:cashew_selfhosted/ui/parts/notice.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/record/record_page.dart' show CategoryGrid;
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

/// What can be done with a whole category. Every step first says what it will
/// change. With [before] the unsaved form is written in the same command.
class CategoryActions {
  CategoryActions(this.context, this.category, {this.before})
      : ledger = Ledger.read(context);

  final BuildContext context;
  final TransactionCategory category;
  final Future<void> Function()? before;
  final Ledger ledger;

  bool get hasOthers => ledger
      .mainCategories(income: category.income)
      .any((c) => c.categoryPk != category.categoryPk);

  /// A category with its own subcategories cannot go inside another one.
  bool get canNest =>
      hasOthers &&
      !ledger.categories.any((c) => c.mainCategoryPk == category.categoryPk);

  int get _count => ledger.transactions
      .where((t) =>
          t.categoryFk == category.categoryPk && ledger.pairOf(t) == null)
      .length;

  List<UiMenuItem> get menu => [
        UiMenuItem('ui-edit'.tr(), () => UiGo.category(context, category),
            icon: Icons.edit_outlined),
        if (hasOthers)
          UiMenuItem('ui-merge-category'.tr(), merge,
              detail: 'ui-merge-category-about'.tr(),
              icon: Icons.merge_rounded),
        if (canNest)
          UiMenuItem('ui-make-sub'.tr(), nest,
              icon: Icons.subdirectory_arrow_right_rounded),
        UiMenuItem(
            (category.income ? 'ui-make-expense' : 'ui-make-income').tr(),
            changeType,
            icon: Icons.swap_vert_rounded),
        UiMenuItem('ui-to-archive'.tr(), archive,
            detail: 'ui-can-return'.tr(), icon: Icons.archive_outlined),
        UiMenuItem('ui-delete'.tr(), delete,
            detail: 'ui-with-transactions'.tr(),
            icon: Icons.delete_outline_rounded),
      ];

  Future<bool> _run(Future<void> Function() command, String done) => uiCommit(
      context,
      () => database.transaction(() async {
            await before?.call();
            await command();
          }),
      done: done.tr());

  /// The row as it is now: [before] may just have changed it.
  Future<TransactionCategory> _now() =>
      database.getCategoryInstance(category.categoryPk);

  Future<TransactionCategory?> _pick(String title) =>
      showUiSheet<TransactionCategory>(
        context,
        title: title.tr(),
        builder: (sheet) => CategoryGrid(
            income: category.income,
            except: category.categoryPk,
            onPick: (c) => Navigator.pop(sheet, c)),
      );

  Future<bool> merge() async {
    final to = await _pick('ui-merge-with');
    if (to == null || !context.mounted) return false;
    final sure = await askUi(context,
        title: '${category.name} → ${to.name}',
        message: 'ui-merge-category-q'.tr(args: [to.name, category.name]),
        confirm: 'ui-merge'.tr());
    if (sure != true || !context.mounted) return false;
    return _run(
        () async => await database.mergeAndDeleteCategory(await _now(), to),
        'ui-merged');
  }

  Future<bool> nest() async {
    final to = await _pick('ui-make-sub-in');
    if (to == null || !context.mounted) return false;
    final sure = await askUi(context,
        title: '${category.name} → ${to.name}',
        message: 'ui-make-sub-q'.tr(args: [to.name]),
        confirm: 'ui-make-sub'.tr());
    if (sure != true || !context.mounted) return false;
    return _run(
        () async =>
            await database.makeMainCategoryIntoSubcategory(await _now(), to),
        'ui-saved');
  }

  /// True when nothing stands against changing the type.
  Future<bool> askType() async {
    final count = ledger.transactions
        .where((t) =>
            t.categoryFk == category.categoryPk &&
            !isLoanRecord(t) &&
            ledger.pairOf(t) == null)
        .length;
    if (count == 0) return true;
    return await askUi(context,
            title:
                (category.income ? 'ui-make-expense' : 'ui-make-income').tr(),
            message: 'ui-change-type-q'.tr(args: ['$count']),
            confirm: 'ui-change-type'.tr()) ==
        true;
  }

  Future<bool> changeType() async {
    if (!await askType() || !context.mounted) return false;
    return _run(
        () => changeCategoryType(category.categoryPk, income: !category.income),
        'ui-saved');
  }

  Future<bool> archive() async {
    final sure = await askUi(context,
        title: 'ui-to-archive-q'.tr(args: [category.name]),
        message: 'ui-archive-category'.tr(),
        confirm: 'ui-to-archive'.tr());
    if (sure != true || !context.mounted) return false;
    return _archive();
  }

  Future<bool> _archive() => _run(
      () async => await database.archiveCategory(await _now()), 'ui-archived');

  Future<bool> delete() async {
    final count = _count;
    final loans = ledger.transactions
        .any((t) => t.categoryFk == category.categoryPk && isLoanRecord(t));
    final archive = await askUi(
      context,
      title: 'ui-delete-one'.tr(args: [category.name]),
      message: count == 0
          ? 'ui-delete-category-empty'.tr()
          : [
              'ui-delete-category-n'.tr(args: ['$count']),
              if (loans) 'ui-delete-category-loans'.tr(),
              'ui-delete-category-about'.tr(),
            ].join(' '),
      confirm: 'ui-to-archive'.tr(),
      alternative: 'ui-delete-anyway'.tr(),
    );
    if (archive == null || !context.mounted) return false;
    if (archive) return _archive();
    return uiCommit(context, () async {
      await deleteUnusedFiles(await deleteCategoryWithAll(category));
    }, done: 'ui-deleted'.tr());
  }
}

Future<bool> returnCategory(BuildContext context, TransactionCategory c) =>
    uiCommit(
        context,
        () => database
            .transaction(() => database.unarchiveCategory(c.categoryPk)),
        done: 'ui-unarchived'.tr());
