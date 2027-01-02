import 'package:cashew_selfhosted/struct/throttler.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:quick_actions/quick_actions.dart';

final _throttler = Throttler(duration: const Duration(milliseconds: 350));

/// What a long press on the app's icon offers.
void setQuickActions(BuildContext context) {
  if (kIsWeb) return;
  const QuickActions()
    ..initialize((action) {
      if (_throttler.canProceed()) UiGo.outside(action);
    })
    ..setShortcutItems([
      ShortcutItem(
          type: 'addTransaction',
          localizedTitle: 'add-transaction'.tr(),
          icon: 'addtransaction'),
      if (Ledger.read(context).accounts.length > 1)
        ShortcutItem(
            type: 'transferTransaction',
            localizedTitle: 'transfer'.tr(),
            icon: 'transfertransaction'),
    ]);
}
