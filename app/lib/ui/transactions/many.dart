import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/ledgerActions.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/date_wheel.dart';
import 'package:cashew_selfhosted/ui/parts/field.dart';
import 'package:cashew_selfhosted/ui/parts/menu.dart';
import 'package:cashew_selfhosted/ui/parts/notice.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/record/draft.dart';
import 'package:cashew_selfhosted/ui/record/record_page.dart';
import 'package:cashew_selfhosted/ui/record/sheets.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:drift/drift.dart' show Value;
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

/// Keys of the transactions marked in the list. Not empty turns the search bar
/// into a bar of actions.
final selectedTransactions = ValueNotifier<Set<String>>(const {});

void toggleSelected(String pk) =>
    selectedTransactions.value = selectedTransactions.value.contains(pk)
        ? selectedTransactions.value.difference({pk})
        : {...selectedTransactions.value, pk};

/// What can be done with several transactions at once.
class ManyBar extends StatelessWidget {
  const ManyBar(this.selected, {super.key});

  final Set<String> selected;

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context);
    final chosen = [
      for (final pk in selected)
        if (ledger.transaction(pk) case final t?) t
    ];
    final sum = chosen.fold(0.0, (sum, t) => sum + ledger.inMain(t)).abs();
    Widget button(IconData icon, String label, VoidCallback onTap) => Tooltip(
          message: label,
          excludeFromSemantics: true,
          child: UiPress(
            onTap: onTap,
            label: label,
            child: SizedBox(
              width: 48,
              height: 60,
              child: Icon(icon, size: 24, color: Colors.white),
            ),
          ),
        );
    return Container(
      height: 60,
      padding: const EdgeInsets.fromLTRB(18, 0, 4, 0),
      decoration: BoxDecoration(
          color: Colors.black, borderRadius: BorderRadius.circular(18)),
      child: Row(children: [
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
                'ui-selected-sum'
                    .tr(args: ['${chosen.length}', ledger.money(sum)]),
                style: UiText.style(16, bold: true, color: Colors.white)),
          ),
        ),
        button(Icons.edit_outlined, 'ui-edit'.tr(),
            () => _edit(context, ledger, chosen)),
        button(Icons.content_copy_rounded, 'ui-duplicate'.tr(),
            () => _duplicate(context, ledger, chosen)),
        button(Icons.delete_outline_rounded, 'ui-delete'.tr(),
            () => _delete(context, ledger, chosen)),
        button(Icons.close_rounded, 'ui-clear-selection'.tr(),
            () => selectedTransactions.value = const {}),
      ]),
    );
  }

  static void _edit(
      BuildContext context, Ledger ledger, List<Transaction> chosen) {
    final ordinary = chosen.every((t) => !ledger.isCorrection(t));
    final direction = {for (final t in chosen) t.income}.length == 1;
    final currencies = {for (final t in chosen) ledger.currencyOf(t.walletFk)};
    final sameCurrency =
        currencies.length == 1 && chosen.every((t) => ledger.pairOf(t) == null);
    Future<void> change(Transaction Function(Transaction) edit,
            {bool sides = false}) =>
        _change(context, ledger, chosen, edit, sides: sides);

    showUiMenu(context, uiCount('ui-edit-n', chosen.length), [
      UiMenuItem('ui-category'.tr(), () async {
        final category = await showUiSheet<TransactionCategory>(context,
            title: 'ui-category'.tr(),
            builder: (sheet) => CategoryGrid(
                income: chosen.first.income,
                onPick: (c) => Navigator.pop(sheet, c)));
        if (category == null) return;
        change((t) => t.copyWith(
            categoryFk: category.categoryPk, subCategoryFk: const Value(null)));
      },
          enabled: ordinary && direction,
          detail: ordinary && direction ? null : 'ui-same-direction'.tr()),
      UiMenuItem('ui-account'.tr(), () async {
        final account = await pickAccount(context,
            title: 'ui-account'.tr(), currency: currencies.first);
        if (account != null) change((t) => t.copyWith(walletFk: account));
      },
          enabled: sameCurrency,
          detail: sameCurrency ? null : 'ui-same-currency'.tr()),
      UiMenuItem('ui-date'.tr(), () async {
        final day = await pickUiDate(context,
            title: 'ui-date'.tr(),
            initial: chosen.first.dateCreated,
            now: ledger.now);
        if (day != null) {
          change((t) => onDay(t, day, ledger.now), sides: true);
        }
      }),
      UiMenuItem('ui-title'.tr(), () async {
        final name = await _askTitle(context);
        if (name != null) change((t) => t.copyWith(name: name));
      }),
    ]);
  }

  /// Moves [t] to [day], keeping its time. Money that has not moved yet cannot
  /// be in the balance, so a one-time record with a date ahead becomes planned.
  static Transaction onDay(Transaction t, DateTime day, DateTime now) {
    final old = t.dateCreated;
    final date = DateTime(
        day.year, day.month, day.day, old.hour, old.minute, old.second);
    final ahead =
        date.isAfter(DateTime(now.year, now.month, now.day, 23, 59, 59));
    final plans = ahead &&
        t.paid &&
        (t.type == null || t.type == TransactionSpecialType.upcoming);
    return t.copyWith(
      dateCreated: date,
      paid: plans ? false : t.paid,
      type:
          plans ? const Value(TransactionSpecialType.upcoming) : Value(t.type),
    );
  }

  static Future<void> _change(BuildContext context, Ledger ledger,
      List<Transaction> chosen, Transaction Function(Transaction) edit,
      {required bool sides}) async {
    final rows = <String, Transaction>{
      for (final t in chosen) ...{
        t.transactionPk: t,
        if (sides)
          if (ledger.pairOf(t) case final pair?) pair.transactionPk: pair,
      }
    };
    final saved = await uiCommit(
        context,
        () => database.transaction(() async {
              for (final t in rows.values) {
                await database.createOrUpdateTransaction(edit(t));
              }
            }),
        done: 'ui-changed-n'.tr(args: ['${chosen.length}']));
    if (saved) selectedTransactions.value = const {};
  }

  static Future<String?> _askTitle(BuildContext context) async {
    final text = TextEditingController();
    final name = await showUiSheet<String>(
      context,
      title: 'ui-title'.tr(),
      builder: (sheet) {
        void done() {
          if (text.text.trim().isNotEmpty) {
            Navigator.pop(sheet, text.text.trim());
          }
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            UiField(
                controller: text,
                hint: 'ui-one-title'.tr(),
                color: UiColors.page,
                autofocus: true,
                maxLength: TITLE_LIMIT,
                onSubmitted: (_) => done()),
            const SizedBox(height: 12),
            UiAction('ui-save'.tr(), onTap: done),
          ],
        );
      },
    );
    // The sheet still draws the field while it closes.
    Future.delayed(const Duration(seconds: 1), text.dispose);
    return name;
  }

  static Future<void> _duplicate(
      BuildContext context, Ledger ledger, List<Transaction> chosen) async {
    final drafts = <RecordDraft>[], seen = <String>{};
    for (final t in chosen) {
      final pair = ledger.pairOf(t);
      if (pair == null && ledger.isCorrection(t) || !seen.add(t.transactionPk))
        continue;
      if (pair != null) seen.add(pair.transactionPk);
      drafts.add(RecordDraft.edit(ledger, t)..duplicate(ledger.now));
    }
    final saved = await uiCommit(
        context,
        () => database.transaction(() async {
              for (final draft in drafts) {
                await draft.save(ledger);
              }
            }),
        done: 'ui-duplicated'.tr());
    if (saved) selectedTransactions.value = const {};
  }

  static Future<void> _delete(
      BuildContext context, Ledger ledger, List<Transaction> chosen) async {
    if (chosen.length == 1) {
      if (await deleteTransaction(context, chosen.single)) {
        selectedTransactions.value = const {};
      }
      return;
    }
    final sure = await askUi(context,
        title: uiCount('ui-delete-n', chosen.length),
        message: 'ui-delete-n-about'.tr(),
        confirm: 'ui-delete'.tr());
    if (sure != true || !context.mounted) return;
    final all = [
      ...chosen,
      for (final t in chosen)
        if (ledger.pairOf(t) case final pair?) pair
    ];
    final sides = {
      // The side another one points at comes back first.
      for (final t in all)
        if (t.pairedTransactionFk == null) t,
      for (final t in all)
        if (t.pairedTransactionFk != null) t,
    };
    final root = Navigator.of(context).context;
    final saved = await uiCommit(context, () => deleteWithSides(chosen),
        done: 'ui-deleted'.tr(),
        onUndo: () => uiCommit(root, () => restoreDeleted(sides)));
    if (saved) selectedTransactions.value = const {};
  }
}
