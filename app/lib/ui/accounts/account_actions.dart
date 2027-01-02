import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/ledgerActions.dart';
import 'package:cashew_selfhosted/struct/perUserViewSettings.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/ui/accounts/main_account.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/amount_sheet.dart';
import 'package:cashew_selfhosted/ui/parts/menu.dart';
import 'package:cashew_selfhosted/ui/parts/notice.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/record/sheets.dart';
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

/// Everything that can be done with an account. In a row of the list "edit" and
/// "transfer" come first; in the account's own form they are already at hand.
List<UiMenuItem> accountActions(BuildContext context, TransactionWallet account,
    {bool row = false, bool eye = false}) {
  final ledger = Ledger.read(context), pk = account.walletPk;
  final delete = UiMenuItem(
      'ui-delete'.tr(), () => deleteAccount(context, account),
      detail: 'ui-with-transactions'.tr(), icon: Icons.delete_outline_rounded);
  if (ledger.archivedWallets.contains(pk)) {
    return [
      UiMenuItem('ui-unarchive'.tr(), () => returnAccount(context, account),
          icon: Icons.unarchive_outlined),
      delete,
    ];
  }
  final main = pk == ledger.mainWalletPk, several = ledger.accounts.length > 1;
  final twin = ledger.accounts
      .any((w) => w.walletPk != pk && w.currency == account.currency);
  final hidden = isWalletHiddenForCurrentUser(pk);
  return [
    if (row) ...[
      UiMenuItem('ui-edit'.tr(), () => UiGo.editAccount(context, account),
          icon: Icons.edit_outlined),
      if (several)
        UiMenuItem('ui-transfer'.tr(), () => UiGo.transferFrom(context, pk),
            icon: Icons.arrow_forward_rounded),
    ],
    UiMenuItem('ui-fix-balance'.tr(), () => fixBalance(context, account),
        icon: Icons.balance_rounded),
    if (!main)
      UiMenuItem('ui-make-main'.tr(), () => pinAccount(context, account),
          detail: 'ui-make-main-about'.tr(), icon: Icons.star_outline_rounded)
    else if (appStateSettings['mainWalletPlace'] != null)
      UiMenuItem('ui-unpin'.tr(), () => unpinAccount(context),
          detail: 'ui-unpin-about'.tr(), icon: Icons.star_rounded),
    // In the list this is the eye of the row.
    if (!main && (!row || eye))
      UiMenuItem((hidden ? 'ui-show-home' : 'ui-hide-home').tr(),
          () => toggleOnHome(context, account),
          detail: 'ui-hide-home-about'.tr(),
          icon: hidden
              ? Icons.visibility_off_outlined
              : Icons.visibility_outlined),
    if (several)
      UiMenuItem('ui-merge-account'.tr(), () => mergeAccount(context, account),
          enabled: twin,
          detail:
              (twin ? 'ui-merge-account-about' : 'ui-merge-account-none').tr(),
          icon: Icons.merge_rounded),
    UiMenuItem('ui-to-archive'.tr(), () => archiveAccount(context, account),
        enabled: !main,
        detail: (!main
                ? 'ui-can-return'
                : several
                    ? 'ui-archive-main'
                    : 'ui-only-account')
            .tr(),
        icon: Icons.archive_outlined),
    delete,
  ];
}

/// Asks what the account really has and records the difference.
Future<void> fixBalance(BuildContext context, TransactionWallet account) async {
  final ledger = Ledger.read(context), currency = account.currency ?? 'usd';
  final before = ledger.balanceOf(account.walletPk);
  final key = uuid.v4();
  final answer = await askAmount(
    context,
    title: 'ui-balance-now'.tr(),
    initial: before,
    signed: true,
    currency: currency,
    color: UiTone.parse(account.colour).ink == Colors.white
        ? UiColors.mint
        : UiTone.parse(account.colour).color,
    note: (now, _) => 'ui-difference'
        .tr(args: [ledger.money(now - before, currency: currency, plus: true)]),
    action: 'ui-save'.tr(),
  );
  if (answer == null || !context.mounted) return;
  final difference = double.parse((answer.$1 - before).toStringAsFixed(10));
  // What is shown rounded is not a difference.
  if (ledger.money(difference.abs(), currency: currency) ==
      ledger.money(0, currency: currency)) return;
  await uiCommit(
      context,
      () => correctBalance(account.walletPk, difference,
          categoryName: 'balance-correction'.tr(), key: key),
      done: 'ui-corrected'.tr());
}

Future<void> toggleOnHome(
    BuildContext context, TransactionWallet account) async {
  final hide = !isWalletHiddenForCurrentUser(account.walletPk);
  final next = hiddenWalletPks;
  hide ? next.add(account.walletPk) : next.remove(account.walletPk);
  final saved = await uiSetting(
      context,
      () => updateSettings('hiddenWalletPks', next.toList(),
          updateGlobalState: true));
  if (saved && context.mounted) {
    uiToast(context, (hide ? 'ui-hidden-home' : 'ui-shown-home').tr());
  }
}

Future<bool> mergeAccount(
    BuildContext context, TransactionWallet account) async {
  final ledger = Ledger.read(context);
  final to = await pickAccount(context,
      title: 'ui-merge-with'.tr(),
      except: account.walletPk,
      currency: account.currency,
      note: 'ui-merge-same-currency'.tr());
  if (to == null || !context.mounted) return false;
  final sure = await askUi(context,
      title: '${account.name} → ${ledger.walletsByPk[to]!.name}',
      message: 'ui-merge-account-q'.tr(),
      confirm: 'ui-merge'.tr());
  if (sure != true || !context.mounted) return false;
  return _remove(context, ledger, account,
      () => mergeWallets(account.walletPk, to), 'ui-merged');
}

Future<bool> deleteAccount(
    BuildContext context, TransactionWallet account) async {
  final ledger = Ledger.read(context), pk = account.walletPk;
  final others = ledger.accounts.where((w) => w.walletPk != pk).toList();
  if (others.isEmpty) {
    await showUiSheet<void>(context,
        title: 'ui-only-account'.tr(),
        builder: (sheet) => UiNotice('ui-only-account-about'.tr()));
    return false;
  }
  final count = ledger.transactions.where((t) => t.walletFk == pk).length;
  final canMerge = count > 0 &&
      !ledger.archivedWallets.contains(pk) &&
      others.any((w) => w.currency == account.currency);
  final answer = await askUi(
    context,
    title: 'ui-delete-one'.tr(args: [account.name]),
    message: count == 0
        ? 'ui-delete-for-good'.tr()
        : 'ui-delete-account-about'.tr(args: ['$count']),
    confirm: (canMerge ? 'ui-merge' : 'ui-delete').tr(),
    alternative: canMerge ? 'ui-delete-anyway'.tr() : null,
  );
  if (answer == null || !context.mounted) return false;
  if (canMerge && answer) return mergeAccount(context, account);
  if (!canMerge && !answer) return false;
  return _remove(context, ledger, account, () async {
    final files = await deleteWalletWithAll(pk, others.first.walletPk);
    await deleteUnusedFiles(files);
  }, 'ui-deleted');
}

/// Runs what makes [account] disappear. When it was the main one, the next
/// account takes over.
Future<bool> _remove(
    BuildContext context,
    Ledger ledger,
    TransactionWallet account,
    Future<void> Function() command,
    String done) async {
  final places = AccountPlaces.of(ledger);
  final was = places.order.indexOf(account.walletPk);
  final gone = await uiCommit(context, command, done: done.tr());
  if (!gone || was < 0) return gone;
  await AccountPlaces(
          [...places.order]..removeAt(was), was == 0 ? null : places.place)
      .save(ledger);
  return true;
}

Future<bool> archiveAccount(
    BuildContext context, TransactionWallet account) async {
  final ledger = Ledger.read(context), pk = account.walletPk;
  final balance = ledger.balanceOf(pk);
  final planned = ledger.transactions.any((t) => t.walletFk == pk && isDue(t));
  final sure = await askUi(
    context,
    title: 'ui-to-archive-q'.tr(args: [account.name]),
    message: [
      'ui-archive-account'.tr(),
      if (balance != 0)
        'ui-archive-money'
            .tr(args: [ledger.money(balance, currency: account.currency)]),
      if (planned)
        'ui-archive-regular'
            .tr(args: [ledger.walletsByPk[ledger.mainWalletPk]!.name]),
    ].join(' '),
    confirm: 'ui-to-archive'.tr(),
  );
  if (sure != true || !context.mounted) return false;
  return uiCommit(context, () => archiveWallet(pk), done: 'ui-archived'.tr());
}

Future<bool> returnAccount(BuildContext context, TransactionWallet account) =>
    uiCommit(context, () => unarchiveWallet(account.walletPk),
        done: 'ui-unarchived'.tr());
