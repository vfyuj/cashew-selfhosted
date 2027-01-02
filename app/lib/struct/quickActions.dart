import "package:cashew_selfhosted/database/tables.dart";
import "package:cashew_selfhosted/struct/throttler.dart";
import "package:cashew_selfhosted/widgets/navigationFramework.dart";
import "package:easy_localization/easy_localization.dart";
import "package:flutter/foundation.dart";
import "package:flutter/material.dart";
import "package:provider/provider.dart";
import "package:quick_actions/quick_actions.dart";
import 'package:cashew_selfhosted/ui/shell.dart';

Throttler quickActionThrottler =
    Throttler(duration: Duration(milliseconds: 350));

void runQuickActionsPayLoads(context) async {
  if (kIsWeb) return;
  final QuickActions quickActions = const QuickActions();
  quickActions.initialize((String quickAction) async {
    if (!quickActionThrottler.canProceed()) return;

    if (Navigator.of(context).canPop() == false || entireAppLoaded) {
      UiGo.outside(quickAction);
    }
  });
  quickActions.setShortcutItems(<ShortcutItem>[
    ShortcutItem(
      type: "addTransaction",
      localizedTitle: "add-transaction".tr(),
      icon: "addtransaction",
    ),
    if (Provider.of<AllWallets>(context, listen: false).indexedByPk.length > 1)
      ShortcutItem(
        type: "transferTransaction",
        localizedTitle: "transfer".tr(),
        icon: "transfertransaction",
      ),
  ]);
}
