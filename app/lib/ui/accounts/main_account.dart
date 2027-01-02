import 'dart:math';

import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/perUserViewSettings.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/notice.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/widgets/walletEntry.dart'
    show setPrimaryWallet;
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

/// The order of the live accounts. The first one is the main account, and its
/// currency is the one every common total is in. All of it is personal.
@immutable
class AccountPlaces {
  const AccountPlaces(this.order, this.place);

  AccountPlaces.of(Ledger ledger)
      : order = [for (final w in ledger.accounts) w.walletPk],
        place = appStateSettings['mainWalletPlace'] as int?;

  final List<String> order;

  /// Where the main account goes when it is unpinned. Null when it was not
  /// pinned but is simply the first.
  final int? place;

  /// A main account of another currency goes back to its own place. Of the same
  /// currency it becomes the second one.
  AccountPlaces pin(String pk, {required bool sameCurrency}) {
    if (order.first == pk) return this;
    final next = [...order];
    if (!sameCurrency && place != null) _return(next, place!);
    final at = next.indexOf(pk);
    next.insert(0, next.removeAt(at));
    return AccountPlaces(next, at == 0 ? null : at);
  }

  AccountPlaces unpin() {
    if (place == null) return this;
    final next = [...order];
    _return(next, place!);
    return AccountPlaces(next, null);
  }

  /// Dragging to the top makes an account the main one.
  AccountPlaces move(int from, int to) {
    final next = [...order];
    next.insert(to, next.removeAt(from));
    return AccountPlaces(next, next.first == order.first ? place : null);
  }

  static void _return(List<String> list, int place) {
    final main = list.removeAt(0);
    list.insert(min(place, list.length), main);
  }

  Future<bool> save(Ledger ledger) async {
    final main = order.first;
    final rest = [
      for (final w in ledger.allAccounts)
        if (!order.contains(w.walletPk)) w.walletPk
    ];
    if (!await updateSettings('mainWalletPlace', place,
        updateGlobalState: false)) return false;
    if (isWalletHiddenForCurrentUser(main)) {
      await setWalletHiddenForCurrentUser(main, false);
    }
    final ordered = await updateSettings('walletOrder', [...order, ...rest],
        updateGlobalState: main == ledger.mainWalletPk);
    if (!ordered || main == ledger.mainWalletPk) return ordered;
    return setPrimaryWallet(main);
  }
}

Future<void> pinAccount(BuildContext context, TransactionWallet account) async {
  final ledger = Ledger.read(context);
  final same = account.currency == ledger.mainCurrency;
  if (!same) {
    final sure = await askUi(context,
        title: 'ui-make-main-q'.tr(args: [account.name]),
        message: 'ui-make-main-q-about'
            .tr(args: [(account.currency ?? '').toUpperCase()]),
        confirm: 'ui-make-main'.tr());
    if (sure != true || !context.mounted) return;
  }
  final saved = await uiSetting(
      context,
      () => AccountPlaces.of(ledger)
          .pin(account.walletPk, sameCurrency: same)
          .save(ledger));
  if (saved && context.mounted) _tell(context, ledger, account, 'ui-is-main');
}

Future<void> unpinAccount(BuildContext context) async {
  final ledger = Ledger.read(context);
  final places = AccountPlaces.of(ledger).unpin();
  final old = ledger.accounts.first;
  final next = ledger.walletsByPk[places.order.first]!;
  if (next.currency != old.currency) {
    final sure = await askUi(context,
        title: 'ui-unpin-q'.tr(args: [old.name]),
        message: 'ui-unpin-q-about'
            .tr(args: [next.name, (next.currency ?? '').toUpperCase()]),
        confirm: 'ui-unpin'.tr());
    if (sure != true || !context.mounted) return;
  }
  final saved = await uiSetting(context, () => places.save(ledger));
  if (saved && context.mounted) _tell(context, ledger, next, 'ui-unpinned');
}

/// A new common currency matters more than the place of an account.
void _tell(BuildContext context, Ledger before, TransactionWallet main,
        String text) =>
    uiToast(
        context,
        main.currency == before.mainCurrency
            ? text.tr()
            : 'ui-main-currency'
                .tr(args: [(main.currency ?? '').toUpperCase()]));
