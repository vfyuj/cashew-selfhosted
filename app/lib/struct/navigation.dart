import 'package:cashew_selfhosted/struct/currencyFunctions.dart';
import 'package:cashew_selfhosted/struct/homeWidgets.dart';
import 'package:cashew_selfhosted/struct/ledgerBackup.dart';
import 'package:cashew_selfhosted/struct/liveSyncClient.dart';
import 'package:cashew_selfhosted/struct/notifications.dart';
import 'package:cashew_selfhosted/struct/quickActions.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/ui/more/about.dart';
import 'package:cashew_selfhosted/ui/parts/notice.dart';
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

final navigatorKey = GlobalKey<NavigatorState>();

/// The screens, under what lies over all of them.
class AppNavigator extends StatelessWidget {
  const AppNavigator({super.key});

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          if (await navigatorKey.currentState?.maybePop() ?? false) return;
          if (uiShellKey.currentState?.back() ?? false) return;
          await SystemNavigator.pop();
        },
        child: Navigator(
          key: navigatorKey,
          onGenerateRoute: (_) => PageRouteBuilder<void>(
              pageBuilder: (_, __, ___) => UiShell()),
        ),
      );
}

/// What the app does once its first screen is up.
Future<void> runAppStartup(BuildContext context) async {
  await Future<void>.delayed(Duration.zero);
  if (!context.mounted) return;
  if (ledgerState.value == ConnectionStateLedger.ready) {
    LedgerBackups().autoBackupIfDue().catchError((Object _) {
      if (context.mounted) uiToast(context, 'ui-copy-failed'.tr());
    });
  }
  await listenToHomeWidgets();
  if (appStateSettings['notifications'] == true ||
      appStateSettings['notificationsUpcomingTransactions'] == true) {
    await askToNotify();
  }
  if (!context.mounted) return;
  showWhatsNew(context);
  await setDailyNotifications();
  openNotification();
  if (context.mounted) setQuickActions(context);
  try {
    await runLiveSyncCycle();
    await getExchangeRates();
  } catch (error) {
    // The connection has a notice of its own.
    print('Could not refresh on start: $error');
  }
  await setUpcomingNotifications();
  startLiveSync();
  // Text fields bring their own menu.
  if (kIsWeb) await BrowserContextMenu.disableContextMenu();
}
