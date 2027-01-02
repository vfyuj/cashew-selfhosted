import 'dart:io';

import 'package:cashew_selfhosted/struct/throttler.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/record/draft.dart' show uiCount;
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';

// The widgets of an Android home screen: net worth and two shortcuts.

final _throttler = Throttler(duration: const Duration(milliseconds: 350));

/// Opens what a tapped widget stands for.
Future<void> listenToHomeWidgets() async {
  if (kIsWeb || !Platform.isAndroid) return;
  void open(Uri? link) {
    final target = switch ('$link') {
      'addTransactionWidget' => 'addTransaction',
      'transferTransactionWidget' => 'transferTransaction',
      _ => null,
    };
    if (target != null && _throttler.canProceed()) UiGo.outside(target);
  }

  HomeWidget.widgetClicked.listen(open);
  open(await HomeWidget.initiallyLaunchedFromHomeWidget());
}

/// Called when the app is left, so the widgets show its latest figures.
Future<void> refreshHomeWidgets() async {
  final context = uiShellKey.currentContext;
  if (kIsWeb || !Platform.isAndroid || context == null) return;
  final ledger = Ledger.read(context);
  for (final MapEntry(:key, :value) in {
    'netWorthTitle': 'net-worth'.tr(),
    'netWorthAmount': ledger.money(ledger.netWorth),
    'netWorthTransactionsNumber':
        uiCount('ui-n-transactions', ledger.transactions.length),
    'widgetColorBackground': uiHex(UiColors.mint).replaceFirst('0x', '#'),
    'widgetColorPrimary': uiHex(UiColors.base).replaceFirst('0x', '#'),
    'widgetColorText': uiHex(UiColors.base).replaceFirst('0x', '#'),
    'widgetAlpha': '255',
  }.entries) {
    await HomeWidget.saveWidgetData<String>(key, value);
  }
  for (final name in const [
    'NetWorthWidgetProvider',
    'NetWorthPlusWidgetProvider',
    'PlusWidgetProvider',
    'TransferWidgetProvider',
  ]) {
    await HomeWidget.updateWidget(name: name);
  }
}
