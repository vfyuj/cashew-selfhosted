import 'dart:async';
import 'dart:io';

import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/appLinks.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/liveSyncClient.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:notification_listener_service/notification_event.dart';
import 'package:notification_listener_service/notification_listener_service.dart';

// Recognising spending in the notifications of other Android apps. Only an
// Android build can do it, and the templates have no screen in the redesign
// yet: see specs/11-redesign.md.

/// Reads notifications while the app is open.
class InitializeNotificationScanning extends StatefulWidget {
  const InitializeNotificationScanning({required this.child, super.key});

  final Widget child;

  @override
  State<InitializeNotificationScanning> createState() =>
      _InitializeNotificationScanningState();
}

class _InitializeNotificationScanningState
    extends State<InitializeNotificationScanning> {
  StreamSubscription<ServiceNotificationEvent>? _notifications;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  Future<void> _listen() async {
    if (kIsWeb ||
        !Platform.isAndroid ||
        appStateSettings['notificationScanning'] != true) {
      return;
    }
    final allowed = await NotificationListenerService.isPermissionGranted() ||
        await NotificationListenerService.requestPermission();
    if (!allowed || !mounted) return;
    _notifications =
        NotificationListenerService.notificationsStream.listen((event) {
      if (ledgerState.value == ConnectionStateLedger.ready) {
        recognise(notificationMessage(event));
      }
    });
  }

  @override
  void dispose() {
    _notifications?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The text that templates are written against.
String notificationMessage(ServiceNotificationEvent event) =>
    'Package name: ${event.packageName}\n'
    'Notification removed: ${event.hasRemoved}\n'
    '\n----\n\n'
    'Notification Title: ${event.title}\n\n'
    'Notification Content: ${event.content}';

/// What a template finds in a message; null if it does not fit.
({String title, double amount})? readMessage(
    ScannerTemplate template, String message) {
  if (!message.contains(template.contains)) return null;
  String? between(String before, String after) {
    final start = message.indexOf(before);
    if (start < 0) return null;
    final from = start + before.length, to = message.indexOf(after, from);
    return to < 0 ? null : message.substring(from, to);
  }

  final title = between(
          template.titleTransactionBefore, template.titleTransactionAfter)
      ?.replaceAll('\n', '')
      .trim()
      .toLowerCase();
  final amount = double.tryParse(between(
              template.amountTransactionBefore, template.amountTransactionAfter)
          ?.replaceAll(RegExp('[^0-9.]'), '') ??
      '');
  return title == null || title.isEmpty || amount == null
      ? null
      : (title: title[0].toUpperCase() + title.substring(1), amount: amount);
}

/// Opens the filled form if one of the templates fits the message.
Future<void> recognise(String message) async {
  final template = (await database.getAllScannerTemplates())
      .where((t) => message.contains(t.contains))
      .firstOrNull;
  final found = template == null ? null : readMessage(template, message);
  final context = uiShellKey.currentContext;
  if (found == null || context == null || !context.mounted) return;
  final ledger = Ledger.read(context);
  // The category of the last transaction with this name, or the template's.
  final category = ledger.transactions
          .where((t) => t.name.toLowerCase() == found.title.toLowerCase())
          .firstOrNull
          ?.categoryFk ??
      template!.defaultCategoryFk;
  final income = ledger.categoriesByPk[category]?.income ?? false;
  await addFromParams({
    'title': found.title,
    'amount': '${income ? found.amount : -found.amount}',
    'categoryPk': category,
    'walletPk': template!.walletFk,
  }, save: false);
}
