import 'dart:async';
import 'dart:convert';

import 'package:app_links/app_links.dart';
import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/csvImport.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/notificationScanning.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/struct/throttler.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/calculator.dart';
import 'package:cashew_selfhosted/ui/parts/notice.dart';
import 'package:cashew_selfhosted/ui/record/draft.dart';
import 'package:cashew_selfhosted/ui/record/record_page.dart';
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:universal_html/html.dart' show window;

/// Listens for links that add transactions. Both take `amount`, `title`,
/// `note`, `date`, and a category, subcategory and account by name or by key
/// (`categoryPk`), or several transactions at once as
/// `JSON={"transactions": [...]}`.
///
/// `/addTransaction` saves, if the category is known. `/addTransactionRoute`
/// only opens the filled form.
class InitializeAppLinks extends StatefulWidget {
  const InitializeAppLinks({required this.child, super.key});

  final Widget child;

  @override
  State<InitializeAppLinks> createState() => _InitializeAppLinksState();
}

/// The link the app was started with works once. This widget is built again
/// after every new sign-in, and a browser would repeat the link on a reload.
bool _started = false;

class _InitializeAppLinksState extends State<InitializeAppLinks> {
  final _throttler = Throttler(duration: const Duration(milliseconds: 350));
  StreamSubscription<Uri>? _links;

  @override
  void initState() {
    super.initState();
    final first = !_started;
    _started = true;
    if (kIsWeb) {
      if (!first || !isAppLink(Uri.base)) return;
      _later(Uri.base);
      window.history.replaceState(null, '', '/');
    } else {
      final links = AppLinks();
      if (first) {
        links.getInitialLink().then((link) {
          if (link != null) _later(link);
        });
      }
      _links = links.uriLinkStream.listen(_open);
    }
  }

  @override
  void dispose() {
    _links?.cancel();
    super.dispose();
  }

  /// The shell has to be there first.
  void _later(Uri link) =>
      WidgetsBinding.instance.addPostFrameCallback((_) => _open(link));

  Future<void> _open(Uri link) async {
    if (_throttler.canProceed()) await openAppLink(link);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Whether [link] saves (true) or opens the form (false); null for others.
bool? _saves(Uri link) => switch (link.pathSegments.firstOrNull) {
      'addTransaction' => true,
      'addTransactionRoute' => false,
      _ => null,
    };

bool isAppLink(Uri link) => _saves(link) != null;

Future<void> openAppLink(Uri link) async {
  final save = _saves(link);
  final context = uiShellKey.currentContext;
  if (save == null || context == null) return;
  final params = link.queryParameters;
  final message = params['messageToParse'];
  if (message != null) {
    if (appStateSettings['notificationScanning'] == true) await recognise(message);
    return;
  }
  final list = params['JSON'];
  if (list == null) return addFromParams(params, save: save);
  try {
    final rows = (jsonDecode(list) as Map)['transactions'] as List;
    for (final row in rows) {
      await addFromParams(
          {for (final e in (row as Map).entries) '${e.key}': '${e.value}'},
          save: save);
    }
  } catch (_) {
    if (context.mounted) uiToast(context, 'ui-link-broken'.tr());
  }
}

/// Opens the form filled from [params], or saves it at once if it can.
Future<void> addFromParams(Map<String, String> params,
    {required bool save}) async {
  final context = uiShellKey.currentContext;
  if (context == null) return;
  final ledger = Ledger.read(context);
  final amount = double.tryParse(params['amount'] ?? '') ?? 0;
  final (main, sub) = _categoryOf(ledger, params, amount > 0);
  final wallet = _walletOf(ledger, params)?.walletPk;
  final day = params['date'] ?? params['dateCreated'] ?? '';
  final date = csvDates([day], monthFirst: false)[day];
  final title = {
    (params['title'] ?? params['name'] ?? '').trim(),
    (params['note'] ?? params['notes'] ?? '').trim(),
  }.where((part) => part.isNotEmpty).join(' — ');

  if (save && main != null && amount != 0) {
    await uiCommit(
        context,
        () => database.createOrUpdateTransaction(Transaction(
              transactionPk: uuid.v4(),
              name: title,
              amount: amount,
              categoryFk: main.categoryPk,
              subCategoryFk: sub?.categoryPk,
              walletFk: wallet ?? ledger.mainWalletPk,
              dateCreated: date ?? DateTime.now(),
              income: amount > 0,
              paid: true,
              skipPaid: false,
            )),
        done: 'ui-saved'.tr());
    return;
  }
  await UiGo.layer(
      context,
      RecordPage(
        account: wallet,
        fill: (draft) {
          if (main?.income ?? amount > 0) draft.kind = RecordKind.income;
          draft
            ..categoryPk = main?.categoryPk
            ..subcategoryPk = sub?.categoryPk
            ..title = title
            ..setDate(date ?? draft.date, Ledger.read(context).now)
            ..input = CalculatorInput.of(amount.abs(), decimals: 2);
        },
      ));
}

(TransactionCategory?, TransactionCategory?) _categoryOf(
    Ledger ledger, Map<String, String> params, bool income) {
  final all = ledger.categoriesByPk.values;
  TransactionCategory? find(String param, bool Function(TransactionCategory) ok) {
    final byKey = ledger.categoriesByPk[params['${param}Pk']];
    if (byKey != null && ok(byKey)) return byKey;
    final name = params[param];
    return name == null ? null : csvCategory(all.where(ok), name, income);
  }

  final main = find('category', (c) => c.mainCategoryPk == null);
  final sub = find(
      'subcategory',
      (c) =>
          c.mainCategoryPk != null &&
          (main == null || c.mainCategoryPk == main.categoryPk));
  return (main ?? ledger.categoriesByPk[sub?.mainCategoryPk], sub);
}

TransactionWallet? _walletOf(Ledger ledger, Map<String, String> params) {
  final name = (params['account'] ?? params['wallet'])?.trim().toLowerCase();
  return ledger.walletsByPk[params['walletPk']] ??
      ledger.allAccounts
          .where((a) => a.name.trim().toLowerCase() == name)
          .firstOrNull;
}
